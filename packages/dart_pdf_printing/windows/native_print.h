#ifndef RUNNER_NATIVE_PRINT_H_
#define RUNNER_NATIVE_PRINT_H_

#include <windows.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

#include "print_page_buffer.h"

// Prints through GDI, bypassing any PDF rasteriser (the `printing` plugin
// rendered through a bundled PDFium that crashes on some broken-but-renderable
// documents). The Dart side streams pages one at a time and End() spools
// them onto the selected printer DC. A page is either:
//
//  * a JPEG/PNG raster (AddPage), decoded with WIC and blitted - the fallback
//    path; or
//  * a **vector op stream** (AddVectorPage; see `pdf_graphics`'
//    `encodeVectorPrintPage`), replayed straight onto the printer DC as GDI
//    paths, text and image blits - crisp, selectable, and small.
//
// One job at a time per instance. Not thread-safe: keep each instance on one
// thread. Interactive printing and driver properties run on the platform/UI
// thread; non-prompting background queries use their own separate instances.
// End() hands the accumulated job to a worker thread of its own (#1377): the
// instance keeps only a PrintSpoolStatus to poll and cancel it through.

// The live state of a job whose sheets are being spooled on a worker thread,
// shared between that worker and the platform thread: the platform thread
// polls it for the progress dialog and requests cancellation through it; the
// worker publishes its stage and the sheets it has finished.
class PrintSpoolStatus {
 public:
  void SetStage(const wchar_t* name) {
    std::lock_guard<std::mutex> lock(mutex_);
    stage_ = name;
  }
  std::wstring stage() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return stage_;
  }

  // Sheets in the job, copies and blank backs included.
  std::atomic<size_t> sheets{0};
  // Sheets the driver has finished (EndPage returned).
  std::atomic<size_t> sent{0};
  // Set by the platform thread; the worker aborts at the next sheet boundary.
  std::atomic<bool> cancel_requested{false};
  // Cleared by the worker just before it replies.
  std::atomic<bool> running{true};

 private:
  mutable std::mutex mutex_;
  std::wstring stage_;
};

// Crash-durable breadcrumbs for one print job (#1353). Each stage is written
// to HKCU before the work it names starts, so if a printer or graphics driver
// takes the process down mid-job the last stage reached survives for the next
// launch to read. Registry writes reach the kernel's hive as soon as
// RegSetValueEx returns: a process crash cannot lose them.
//
// A record carries no document name, file path, printer name or page content -
// only the stage, page numbers and timestamps - so it is safe to attach to a
// public issue. Format: semicolon-separated key=value pairs led by `v1`, e.g.
// `v1;state=active;stage=drawPage;page=3;pages=12;route=direct;format=vector;
// started=<unix ms>;updated=<unix ms>`. `state` is `active` until the job
// ends as `printed`, `cancelled` or `failed`; an `active` record left over
// from an earlier process is the job that process died in.
class PrintJournal {
 public:
  PrintJournal() = default;
  ~PrintJournal();

  PrintJournal(const PrintJournal&) = delete;
  PrintJournal& operator=(const PrintJournal&) = delete;
  // Moving hands a job's record to the thread that finishes it; the source is
  // left inactive.
  PrintJournal(PrintJournal&& other) noexcept;
  PrintJournal& operator=(PrintJournal&& other) noexcept;

  // Starts recording a new job. A previous record still `active` - its
  // process never finished it - is first preserved as the interrupted record.
  void Start(bool direct);

  // Records that work on |stage| (for |page|, 1-based; 0 when none) is about
  // to begin. A no-op when no job is being recorded.
  void Stage(const wchar_t* stage, size_t page = 0);

  // Records the job's sheet count and page format once all pages arrived,
  // and when (the record's `submitted` time splits sheet preparation in the
  // app from the native spool).
  void Submitted(size_t pages, bool vector);

  // Mirrors every later stage into |status|, even when the registry is
  // unavailable, for the live progress poll.
  void Track(std::shared_ptr<PrintSpoolStatus> status) {
    status_ = std::move(status);
  }

  // Ends the record with |state| (`printed`, `cancelled` or `failed`),
  // keeping the last stage reached.
  void Finish(const wchar_t* state);

  bool active() const { return key_ != nullptr; }

  // The latest record and the last interrupted one (empty when absent).
  static void Read(std::wstring* last, std::wstring* interrupted);

 private:
  void Write(const wchar_t* state);

  HKEY key_ = nullptr;
  std::wstring route_;
  std::wstring stage_;
  std::wstring format_;
  size_t page_ = 0;
  size_t pages_ = 0;
  uint64_t started_ms_ = 0;
  uint64_t submitted_ms_ = 0;
  std::shared_ptr<PrintSpoolStatus> status_;
};

class NativePrinter {
 public:
  struct Destination {
    std::wstring name;
    bool is_default = false;
  };

  struct Options {
    std::wstring printer;
    std::optional<bool> color;
    std::optional<short> duplex;
    std::optional<short> tray;
  };

  struct Tray {
    int id;
    std::wstring name;
  };

