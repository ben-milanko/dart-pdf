#ifndef RUNNER_NATIVE_PRINT_H_
#define RUNNER_NATIVE_PRINT_H_

#include <windows.h>

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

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

  // Starts recording a new job. A previous record still `active` - its
  // process never finished it - is first preserved as the interrupted record.
  void Start(bool direct);

  // Records that work on |stage| (for |page|, 1-based; 0 when none) is about
  // to begin. A no-op when no job is being recorded.
  void Stage(const wchar_t* stage, size_t page = 0);

  // Records the job's sheet count and page format once all pages arrived.
  void Submitted(size_t pages, bool vector);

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
  // format at print time). Returns true; pages are decoded lazily in End().
  bool AddPage(const std::vector<uint8_t>& image);

  // Appends one page's vector op stream (the VPR1 format), replayed onto the
  // printer DC in End(). Returns true.
  bool AddVectorPage(const std::vector<uint8_t>& stream);

  // Spools directly when Begin received a printer, otherwise preserves the
  // legacy system dialog. False with an empty error means user cancellation;
  // failures set error(). Clears the job either way.
  bool End(HWND owner);

  // Discards the accumulated pages without printing.
  void Cancel();

  // Whether a job is between Begin and End/Cancel in this process.
  bool job_active() const { return journal_.active(); }

 private:
  // One accumulated page: raster bytes to decode, or a vector op stream.
  struct Page {
    std::vector<uint8_t> bytes;
    bool is_vector = false;
  };

  std::wstring doc_name_;
  std::vector<Page> pages_;
  bool use_document_page_size_ = false;
  std::wstring printer_;
  std::vector<uint8_t> driver_mode_;
  std::string error_;
  PrintJournal journal_;

  // End's body: spools |pages_|. End records the outcome around it.
  bool Spool(HWND owner);
};

#endif  // RUNNER_NATIVE_PRINT_H_