  struct Settings {
    bool color = false;
    short duplex = DMDUP_SIMPLEX;
    int tray = DMBIN_AUTO;
    bool supports_color = false;
    bool supports_duplex = false;
    std::vector<Tray> trays;
  };

  // The part of one prepared sheet the printer can physically mark, as the
  // unprintable margin on each edge in PDF points, measured in the sheet's own
  // (content-up) frame. |supported| is false when the driver substituted
  // different media for this paper size; printing it would then fail.
  struct PrintableArea {
    bool supported = false;
    double left = 0;
    double top = 0;
    double right = 0;
    double bottom = 0;
  };

  NativePrinter() = default;

  NativePrinter(const NativePrinter&) = delete;
  NativePrinter& operator=(const NativePrinter&) = delete;

  // Starts (or restarts) a job named |document_name|, discarding any pages
  // held from a previous, unfinished job.
  bool Begin(const std::wstring& document_name, bool use_document_page_size,
             const Options& options);

  bool ListPrinters(std::vector<Destination>* printers);

  // Reads this application's saved driver settings, optionally showing only
  // the selected driver's advanced preferences. Cancel returns false with no
  // error. The whole DEVMODE, including its private tail, persists per printer.
  bool PrinterSettings(HWND owner, const Options& options, bool show_properties,
                       Settings* settings);

  // Measures |area| for a |width| x |height| point sheet on options.printer,
  // using the same DEVMODE a direct job would spool it with. Never prompts.
  bool QueryPrintableArea(const Options& options, double width, double height,
                          PrintableArea* area);

  const std::string& error() const { return error_; }

  // Appends one page's encoded image bytes (JPEG or PNG - WIC detects the
  // format at print time). Pages are decoded lazily in End().
  bool AddPage(const std::vector<uint8_t>& image);

  // Appends one page's vector op stream (the VPR1 format), replayed onto the
  // printer DC in End(). Stored losslessly under a bounded job budget.
  bool AddVectorPage(const std::vector<uint8_t>& stream);

  // How a job ended: |printed|, or not with an empty |error| for a
  // cancellation (the system dialog dismissed, or Cancel() during the spool).
  using EndCallback =
      std::function<void(bool printed, const std::string& error)>;

  // Submits the job and clears it here. Spools directly when Begin received a
  // printer, otherwise first shows the legacy system dialog - on this thread,
  // owned by |owner|. The printer DC, every sheet, EndDoc and cleanup then run
  // on a worker thread, so the window keeps pumping (and the app's progress
  // dialog keeps drawing) however long the driver takes. |done| runs exactly
  // once: on the worker, or before End returns when the job ends early. It
  // must be safe to call from any thread.
  void End(HWND owner, EndCallback done);

  // Discards the accumulated pages without printing. A job already spooling
  // is asked to abort at its next sheet; its End callback reports the
  // cancellation (or whatever the driver did first).
  void Cancel();

  // Whether a job is between Begin and End/Cancel in this process, or still
  // spooling on its worker.
  bool job_active() const { return journal_.active() || spooling(); }

  // Whether an earlier job's worker is still spooling. Begin refuses a new
  // job until it finishes.
  bool spooling() const { return spooling_ != nullptr && spooling_->running; }

  struct Progress {
    bool running = false;
    std::wstring stage;
    size_t sent = 0;
    size_t sheets = 0;
  };

  // The spooling job's live progress; `running` false when there is none.
  Progress progress() const;

 private:
  // One accumulated page: raster bytes to decode, or a vector op stream.
  struct Page {
    std::vector<uint8_t> bytes;
    bool is_vector = false;
    PrintPageBuffer packed;
    double width = 0;
    double height = 0;
  };

  // Everything one submitted job needs, owned by the thread spooling it.
  struct Job {
    std::vector<Page> pages;
    std::wstring name;
    bool prepared = false;
    std::wstring printer;
    std::vector<uint8_t> mode;
    // From the system dialog; null for a direct job, whose worker creates it.
    HDC hdc = nullptr;
    bool print_to_file = false;
    std::string error;
    PrintJournal journal;
  };

  std::wstring doc_name_;
  std::vector<Page> pages_;
  size_t buffered_bytes_ = 0;
  // Set per job by Begin() from the memory available then.
  size_t budget_bytes_ = PrintPageBuffer::kMaxBufferedBytes;
  bool use_document_page_size_ = false;
  std::wstring printer_;
  std::vector<uint8_t> driver_mode_;
  std::string error_;
  PrintJournal journal_;
  std::shared_ptr<PrintSpoolStatus> spooling_;

  // The legacy route's Windows print dialog (platform thread). Fills |job|'s
  // DC, print-to-file flag and the selected DEVMODE. False with an empty
  // error when the user dismissed it.
  static bool ChooseSystemPrinter(HWND owner, Job* job);

  // Spools |job| onto its printer: the worker thread's half of End. Never
  // touches the NativePrinter, which may be destroyed meanwhile.
  static bool Spool(Job* job, PrintSpoolStatus* status);
};

#endif  // RUNNER_NATIVE_PRINT_H_
