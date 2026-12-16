#include "native_print.h"

#include <commdlg.h>
#include <compressapi.h>
#include <wincodec.h>
#include <winspool.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <system_error>
#include <thread>
#include <utility>

#include "text_run_batch.h"

using Microsoft::WRL::ComPtr;

namespace {

// Keep complete host-local DEVMODEs in HKCU so driver-specific preferences
// survive restarts. Legacy dialog blocks remain readable for callers that
// request the system print dialog.
std::wstring PrintSettingsKey() {
  // Use the host executable path, so embedding apps do not inherit DartPDF's
  // printer, paper and driver settings (or each other's).
  wchar_t path[32768];
  const DWORD size = ::GetModuleFileNameW(nullptr, path, 32768);
  std::wstring host(path, size);
  std::replace(host.begin(), host.end(), L'\\', L'|');
  return L"Software\\dart_pdf_printing\\" + host;
}
constexpr wchar_t kDevModeValue[] = L"DevMode";
constexpr wchar_t kDevNamesValue[] = L"DevNames";
std::wstring PrinterSettingsKey() { return PrintSettingsKey() + L"\\Printers"; }

bool Fail(std::string* error, const char* operation) {
  *error = std::string(operation) + " (Windows error " +
           std::to_string(::GetLastError()) + ").";
  return false;
}

bool ValidMode(const std::vector<uint8_t>& bytes) {
  if (bytes.size() < sizeof(DEVMODEW)) return false;
  const auto* mode = reinterpret_cast<const DEVMODEW*>(bytes.data());
  return mode->dmSize >= sizeof(DEVMODEW) &&
         static_cast<size_t>(mode->dmSize) + mode->dmDriverExtra <=
             bytes.size();
}

std::vector<uint8_t> LoadSavedMode(const std::wstring& printer) {
  DWORD size = 0;
  if (::RegGetValueW(HKEY_CURRENT_USER, PrinterSettingsKey().c_str(),
                     printer.c_str(), RRF_RT_REG_BINARY, nullptr, nullptr,
                     &size) != ERROR_SUCCESS ||
      size < sizeof(DEVMODEW) || size > 4 * 1024 * 1024)
    return {};
  std::vector<uint8_t> bytes(size);
  if (::RegGetValueW(HKEY_CURRENT_USER, PrinterSettingsKey().c_str(),
                     printer.c_str(), RRF_RT_REG_BINARY, nullptr, bytes.data(),
                     &size) != ERROR_SUCCESS ||
      !ValidMode(bytes))
    return {};
  return bytes;
}

bool SaveMode(const std::wstring& printer, const std::vector<uint8_t>& bytes,
              std::string* error) {
  HKEY key = nullptr;
  LSTATUS status =
      ::RegCreateKeyExW(HKEY_CURRENT_USER, PrinterSettingsKey().c_str(), 0,
                        nullptr, 0, KEY_SET_VALUE, nullptr, &key, nullptr);
  if (status == ERROR_SUCCESS) {
    status = ::RegSetValueExW(key, printer.c_str(), 0, REG_BINARY, bytes.data(),
                              static_cast<DWORD>(bytes.size()));
    ::RegCloseKey(key);
  }
  if (status == ERROR_SUCCESS) return true;
  ::SetLastError(static_cast<DWORD>(status));
  return Fail(error, "Could not save printer preferences");
}

// OpenPrinter and DocumentProperties can fail when a remembered printer has
// been removed. Never silently route that job to a different/default printer.
class PrinterDriver {
 public:
  ~PrinterDriver() {
    if (handle_ != nullptr) ::ClosePrinter(handle_);
  }

  bool Open(const std::wstring& name, std::string* error) {
    name_ = name;
    if (!::OpenPrinterW(name_.data(), &handle_, nullptr)) {
      return Fail(error, "Could not open the selected printer");
    }
    return true;
  }

  bool DefaultMode(std::vector<uint8_t>* bytes, std::string* error) const {
    std::wstring name = name_;
    const LONG size = ::DocumentPropertiesW(nullptr, handle_, name.data(),
                                            nullptr, nullptr, 0);
    if (size < static_cast<LONG>(sizeof(DEVMODEW)) || size > 4 * 1024 * 1024) {
      return Fail(error, "Could not read printer preferences");
    }
    bytes->resize(static_cast<size_t>(size));
    const LONG result = ::DocumentPropertiesW(
        nullptr, handle_, name.data(),
        reinterpret_cast<DEVMODEW*>(bytes->data()), nullptr, DM_OUT_BUFFER);
    if (result != IDOK || !ValidMode(*bytes)) {
      return Fail(error, "Could not read printer preferences");
    }
    return true;
  }

  bool Merge(HWND owner, const std::vector<uint8_t>& input, bool prompt,
             std::vector<uint8_t>* output, std::string* error) const {
    if (!DefaultMode(output, error)) return false;
    std::wstring name = name_;
    const LONG result = ::DocumentPropertiesW(
        owner, handle_, name.data(),
        reinterpret_cast<DEVMODEW*>(output->data()),
        reinterpret_cast<DEVMODEW*>(const_cast<uint8_t*>(input.data())),
        DM_IN_BUFFER | DM_OUT_BUFFER | (prompt ? DM_IN_PROMPT : 0));
    if (prompt && result == IDCANCEL) return false;
    if (result != IDOK || !ValidMode(*output)) {
      return Fail(error, "The printer could not apply its preferences");
    }
    return true;
  }

  std::wstring Port() const {
    DWORD size = 0;
    ::GetPrinterW(handle_, 2, nullptr, 0, &size);
    if (size == 0) return {};
    std::vector<uint8_t> bytes(size);
    if (!::GetPrinterW(handle_, 2, bytes.data(), size, &size)) return {};
    const auto* info = reinterpret_cast<const PRINTER_INFO_2W*>(bytes.data());
    return info->pPortName == nullptr ? L"" : info->pPortName;
  }

 private:
  HANDLE handle_ = nullptr;
  std::wstring name_;
};

HGLOBAL LoadPrintBlock(const wchar_t* value_name) {
  DWORD type = 0;
  DWORD size = 0;
  if (::RegGetValueW(HKEY_CURRENT_USER, PrintSettingsKey().c_str(), value_name,
                     RRF_RT_REG_BINARY, &type, nullptr,
                     &size) != ERROR_SUCCESS ||
      size == 0 || size > 4 * 1024 * 1024) {
    return nullptr;
  }
  HGLOBAL block = ::GlobalAlloc(GMEM_MOVEABLE, size);
  if (block == nullptr) return nullptr;
  void* bytes = ::GlobalLock(block);
  DWORD read = size;
  const LSTATUS status =
      bytes == nullptr
          ? ERROR_NOT_ENOUGH_MEMORY
          : ::RegGetValueW(HKEY_CURRENT_USER, PrintSettingsKey().c_str(),
                           value_name, RRF_RT_REG_BINARY, &type, bytes, &read);
  if (bytes != nullptr) ::GlobalUnlock(block);
  if (status != ERROR_SUCCESS || read != size) {
    ::GlobalFree(block);
    return nullptr;
  }
  return block;
}

void SavePrintBlock(const wchar_t* value_name, HGLOBAL block) {
  if (block == nullptr) return;
  const SIZE_T size = ::GlobalSize(block);
  if (size == 0 || size > std::numeric_limits<DWORD>::max()) return;
  const void* bytes = ::GlobalLock(block);
  if (bytes == nullptr) return;
  HKEY key = nullptr;
  if (::RegCreateKeyExW(HKEY_CURRENT_USER, PrintSettingsKey().c_str(), 0,
                        nullptr, 0, KEY_SET_VALUE, nullptr, &key,
                        nullptr) == ERROR_SUCCESS) {
    ::RegSetValueExW(key, value_name, 0, REG_BINARY,
                     static_cast<const BYTE*>(bytes), static_cast<DWORD>(size));
    ::RegCloseKey(key);
  }
  ::GlobalUnlock(block);
}

void FreePrintDialogBlocks(HGLOBAL dev_mode, HGLOBAL dev_names) {
  if (dev_mode != nullptr) ::GlobalFree(dev_mode);
  if (dev_names != nullptr) ::GlobalFree(dev_names);
}

std::vector<uint8_t> LegacyMode(const std::wstring& printer) {
  HGLOBAL names_block = LoadPrintBlock(kDevNamesValue);
  HGLOBAL mode_block = LoadPrintBlock(kDevModeValue);
  std::vector<uint8_t> result;
  const auto* names = static_cast<const DEVNAMES*>(::GlobalLock(names_block));
  const SIZE_T names_size =
      names_block == nullptr ? 0 : ::GlobalSize(names_block);
  if (names != nullptr && names_size >= sizeof(DEVNAMES)) {
    const size_t offset = names->wDeviceOffset;
    const size_t chars = names_size / sizeof(wchar_t);
    const auto* data = reinterpret_cast<const wchar_t*>(names);
    if (offset >= sizeof(DEVNAMES) / sizeof(wchar_t) && offset < chars) {
      const size_t length = ::wcsnlen(data + offset, chars - offset);
      if (length < chars - offset &&
          printer == std::wstring(data + offset, length)) {
        const auto* mode =
            static_cast<const uint8_t*>(::GlobalLock(mode_block));
        if (mode != nullptr) {
          result.assign(mode, mode + ::GlobalSize(mode_block));
          ::GlobalUnlock(mode_block);
        }
      }
    }
  }
  if (names != nullptr) ::GlobalUnlock(names_block);
  FreePrintDialogBlocks(mode_block, names_block);
  return ValidMode(result) ? result : std::vector<uint8_t>{};
}

bool LoadMode(const PrinterDriver& driver, const std::wstring& printer,
              std::vector<uint8_t>* bytes, std::string* error) {
  if (!driver.DefaultMode(bytes, error)) return false;
  auto saved = LoadSavedMode(printer);
  if (saved.empty()) saved = LegacyMode(printer);
  if (saved.empty()) return true;
  const auto* current = reinterpret_cast<const DEVMODEW*>(bytes->data());
  const auto* previous = reinterpret_cast<const DEVMODEW*>(saved.data());
  if (current->dmDriverVersion != previous->dmDriverVersion ||
      current->dmSpecVersion != previous->dmSpecVersion ||
      current->dmSize != previous->dmSize ||
      current->dmDriverExtra != previous->dmDriverExtra) {
    // A driver update can change the opaque tail's format. Migrate the public
    // preferences into its freshly initialized private data in that case.
    DEVMODEW portable = *previous;
    portable.dmSpecVersion = current->dmSpecVersion;
    portable.dmDriverVersion = current->dmDriverVersion;
    portable.dmSize = current->dmSize;
    portable.dmDriverExtra = current->dmDriverExtra;
    std::memcpy(portable.dmDeviceName, current->dmDeviceName,
                sizeof(portable.dmDeviceName));
    std::memcpy(bytes->data(), &portable, sizeof(portable));
    saved = *bytes;
  }
  return driver.Merge(nullptr, saved, false, bytes, error);
}

bool ApplyOptions(const PrinterDriver& driver,
                  const NativePrinter::Options& options,
                  std::vector<uint8_t>* bytes, std::string* error) {
  auto* mode = reinterpret_cast<DEVMODEW*>(bytes->data());
  if (options.color.has_value()) {
    mode->dmFields |= DM_COLOR;
    mode->dmColor = *options.color ? DMCOLOR_COLOR : DMCOLOR_MONOCHROME;
  }
  if (options.duplex.has_value()) {
    mode->dmFields |= DM_DUPLEX;
    mode->dmDuplex = *options.duplex;
  }
  if (options.tray.has_value()) {
    if (*options.tray == 0) {
      // "Printer default" must undo a previously saved explicit tray choice.
      // Merely omitting the option would keep that old choice in the DEVMODE.
      std::vector<uint8_t> defaults;
      if (!driver.DefaultMode(&defaults, error)) return false;
      const auto* original = reinterpret_cast<const DEVMODEW*>(defaults.data());
      mode->dmFields =
          (mode->dmFields & ~static_cast<DWORD>(DM_DEFAULTSOURCE)) |
          (original->dmFields & DM_DEFAULTSOURCE);
      mode->dmDefaultSource = original->dmDefaultSource;
    } else {
      mode->dmFields |= DM_DEFAULTSOURCE;
      mode->dmDefaultSource = *options.tray;
    }
  }
  return true;
}

NativePrinter::Settings DescribeSettings(const PrinterDriver& driver,
                                         const std::wstring& printer,
                                         const std::vector<uint8_t>& bytes) {
  const auto* mode = reinterpret_cast<const DEVMODEW*>(bytes.data());
  const std::wstring port = driver.Port();
  auto capability = [&](WORD id, wchar_t* output = nullptr) {
    return ::DeviceCapabilitiesW(printer.c_str(), port.c_str(), id, output,
                                 mode);
  };
  NativePrinter::Settings settings;
  settings.supports_color = capability(DC_COLORDEVICE) == 1;
  settings.supports_duplex = capability(DC_DUPLEX) == 1;
  settings.color = settings.supports_color &&
                   (mode->dmFields & DM_COLOR) != 0 &&
                   mode->dmColor == DMCOLOR_COLOR;
  if ((mode->dmFields & DM_DUPLEX) != 0 &&
      (mode->dmDuplex == DMDUP_VERTICAL ||
       mode->dmDuplex == DMDUP_HORIZONTAL)) {
    settings.duplex = mode->dmDuplex;
  }
  if ((mode->dmFields & DM_DEFAULTSOURCE) != 0)
    settings.tray = mode->dmDefaultSource;
  const int bins = capability(DC_BINS);
  const int names = capability(DC_BINNAMES);
  if (bins > 0 && bins <= 1024 && bins == names) {
    std::vector<WORD> ids(static_cast<size_t>(bins));
    std::vector<wchar_t> labels(static_cast<size_t>(bins) * 24);
    if (capability(DC_BINS, reinterpret_cast<wchar_t*>(ids.data())) == bins &&
        capability(DC_BINNAMES, labels.data()) == bins) {
      for (int i = 0; i < bins; ++i) {
        const wchar_t* label = labels.data() + static_cast<size_t>(i) * 24;
        settings.trays.push_back({ids[static_cast<size_t>(i)],
                                  std::wstring(label, ::wcsnlen(label, 24))});
      }
    }
  }
  return settings;
}

// ---------------------------------------------------------------------------
// Vector op stream (VPR1) replay onto a printer DC.
//
// The stream is produced by pdf_graphics' encodeVectorPrintPage: geometry is
// in device points (top-left origin, y down, 1 unit = 1 PDF point) with the
// page's /Rotate and crop already folded in. We map points to printer pixels
// with a single fit-and-centre transform and issue GDI paths/text/blits. See
// the format spec on encodeVectorPrintPage.
// ---------------------------------------------------------------------------

// A little-endian cursor over the op stream. Every reader bounds-checks and
// flips `ok` false on overrun, so a truncated/corrupt buffer aborts cleanly.
struct StreamReader {
  const uint8_t* p;
  const uint8_t* end;
  bool ok = true;

  bool Remaining(size_t n) {
    if (static_cast<size_t>(end - p) < n) {
      ok = false;
      return false;
    }
    return true;
  }
  uint8_t U8() {
    if (!Remaining(1)) return 0;
    return *p++;
  }
  uint16_t U16() {
    if (!Remaining(2)) return 0;
    uint16_t v = static_cast<uint16_t>(p[0] | (p[1] << 8));
    p += 2;
    return v;
  }
  uint32_t U32() {
    if (!Remaining(4)) return 0;
    uint32_t v = static_cast<uint32_t>(p[0]) |
                 (static_cast<uint32_t>(p[1]) << 8) |
                 (static_cast<uint32_t>(p[2]) << 16) |
                 (static_cast<uint32_t>(p[3]) << 24);
    p += 4;
    return v;
  }
  float F32() {
    uint32_t bits = U32();
    float v;
    std::memcpy(&v, &bits, sizeof(v));
    return v;
  }
};

// The points->pixels transform. Prepared sheets use each physical axis's DPI
// and the paper origin; legacy jobs fit and centre in the printable rectangle.
struct DeviceTransform {
  double scale;
  double scale_y;
  double off_x;
  double off_y;
  LONG X(double x) const {
    return static_cast<LONG>(std::lround(x * scale + off_x));
  }
  LONG Y(double y) const {
    return static_cast<LONG>(std::lround(y * scale_y + off_y));
  }
};

bool VectorPageSize(const std::vector<uint8_t>& stream, double* width,
                    double* height) {
  if (stream.size() < 12) return false;
  StreamReader r{stream.data(), stream.data() + stream.size()};
  if (r.U8() != 'V' || r.U8() != 'P' || r.U8() != 'R' || r.U8() != 1) {
    return false;
  }
  *width = r.F32();
  *height = r.F32();
  return r.ok && std::isfinite(*width) && std::isfinite(*height) &&
         *width > 0 && *height > 0;
}

// DEVMODE stores media dimensions in tenths of a millimetre, before applying
// orientation. Preserve the driver-private tail, printer and duplex settings.
bool SetPreparedSheet(DEVMODEW* mode, double width, double height) {
  const double short_side = std::min(width, height) * 254.0 / 72.0;
  const double long_side = std::max(width, height) * 254.0 / 72.0;
  if (mode == nullptr || mode->dmSize < sizeof(DEVMODEW) ||
      !std::isfinite(short_side) || !std::isfinite(long_side) ||
      short_side < 1 || long_side > std::numeric_limits<short>::max()) {
    return false;
  }
  mode->dmFields &= ~static_cast<DWORD>(DM_FORMNAME | DM_PAPERSIZE |
                                        DM_PAPERWIDTH | DM_PAPERLENGTH);
  mode->dmFields |= DM_PAPERSIZE | DM_ORIENTATION | DM_SCALE | DM_COPIES |
                    DM_COLLATE | DM_NUP;
  mode->dmPaperSize = 0;
  mode->dmPaperWidth = static_cast<short>(std::lround(short_side));
  mode->dmPaperLength = static_cast<short>(std::lround(long_side));
  // Use a standard tray media code when possible. Some drivers accept A4 but
  // reject an identically sized custom form; non-standard/plotter sheets still
  // use the explicit dimension fields (A0/A1 have no Win32 paper constants).
  struct Paper {
    short code;
    int width;
    int height;
  };
  constexpr Paper papers[] = {
      {DMPAPER_A2, 4200, 5940},    {DMPAPER_A3, 2970, 4200},
      {DMPAPER_A4, 2100, 2970},    {DMPAPER_A5, 1480, 2100},
      {DMPAPER_A6, 1050, 1480},    {DMPAPER_LETTER, 2159, 2794},
      {DMPAPER_LEGAL, 2159, 3556}, {DMPAPER_TABLOID, 2794, 4318},
  };
  for (const auto& paper : papers) {
    if (std::abs(short_side - paper.width) < 1 &&
        std::abs(long_side - paper.height) < 1) {
      mode->dmPaperSize = paper.code;
      break;
    }
  }
  if (mode->dmPaperSize == 0) {
    mode->dmFields |= DM_PAPERWIDTH | DM_PAPERLENGTH;
  }
  mode->dmOrientation = width > height ? DMORIENT_LANDSCAPE : DMORIENT_PORTRAIT;
  mode->dmScale = 100;
  mode->dmCopies = 1;
  mode->dmCollate = DMCOLLATE_FALSE;
  mode->dmNup = DMNUP_ONEUP;
  return true;
}

bool MatchesPreparedSheet(HDC hdc, double width, double height) {
  const int dpi_x = ::GetDeviceCaps(hdc, LOGPIXELSX);
  const int dpi_y = ::GetDeviceCaps(hdc, LOGPIXELSY);
  if (dpi_x <= 0 || dpi_y <= 0) return false;
  const double physical_width =
      ::GetDeviceCaps(hdc, PHYSICALWIDTH) * 72.0 / dpi_x;
  const double physical_height =
      ::GetDeviceCaps(hdc, PHYSICALHEIGHT) * 72.0 / dpi_y;
  // Drivers may return success while normalizing an unsupported custom/A0/A3
  // sheet to their default paper. Printing prepared points 1:1 would clip it.
  // Allow rounding between PDF points, tenths of mm, and whole device pixels.
  return std::abs(width - physical_width) <= 2 &&
         std::abs(height - physical_height) <= 2;
}

COLORREF ReadRgb(StreamReader* r, uint8_t* alpha) {
  uint8_t red = r->U8();
  uint8_t green = r->U8();
  uint8_t blue = r->U8();
  *alpha = r->U8();
  return RGB(red, green, blue);
}

// Reads a path and emits it as the current GDI path (BeginPath..EndPath must
// bracket the caller). Coordinates are transformed to pixels.
void ReadPathInto(StreamReader* r, HDC hdc, const DeviceTransform& t) {
  const uint32_t count = r->U32();
  for (uint32_t i = 0; i < count && r->ok; i++) {
    switch (r->U8()) {
      case 0: {  // move
        double x = r->F32();
        double y = r->F32();
        ::MoveToEx(hdc, t.X(x), t.Y(y), nullptr);
        break;
      }
      case 1: {  // line
        double x = r->F32();
        double y = r->F32();
        ::LineTo(hdc, t.X(x), t.Y(y));
        break;
      }
      case 2: {  // cubic
        POINT pts[3];
        for (int k = 0; k < 3; k++) {
          double x = r->F32();
          double y = r->F32();
          pts[k].x = t.X(x);
          pts[k].y = t.Y(y);
        }
        ::PolyBezierTo(hdc, pts, 3);
        break;
      }
      case 3:  // close
        ::CloseFigure(hdc);
        break;
      default:
        r->ok = false;
        break;
    }
  }
}

// Skips a path without drawing (used to stay in sync when we drop an op).
void SkipPath(StreamReader* r) {
  const uint32_t count = r->U32();
  for (uint32_t i = 0; i < count && r->ok; i++) {
    switch (r->U8()) {
      case 0:
      case 1:
        r->F32();
        r->F32();
        break;
      case 2:
        for (int k = 0; k < 6; k++) r->F32();
        break;
      case 3:
        break;
      default:
        r->ok = false;
        break;
    }
  }
}

void ReplayFill(StreamReader* r, HDC hdc, const DeviceTransform& t) {
  uint8_t alpha = 255;
  COLORREF color = ReadRgb(r, &alpha);
  const bool even_odd = r->U8() == 1;
  if (alpha == 0) {  // fully transparent - consume the path, draw nothing
    SkipPath(r);
    return;
  }
  ::SetPolyFillMode(hdc, even_odd ? ALTERNATE : WINDING);
  ::BeginPath(hdc);
  ReadPathInto(r, hdc, t);
  ::EndPath(hdc);
  HBRUSH brush = ::CreateSolidBrush(color);
  HGDIOBJ old = ::SelectObject(hdc, brush);
  ::FillPath(hdc);
  ::SelectObject(hdc, old);
  ::DeleteObject(brush);
}

void ReplayStroke(StreamReader* r, HDC hdc, const DeviceTransform& t) {
  uint8_t alpha = 255;
  COLORREF color = ReadRgb(r, &alpha);
  const double width = r->F32();
  const uint8_t cap = r->U8();
  const uint8_t join = r->U8();
  r->F32();  // miter limit - GDI uses SetMiterLimit; default is fine for print
  // The encoder pre-cuts dashes into solid segments and writes count 0; a
  // non-zero pattern (an older encoder) still falls back to solid.
  const uint16_t dash_count = r->U16();
  for (uint16_t i = 0; i < dash_count; i++) r->F32();
  r->F32();  // dash phase
  if (alpha == 0) {
    SkipPath(r);
    return;
  }
  ::BeginPath(hdc);
  ReadPathInto(r, hdc, t);
  ::EndPath(hdc);

  DWORD pen_style = PS_GEOMETRIC | PS_SOLID;
  pen_style |= (cap == 1) ? PS_ENDCAP_ROUND
                          : (cap == 2 ? PS_ENDCAP_SQUARE : PS_ENDCAP_FLAT);
  pen_style |=
      (join == 1) ? PS_JOIN_ROUND : (join == 2 ? PS_JOIN_BEVEL : PS_JOIN_MITER);
  int pixel_width = static_cast<int>(std::lround(width * t.scale));
  if (pixel_width < 1) pixel_width = 1;  // a hairline still prints as one pixel
  LOGBRUSH lb = {};
  lb.lbStyle = BS_SOLID;
  lb.lbColor = color;
  HPEN pen = ::ExtCreatePen(pen_style, static_cast<DWORD>(pixel_width), &lb, 0,
                            nullptr);
  HGDIOBJ old = ::SelectObject(hdc, pen);
  ::StrokePath(hdc);
  ::SelectObject(hdc, old);
  ::DeleteObject(pen);
}

void ReplayClip(StreamReader* r, HDC hdc, const DeviceTransform& t) {
  const bool even_odd = r->U8() == 1;
  ::SetPolyFillMode(hdc, even_odd ? ALTERNATE : WINDING);
  ::BeginPath(hdc);
  ReadPathInto(r, hdc, t);
  ::EndPath(hdc);
  ::SelectClipPath(hdc, RGN_AND);
}

// The last font DrawTextRun created. Consecutive runs nearly always want the
// same face, size and angle: reuse it rather than creating and deleting an
// HFONT per run. Never left selected into the DC between runs;
// RenderVectorPage frees it.
struct TextFontCache {
  LOGFONTW lf = {};
  HFONT font = nullptr;

  HFONT Get(const LOGFONTW& wanted) {
    if (font != nullptr && std::memcmp(&lf, &wanted, sizeof(lf)) == 0) {
      return font;
    }
    Reset();
    lf = wanted;
    font = ::CreateFontIndirectW(&lf);
    return font;
  }

  void Reset() {
    if (font != nullptr) ::DeleteObject(font);
    font = nullptr;
  }

  ~TextFontCache() { Reset(); }
};

// Draws one gathered run (text_run_batch.h): ExtTextOutW with per-glyph
// advances when it came from positioned ops, GDI's own advances otherwise.
void DrawTextRun(HDC hdc, TextFontCache* fonts, const TextRun& run) {
  LOGFONTW lf;
  if (run.style.size() != sizeof(lf)) return;
  std::memcpy(&lf, run.style.data(), sizeof(lf));
  HFONT font = fonts->Get(lf);
  HGDIOBJ old_font = ::SelectObject(hdc, font);
  const UINT old_align =
      ::SetTextAlign(hdc, TA_LEFT | TA_BASELINE | TA_NOUPDATECP);
  ::SetBkMode(hdc, TRANSPARENT);
  ::SetTextColor(hdc, static_cast<COLORREF>(run.color));
  ::ExtTextOutW(hdc, static_cast<int>(run.x), static_cast<int>(run.y), 0,
                nullptr, run.text.c_str(), static_cast<UINT>(run.text.size()),
                run.dx.empty() ? nullptr : run.dx.data());
  ::SetTextAlign(hdc, old_align);
  ::SelectObject(hdc, old_font);
}

// Reads one text op and hands it to |batch|, which draws through DrawTextRun
// once the run it belongs to is complete.
void ReplayText(StreamReader* r, HDC hdc, const DeviceTransform& t,
                TextFontCache* fonts, TextRunBatcher* batch) {
  uint8_t alpha = 255;
  COLORREF color = ReadRgb(r, &alpha);
  const uint8_t flags = r->U8();
  double m[6];
  for (int i = 0; i < 6; i++) m[i] = r->F32();
  r->F32();  // nominal font size - we derive the on-page size from the matrix
  const uint16_t len = r->U16();
  if (!r->Remaining(len)) return;
  const char* utf8 = reinterpret_cast<const char*>(r->p);
  const int utf8_len = static_cast<int>(len);
  r->p += len;
  if (alpha == 0 || len == 0) return;

  // The matrix maps em space (1.0 = font size) to device points. The em height
  // on the page is the length of the y-basis; the baseline sits at (e, f), and
  // the run's rotation is the angle of the x-basis.
  const double a = m[0], b = m[1], c = m[2], d = m[3], e = m[4], f = m[5];
  const double em_height = std::hypot(c, d);
  const double angle = std::atan2(b, a);  // radians, GDI counts anti-clockwise
  int height_px = static_cast<int>(std::lround(em_height * t.scale_y));
  if (height_px < 1) height_px = 1;

  int wide_len = ::MultiByteToWideChar(CP_UTF8, 0, utf8, utf8_len, nullptr, 0);
  if (wide_len <= 0) return;
  std::wstring wide(static_cast<size_t>(wide_len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8, utf8_len, &wide[0], wide_len);

  LOGFONTW lf = {};
  lf.lfHeight = -height_px;  // negative = character height (cell minus leading)
  lf.lfWeight = (flags & 0x01) ? FW_BOLD : FW_NORMAL;
  lf.lfItalic = (flags & 0x02) ? TRUE : FALSE;
  // Escapement/orientation are in tenths of a degree, measured anti-clockwise.
  const int tenths =
      static_cast<int>(std::lround(-angle * 1800.0 / 3.14159265358979));
  lf.lfEscapement = tenths;
  lf.lfOrientation = tenths;
  lf.lfCharSet = DEFAULT_CHARSET;
  lf.lfOutPrecision = OUT_TT_PRECIS;  // prefer a scalable (TrueType) face
  // VPR1 flag 0x04 is the explicit Verdana family hint for this GDI path.
  wcscpy_s(lf.lfFaceName, (flags & 0x04) ? L"Verdana" : L"Arial");

  // Device origin unrounded: the batcher rounds it exactly as t.X/t.Y do.
  batch->Add(&lf, sizeof(lf), static_cast<uint32_t>(color),
             e * t.scale + t.off_x, f * t.scale_y + t.off_y, tenths == 0,
             wide.c_str(), wide.size(), [&](const TextRun& run) {
               DrawTextRun(hdc, fonts, run);
             });
}

void ReplayImage(StreamReader* r, HDC hdc, const DeviceTransform& t) {
  double m[6];
  for (int i = 0; i < 6; i++) m[i] = r->F32();
  const uint32_t w = r->U32();
  const uint32_t h = r->U32();
  const size_t pixels = static_cast<size_t>(w) * h * 4;
  if (w == 0 || h == 0 || !r->Remaining(pixels)) {
    return;  // Remaining() has flagged any overrun; nothing safe to draw
  }
  const uint8_t* rgba = r->p;
  r->p += pixels;

  // Our rows are top-down, premultiplied RGBA. StretchDIBits with SRCCOPY
  // ignores the alpha channel, so composite each pixel over the white paper
  // first: out = src_premultiplied + white*(1 - a) = src + (255 - a). That
  // keeps a semi-transparent image (an /SMask or stencil) from printing
  // darkened toward black. Store the result as BGR for the DIB.
  std::vector<uint8_t> bgra(pixels);
  for (size_t i = 0; i < static_cast<size_t>(w) * h; i++) {
    const uint8_t inv = static_cast<uint8_t>(255 - rgba[i * 4 + 3]);
    bgra[i * 4 + 0] = static_cast<uint8_t>(rgba[i * 4 + 2] + inv);  // B
    bgra[i * 4 + 1] = static_cast<uint8_t>(rgba[i * 4 + 1] + inv);  // G
    bgra[i * 4 + 2] = static_cast<uint8_t>(rgba[i * 4 + 0] + inv);  // R
    bgra[i * 4 + 3] = 255;
  }
  BITMAPINFO bmi = {};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = static_cast<LONG>(w);
  bmi.bmiHeader.biHeight = -static_cast<LONG>(h);  // top-down
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;
  ::SetStretchBltMode(hdc, HALFTONE);
  ::SetBrushOrgEx(hdc, 0, 0, nullptr);

  // The transform maps the unit square (image space, y-up) to device points.
  // The encoder normalizes every quarter-turn and mirror to an upright quad
  // (a > 0, d < 0, b = c = 0), which is a plain rectangle blit.
  if (m[1] == 0 && m[2] == 0 && m[0] > 0 && m[3] < 0) {
    const LONG dst_x = t.X(m[4]);
    const LONG dst_y = t.Y(m[5] + m[3]);
    const LONG dst_w = t.X(m[4] + m[0]) - dst_x;
    const LONG dst_h = t.Y(m[5]) - dst_y;
    if (dst_w <= 0 || dst_h <= 0) return;
    ::StretchDIBits(hdc, dst_x, dst_y, dst_w, dst_h, 0, 0,
                    static_cast<int>(w), static_cast<int>(h), bgra.data(),
                    &bmi, DIB_RGB_COLORS, SRCCOPY);
    return;
  }

  // Anything else (skew, a non-right-angle rotation): blit the pixel grid
  // under a world transform. Pixel (px, py), top-down, sits at unit-square
  // (px / w, 1 - py / h); compose that with |m| and the points->printer
  // mapping into one XFORM.
  const int old_mode = ::SetGraphicsMode(hdc, GM_ADVANCED);
  if (old_mode == 0) return;  // no world transforms on this DC: skip it
  XFORM xf;
  xf.eM11 = static_cast<FLOAT>(m[0] / w * t.scale);
  xf.eM21 = static_cast<FLOAT>(-m[2] / h * t.scale);
  xf.eDx = static_cast<FLOAT>((m[2] + m[4]) * t.scale + t.off_x);
  xf.eM12 = static_cast<FLOAT>(m[1] / w * t.scale_y);
  xf.eM22 = static_cast<FLOAT>(-m[3] / h * t.scale_y);
  xf.eDy = static_cast<FLOAT>((m[3] + m[5]) * t.scale_y + t.off_y);
  if (::SetWorldTransform(hdc, &xf)) {
    ::StretchDIBits(hdc, 0, 0, static_cast<int>(w), static_cast<int>(h), 0, 0,
                    static_cast<int>(w), static_cast<int>(h), bgra.data(),
                    &bmi, DIB_RGB_COLORS, SRCCOPY);
    ::ModifyWorldTransform(hdc, nullptr, MWT_IDENTITY);
  }
  ::SetGraphicsMode(hdc, old_mode);
}

// Replays one page's op stream onto |hdc| between StartPage/EndPage. Returns
// false only when the page could not be started or ended (a decode error in
// the middle still runs EndPage to keep the DC sane).
bool RenderVectorPage(HDC hdc, const std::vector<uint8_t>& stream,
                      bool use_document_page_size, PrintJournal* journal,
                      size_t page) {
  if (stream.size() < 12) return false;
  StreamReader r{stream.data(), stream.data() + stream.size()};
  // Header: magic 'V' 'P' 'R' 1, then f32 page width/height in points.
  if (r.U8() != 'V' || r.U8() != 'P' || r.U8() != 'R' || r.U8() != 1) {
    return false;
  }
  const double page_w = r.F32();
  const double page_h = r.F32();
  if (!r.ok || !std::isfinite(page_w) || !std::isfinite(page_h) ||
      page_w <= 0 || page_h <= 0)
    return false;

  const int res_x = ::GetDeviceCaps(hdc, HORZRES);
  const int res_y = ::GetDeviceCaps(hdc, VERTRES);
  const int dpi_x = ::GetDeviceCaps(hdc, LOGPIXELSX);
  const int dpi_y = ::GetDeviceCaps(hdc, LOGPIXELSY);
  // Page size in printer pixels, then fit into the printable area.
  const double page_px_w = page_w / 72.0 * dpi_x;
  const double page_px_h = page_h / 72.0 * dpi_y;
  const double fit = std::min(res_x / page_px_w, res_y / page_px_h);
  DeviceTransform t;
  t.scale = dpi_x / 72.0 * (use_document_page_size ? 1.0 : fit);
  t.scale_y = use_document_page_size ? dpi_y / 72.0 : t.scale;
  t.off_x = use_document_page_size ? -::GetDeviceCaps(hdc, PHYSICALOFFSETX)
                                   : (res_x - page_px_w * fit) / 2.0;
  t.off_y = use_document_page_size ? -::GetDeviceCaps(hdc, PHYSICALOFFSETY)
                                   : (res_y - page_px_h * fit) / 2.0;

  journal->Stage(L"startPage", page);
  if (::StartPage(hdc) <= 0) return false;
  journal->Stage(L"drawPage", page);
  ::SetGraphicsMode(hdc, GM_ADVANCED);
  TextFontCache fonts;
  TextRunBatcher text;
  const auto draw_text = [&](const TextRun& run) {
    DrawTextRun(hdc, &fonts, run);
  };
  while (r.ok && r.p < r.end) {
    const uint8_t op = r.U8();
    // Gathered text draws before anything else touches the page or the DC
    // state, so paint order, clips and SaveDC/RestoreDC stay as recorded.
    if (op != 0x20) text.Flush(draw_text);
    switch (op) {
      case 0x01:
        ::SaveDC(hdc);
        break;
      case 0x02:
        ::RestoreDC(hdc, -1);
        break;
      case 0x10:
        ReplayFill(&r, hdc, t);
        break;
      case 0x11:
        ReplayStroke(&r, hdc, t);
        break;
      case 0x12:
        ReplayClip(&r, hdc, t);
        break;
      case 0x20:
        ReplayText(&r, hdc, t, &fonts, &text);
        break;
      case 0x30:
        ReplayImage(&r, hdc, t);
        break;
      default:
        r.ok = false;  // unknown op: stop rather than misread the rest
        break;
    }
  }
  text.Flush(draw_text);
  journal->Stage(L"endPage", page);
  const bool page_ok = ::EndPage(hdc) > 0;
  return r.ok && page_ok;
}

// Decodes encoded |bytes| (JPEG or PNG - WIC detects the container) into
// top-down 32bpp BGRA pixels. Returns false on any failure.
bool DecodeToBgra(const std::vector<uint8_t>& bytes, UINT* width, UINT* height,
                  std::vector<uint8_t>* pixels) {
  if (bytes.empty()) return false;
  ComPtr<IWICImagingFactory> factory;
  if (FAILED(::CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&factory)))) {
    return false;
  }
  ComPtr<IWICStream> stream;
  if (FAILED(factory->CreateStream(&stream))) return false;
  if (FAILED(stream->InitializeFromMemory(const_cast<BYTE*>(bytes.data()),
                                          static_cast<DWORD>(bytes.size())))) {
    return false;
  }
  ComPtr<IWICBitmapDecoder> decoder;
  if (FAILED(factory->CreateDecoderFromStream(
          stream.Get(), nullptr, WICDecodeMetadataCacheOnDemand, &decoder))) {
    return false;
  }
  ComPtr<IWICBitmapFrameDecode> frame;
  if (FAILED(decoder->GetFrame(0, &frame))) return false;
  ComPtr<IWICFormatConverter> converter;
  if (FAILED(factory->CreateFormatConverter(&converter))) return false;
  if (FAILED(converter->Initialize(frame.Get(), GUID_WICPixelFormat32bppBGRA,
                                   WICBitmapDitherTypeNone, nullptr, 0.0,
                                   WICBitmapPaletteTypeMedianCut))) {
    return false;
  }
  if (FAILED(converter->GetSize(width, height)) || *width == 0 ||
      *height == 0) {
    return false;
  }
  const UINT stride = *width * 4;
  const size_t total = static_cast<size_t>(stride) * *height;
  pixels->resize(total);
  return SUCCEEDED(converter->CopyPixels(
      nullptr, stride, static_cast<UINT>(total), pixels->data()));
}

// Blits one decoded BGRA page onto the printer DC, scaled to fit the printable
// area, preserving aspect ratio and centred.
bool BlitPage(HDC hdc, UINT width, UINT height,
              const std::vector<uint8_t>& bgra, PrintJournal* journal,
              size_t page) {
  BITMAPINFO bmi = {};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = static_cast<LONG>(width);
  bmi.bmiHeader.biHeight = -static_cast<LONG>(height);  // negative => top-down
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  const int page_w = ::GetDeviceCaps(hdc, HORZRES);
  const int page_h = ::GetDeviceCaps(hdc, VERTRES);
  const double scale = std::min(static_cast<double>(page_w) / width,
                                static_cast<double>(page_h) / height);
  const int draw_w = std::max(1, static_cast<int>(width * scale));
  const int draw_h = std::max(1, static_cast<int>(height * scale));
  const int off_x = (page_w - draw_w) / 2;
  const int off_y = (page_h - draw_h) / 2;

  journal->Stage(L"startPage", page);
  if (::StartPage(hdc) <= 0) return false;
  journal->Stage(L"drawPage", page);
  // HALFTONE gives the best downscale; it requires the brush origin reset.
  ::SetStretchBltMode(hdc, HALFTONE);
  ::SetBrushOrgEx(hdc, 0, 0, nullptr);
  const int result = ::StretchDIBits(
      hdc, off_x, off_y, draw_w, draw_h, 0, 0, static_cast<int>(width),
      static_cast<int>(height), bgra.data(), &bmi, DIB_RGB_COLORS, SRCCOPY);
  const bool blitted = result != static_cast<int>(GDI_ERROR) && result != 0;
  journal->Stage(L"endPage", page);
  const bool page_ok = ::EndPage(hdc) > 0;  // must run to keep the DC sane
  return blitted && page_ok;
}

}  // namespace

// ---------------------------------------------------------------------------
// PrintJournal
// ---------------------------------------------------------------------------

namespace {
constexpr wchar_t kLastJobValue[] = L"LastJob";
constexpr wchar_t kInterruptedJobValue[] = L"InterruptedJob";

std::wstring JournalKey() { return PrintSettingsKey() + L"\\Diagnostics"; }

uint64_t UnixMillis() {
  FILETIME now;
  ::GetSystemTimeAsFileTime(&now);
  const uint64_t ticks =
      (static_cast<uint64_t>(now.dwHighDateTime) << 32) | now.dwLowDateTime;
  // FILETIME counts 100 ns ticks from 1601-01-01.
  constexpr uint64_t kUnixEpochTicks = 116444736000000000ULL;
  return ticks < kUnixEpochTicks ? 0 : (ticks - kUnixEpochTicks) / 10000;
}

std::wstring ReadJournalValue(HKEY key, const wchar_t* name) {
  DWORD size = 0;
  if (::RegGetValueW(key, nullptr, name, RRF_RT_REG_SZ, nullptr, nullptr,
                     &size) != ERROR_SUCCESS ||
      size < sizeof(wchar_t) || size > 4096) {
    return {};
  }
  std::wstring text(size / sizeof(wchar_t), L'\0');
  if (::RegGetValueW(key, nullptr, name, RRF_RT_REG_SZ, nullptr, text.data(),
                     &size) != ERROR_SUCCESS) {
    return {};
  }
  text.resize(::wcsnlen(text.c_str(), text.size()));
  return text;
}

void WriteJournalValue(HKEY key, const wchar_t* name,
                       const std::wstring& text) {
  // Best effort: diagnostics must never fail or slow down the print job.
  ::RegSetValueExW(key, name, 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(text.c_str()),
                   static_cast<DWORD>((text.size() + 1) * sizeof(wchar_t)));
}
}  // namespace

PrintJournal::~PrintJournal() {
  if (key_ != nullptr) ::RegCloseKey(key_);
}

PrintJournal::PrintJournal(PrintJournal&& other) noexcept {
  *this = std::move(other);
}

PrintJournal& PrintJournal::operator=(PrintJournal&& other) noexcept {
  if (this == &other) return *this;
  if (key_ != nullptr) ::RegCloseKey(key_);
  key_ = std::exchange(other.key_, nullptr);
  route_ = std::move(other.route_);
  stage_ = std::move(other.stage_);
  format_ = std::move(other.format_);
  page_ = other.page_;
  pages_ = other.pages_;
  started_ms_ = other.started_ms_;
  submitted_ms_ = other.submitted_ms_;
  status_ = std::move(other.status_);
  return *this;
}

void PrintJournal::Start(bool direct) {
  if (key_ != nullptr) Finish(L"cancelled");
  if (::RegCreateKeyExW(HKEY_CURRENT_USER, JournalKey().c_str(), 0, nullptr, 0,
                        KEY_QUERY_VALUE | KEY_SET_VALUE, nullptr, &key_,
                        nullptr) != ERROR_SUCCESS) {
    key_ = nullptr;
    return;
  }
  // Still active means the process recording it never reached Finish.
  const std::wstring previous = ReadJournalValue(key_, kLastJobValue);
  if (previous.find(L";state=active;") != std::wstring::npos) {
    WriteJournalValue(key_, kInterruptedJobValue, previous);
  }
  route_ = direct ? L"direct" : L"systemDialog";
  stage_ = L"begin";
  format_.clear();
  page_ = 0;
  pages_ = 0;
  started_ms_ = UnixMillis();
  submitted_ms_ = 0;
  status_.reset();
  Write(L"active");
}

void PrintJournal::Stage(const wchar_t* stage, size_t page) {
  if (status_ != nullptr) status_->SetStage(stage);
  if (key_ == nullptr) return;
  stage_ = stage;
  page_ = page;
  Write(L"active");
}

void PrintJournal::Submitted(size_t pages, bool vector) {
  if (status_ != nullptr) status_->SetStage(L"submitted");
  if (key_ == nullptr) return;
  pages_ = pages;
  format_ = vector ? L"vector" : L"raster";
  stage_ = L"submitted";
  page_ = 0;
  submitted_ms_ = UnixMillis();
  Write(L"active");
}

void PrintJournal::Finish(const wchar_t* state) {
  status_.reset();
  if (key_ == nullptr) return;
  Write(state);
  ::RegCloseKey(key_);
  key_ = nullptr;
}

void PrintJournal::Write(const wchar_t* state) {
  std::wstring record = L"v1;state=";
  record += state;
  record += L";stage=" + stage_;
  record += L";page=" + std::to_wstring(page_);
  record += L";pages=" + std::to_wstring(pages_);
  record += L";route=" + route_;
  if (!format_.empty()) record += L";format=" + format_;
  record += L";started=" + std::to_wstring(started_ms_);
  if (submitted_ms_ != 0) {
    record += L";submitted=" + std::to_wstring(submitted_ms_);
  }
  record += L";updated=" + std::to_wstring(UnixMillis());
  WriteJournalValue(key_, kLastJobValue, record);
}

void PrintJournal::Read(std::wstring* last, std::wstring* interrupted) {
  last->clear();
  interrupted->clear();
  HKEY key = nullptr;
  if (::RegOpenKeyExW(HKEY_CURRENT_USER, JournalKey().c_str(), 0,
                      KEY_QUERY_VALUE, &key) != ERROR_SUCCESS) {
    return;
  }
  *last = ReadJournalValue(key, kLastJobValue);
  *interrupted = ReadJournalValue(key, kInterruptedJobValue);
  ::RegCloseKey(key);
}

// ---------------------------------------------------------------------------
// NativePrinter
// ---------------------------------------------------------------------------

bool NativePrinter::ListPrinters(std::vector<Destination>* printers) {
  error_.clear();
  printers->clear();
  const DWORD flags = PRINTER_ENUM_LOCAL | PRINTER_ENUM_CONNECTIONS;
  DWORD needed = 0, count = 0;
  ::SetLastError(ERROR_SUCCESS);
  ::EnumPrintersW(flags, nullptr, 4, nullptr, 0, &needed, &count);
  if (needed == 0) {
    return ::GetLastError() == ERROR_SUCCESS ||
           Fail(&error_, "Could not list installed printers");
  }
  std::vector<uint8_t> bytes(needed);
  if (!::EnumPrintersW(flags, nullptr, 4, bytes.data(), needed, &needed,
                       &count)) {
    return Fail(&error_, "Could not list installed printers");
  }
  DWORD chars = 0;
  ::GetDefaultPrinterW(nullptr, &chars);
  std::wstring default_printer(chars, L'\0');
  if (chars != 0 && ::GetDefaultPrinterW(default_printer.data(), &chars)) {
    default_printer.resize(::wcslen(default_printer.c_str()));
  } else {
    default_printer.clear();
  }
  const auto* entries = reinterpret_cast<const PRINTER_INFO_4W*>(bytes.data());
  for (DWORD i = 0; i < count; ++i) {
    if (entries[i].pPrinterName != nullptr) {
      const std::wstring name(entries[i].pPrinterName);
      printers->push_back({name, name == default_printer});
    }
  }
  return true;
}

bool NativePrinter::PrinterSettings(HWND owner, const Options& options,
                                    bool show_properties, Settings* settings) {
  error_.clear();
  PrinterDriver driver;
  std::vector<uint8_t> mode;
  if (!driver.Open(options.printer, &error_) ||
      !LoadMode(driver, options.printer, &mode, &error_))
    return false;
  if (show_properties) {
    if (!ApplyOptions(driver, options, &mode, &error_)) return false;
    std::vector<uint8_t> updated;
    if (!driver.Merge(owner, mode, true, &updated, &error_) ||
        !SaveMode(options.printer, updated, &error_))
      return false;
    mode = std::move(updated);
  }
  *settings = DescribeSettings(driver, options.printer, mode);
  return true;
}

bool NativePrinter::QueryPrintableArea(const Options& options, double width,
                                       double height, PrintableArea* area) {
  error_.clear();
  PrinterDriver driver;
  std::vector<uint8_t> mode;
  if (!driver.Open(options.printer, &error_) ||
      !LoadMode(driver, options.printer, &mode, &error_) ||
      !ApplyOptions(driver, options, &mode, &error_))
    return false;
  // Mirror Begin + End's configure_sheet exactly, so the measured offsets are
  // the ones the job will be spooled with (tray and duplex can change them).
  std::vector<uint8_t> merged;
  if (!driver.Merge(nullptr, mode, false, &merged, &error_)) return false;
  if (!SetPreparedSheet(reinterpret_cast<DEVMODEW*>(merged.data()), width,
                        height)) {
    error_ = "The prepared sheet has an unsupported paper size.";
    return false;
  }
  std::vector<uint8_t> sheet;
  if (!driver.Merge(nullptr, merged, false, &sheet, &error_)) return false;
  // An information context answers GetDeviceCaps without starting a job.
  const HDC ic =
      ::CreateICW(L"WINSPOOL", options.printer.c_str(), nullptr,
                  reinterpret_cast<const DEVMODEW*>(sheet.data()));
  if (ic == nullptr) return Fail(&error_, "Could not query the printer");
  const int dpi_x = ::GetDeviceCaps(ic, LOGPIXELSX);
  const int dpi_y = ::GetDeviceCaps(ic, LOGPIXELSY);
  if (dpi_x <= 0 || dpi_y <= 0) {
    ::DeleteDC(ic);
    error_ = "The printer reported no resolution.";
    return false;
  }
  const double sx = 72.0 / dpi_x;
  const double sy = 72.0 / dpi_y;
  const int physical_w = ::GetDeviceCaps(ic, PHYSICALWIDTH);
  const int physical_h = ::GetDeviceCaps(ic, PHYSICALHEIGHT);
  const int offset_x = ::GetDeviceCaps(ic, PHYSICALOFFSETX);
  const int offset_y = ::GetDeviceCaps(ic, PHYSICALOFFSETY);
  const int printable_w = ::GetDeviceCaps(ic, HORZRES);
  const int printable_h = ::GetDeviceCaps(ic, VERTRES);
  area->supported = MatchesPreparedSheet(ic, width, height);
  ::DeleteDC(ic);
  // The IC already reflects dmOrientation, so these are content-frame edges -
  // the same frame RenderVectorPage maps prepared points into.
  area->left = std::max(0, offset_x) * sx;
  area->top = std::max(0, offset_y) * sy;
  area->right = std::max(0, physical_w - printable_w - offset_x) * sx;
  area->bottom = std::max(0, physical_h - printable_h - offset_y) * sy;
  return true;
}

namespace {

// How much one job may buffer before StartDoc. Never below the fixed
// PrintPageBuffer floor, so small machines behave as before, but a machine
// with free memory can still print a large scanned document or many copies
// in one job: half of the physical memory available when the job begins,
// capped so a single job can't claim the whole of a very large machine.
size_t PrintJobBudget() {
  constexpr size_t kCeiling = size_t{8} << 30;
  size_t budget = PrintPageBuffer::kMaxBufferedBytes;
  MEMORYSTATUSEX memory = {};
  memory.dwLength = sizeof(memory);
  if (::GlobalMemoryStatusEx(&memory)) {
    const unsigned long long half = memory.ullAvailPhys / 2;
    const unsigned long long limit = std::min<unsigned long long>(
        half, std::min<unsigned long long>(
                  kCeiling, std::numeric_limits<size_t>::max()));
    budget = std::max(budget, static_cast<size_t>(limit));
  }
  return budget;
}

}  // namespace

bool NativePrinter::Begin(const std::wstring& document_name,
                          bool use_document_page_size, const Options& options) {
  if (spooling()) {
    // Its worker still owns the previous job, possibly inside a driver call
    // that never returns (#1377). Never start a second job beside it.
    error_ =
        "The previous print job is still being sent to the printer. Try "
        "again when it finishes, or restart the app if it never does.";
    return false;
  }
  Cancel();
  error_.clear();
  budget_bytes_ = PrintJobBudget();
  journal_.Start(!options.printer.empty());
  if (!options.printer.empty()) {
    journal_.Stage(L"configurePrinter");
    PrinterDriver driver;
    std::vector<uint8_t> mode;
    if (!driver.Open(options.printer, &error_) ||
        !LoadMode(driver, options.printer, &mode, &error_) ||
        !ApplyOptions(driver, options, &mode, &error_) ||
        !driver.Merge(nullptr, mode, false, &driver_mode_, &error_) ||
        !SaveMode(options.printer, driver_mode_, &error_)) {
      driver_mode_.clear();
      journal_.Finish(L"failed");
      return false;
    }
  }
  // "receiving" page N: N sheets have arrived and the app is preparing the
  // next one. A record that stops here never reached native submission.
  journal_.Stage(L"receiving", 0);
  doc_name_ = document_name;
  printer_ = options.printer;
  use_document_page_size_ = use_document_page_size;
  return true;
}

bool NativePrinter::AddPage(const std::vector<uint8_t>& image) {
  if (image.empty() ||
      image.size() > PrintPageBuffer::kMaxSheetBytes ||
      image.size() + sizeof(Page) > budget_bytes_ - buffered_bytes_) {
    error_ = "The print job exceeds the memory limit. Print fewer pages at once.";
    return false;
  }
  try {
    Page page;
    page.bytes = image;
    pages_.push_back(std::move(page));
  } catch (const std::bad_alloc&) {
    error_ = "Could not buffer the print page. Print fewer pages at once.";
    return false;
  }
  buffered_bytes_ += image.size() + sizeof(Page);
  journal_.Stage(L"receiving", pages_.size());
  return true;
}

bool NativePrinter::AddVectorPage(const std::vector<uint8_t>& stream) {
  Page page;
  page.is_vector = true;
  if (!VectorPageSize(stream, &page.width, &page.height)) {
    error_ = "The prepared print page is invalid.";
    return false;
  }
  if (budget_bytes_ - buffered_bytes_ < sizeof(Page)) {
    error_ = "The print job exceeds the memory limit. Print fewer pages at once.";
    return false;
  }
  // This runs on the platform thread, so compressing every sheet would stall
  // the window while a large scan transfers. Keep sheets raw (a block copy)
  // until the job has buffered kRawBufferedBytes, and only then pay for
  // compression to fit the rest of the job in its budget.
  constexpr size_t kRawBufferedBytes = size_t{256} << 20;
  const bool compress =
      stream.size() > kRawBufferedBytes - std::min(buffered_bytes_,
                                                   kRawBufferedBytes);
  COMPRESSOR_HANDLE compressor = nullptr;
  // Buffer mode on bounded blocks stores the original sizes safely and avoids
  // allocating a second uncompressed page while transferring a large scan.
  if (compress) {
    ::CreateCompressor(COMPRESS_ALGORITHM_XPRESS_HUFF, nullptr, &compressor);
  }
  const bool packed = page.packed.Pack(
      stream, budget_bytes_ - buffered_bytes_ - sizeof(Page),
      [&](const uint8_t* input, size_t bytes, uint8_t* output, size_t capacity) {
        SIZE_T written = 0;
        return compressor != nullptr &&
                       ::Compress(compressor, input, bytes, output, capacity,
                                  &written)
                   ? static_cast<size_t>(written)
                   : size_t{0};
      });
  if (compressor != nullptr) ::CloseCompressor(compressor);
  if (!packed) {
    error_ = "The print job exceeds the memory limit. Print fewer pages at once.";
    return false;
  }
  const size_t bytes = page.packed.retained_bytes() + sizeof(Page);
  try {
    pages_.push_back(std::move(page));
  } catch (const std::bad_alloc&) {
    error_ = "Could not buffer the print page. Print fewer pages at once.";
    return false;
  }
  buffered_bytes_ += bytes;
  journal_.Stage(L"receiving", pages_.size());
  return true;
}

void NativePrinter::End(HWND owner, EndCallback done) {
  auto status = std::make_shared<PrintSpoolStatus>();
  status->sheets = pages_.size();
  journal_.Track(status);
  journal_.Submitted(pages_.size(),
                     !pages_.empty() && pages_.front().is_vector);
  // Take ownership of the accumulated job and reset first, so every path
  // below leaves this instance idle for the next one.
  auto job = std::make_shared<Job>();
  job->pages.swap(pages_);
  buffered_bytes_ = 0;
  job->name = std::move(doc_name_);
  doc_name_.clear();
  job->prepared = use_document_page_size_;
  use_document_page_size_ = false;
  job->printer = std::move(printer_);
  printer_.clear();
  job->mode = std::move(driver_mode_);
  driver_mode_.clear();
  error_.clear();
  auto finish = [](Job* ended, bool printed) {
    ended->journal.Finish(printed                ? L"printed"
                          : ended->error.empty() ? L"cancelled"
                                                 : L"failed");
  };
  job->journal = std::move(journal_);
  spooling_ = status;
  bool ready = !job->pages.empty();
  if (!ready) {
    job->error = "There are no pages to print.";
  } else if (job->printer.empty()) {
    // The legacy route's dialog is modal to the window, so it stays here.
    ready = ChooseSystemPrinter(owner, job.get());
    if (ready && job->hdc == nullptr) {
      ready = Fail(&job->error, "Could not create the printer context");
    }
  }
  if (!ready) {
    finish(job.get(), false);
    status->running = false;
    error_ = job->error;
    done(false, job->error);
    return;
  }
  // Copyable, so it can run inline if no thread can be started.
  auto spool = [job, status, done, finish]() {
    // WIC (raster sheets) needs COM. Run inline, on the platform thread, the
    // apartment that thread already has serves just as well.
    const HRESULT com = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    bool printed = false;
    if (FAILED(com) && com != RPC_E_CHANGED_MODE) {
      if (job->hdc != nullptr) ::DeleteDC(job->hdc);
      job->error = "Could not initialize the print spooler thread.";
    } else {
      printed = Spool(job.get(), status.get());
      if (SUCCEEDED(com)) ::CoUninitialize();
    }
    finish(job.get(), printed);
    status->running = false;
    done(printed, job->error);
  };
  try {
    std::thread(spool).detach();
  } catch (const std::system_error&) {
    spool();
  }
}

bool NativePrinter::ChooseSystemPrinter(HWND owner, Job* job) {
  job->journal.Stage(L"systemDialog");
  PRINTDLGEXW pd = {};
  pd.lStructSize = sizeof(pd);
  pd.hwndOwner = owner;
  pd.Flags = PD_RETURNDC | PD_NOPAGENUMS | PD_NOSELECTION |
             PD_USEDEVMODECOPIESANDCOLLATE;
  pd.nStartPage = START_PAGE_GENERAL;
  pd.hDevMode = LoadPrintBlock(kDevModeValue);
  pd.hDevNames = LoadPrintBlock(kDevNamesValue);
  pd.nCopies = 1;
  if (job->prepared) {
    // Without a saved printer, fetch the system default's DEVMODE so the
    // dialog starts on the prepared paper size on the very first print too.
    if (pd.hDevMode == nullptr) {
      FreePrintDialogBlocks(pd.hDevMode, pd.hDevNames);
      pd.hDevNames = nullptr;
      PRINTDLGW defaults = {};
      defaults.lStructSize = sizeof(defaults);
      defaults.Flags = PD_RETURNDEFAULT;
      if (::PrintDlgW(&defaults)) {
        pd.hDevMode = defaults.hDevMode;
        pd.hDevNames = defaults.hDevNames;
      } else {
        FreePrintDialogBlocks(defaults.hDevMode, defaults.hDevNames);
      }
    }
    double width = 0, height = 0;
    // A vector page's stream lives packed in |packed|; its sheet size was
    // read once on arrival.
    if (pd.hDevMode != nullptr && job->pages.front().is_vector &&
        job->pages.front().width > 0 && job->pages.front().height > 0) {
      width = job->pages.front().width;
      height = job->pages.front().height;
      auto* mode = static_cast<DEVMODEW*>(::GlobalLock(pd.hDevMode));
      SetPreparedSheet(mode, width, height);
      if (mode != nullptr) ::GlobalUnlock(pd.hDevMode);
    }
  }
  // Use the extended Windows print UI rather than the legacy PrintDlg.
  // Besides being the preview-capable system surface on current Windows
  // releases, it distinguishes Print from Apply and Cancel. Persist Apply
  // too: changing a preference and closing the dialog should still affect the
  // next print.
  const HRESULT dialog_result = ::PrintDlgExW(&pd);
  if (SUCCEEDED(dialog_result) && (pd.dwResultAction == PD_RESULT_PRINT ||
                                   pd.dwResultAction == PD_RESULT_APPLY)) {
    SavePrintBlock(kDevModeValue, pd.hDevMode);
    SavePrintBlock(kDevNamesValue, pd.hDevNames);
  }
  if (FAILED(dialog_result) || pd.dwResultAction != PD_RESULT_PRINT) {
    if (pd.hDC != nullptr) ::DeleteDC(pd.hDC);
    FreePrintDialogBlocks(pd.hDevMode, pd.hDevNames);
    if (FAILED(dialog_result)) {
      job->error = "Could not open the Windows print dialog.";
    }
    return false;
  }
  // Keep the full selected driver's DEVMODE for per-page media changes. Its
  // private trailing bytes are required by many printer drivers.
  if (job->prepared && pd.hDevMode != nullptr) {
    const auto* mode =
        static_cast<const DEVMODEW*>(::GlobalLock(pd.hDevMode));
    const SIZE_T available = ::GlobalSize(pd.hDevMode);
    if (mode != nullptr && available >= sizeof(DEVMODEW) &&
        mode->dmSize >= sizeof(DEVMODEW) &&
        static_cast<SIZE_T>(mode->dmSize) + mode->dmDriverExtra <=
            available) {
      const auto* bytes = reinterpret_cast<const uint8_t*>(mode);
      job->mode.assign(bytes, bytes + mode->dmSize + mode->dmDriverExtra);
    }
    if (mode != nullptr) ::GlobalUnlock(pd.hDevMode);
  }
  FreePrintDialogBlocks(pd.hDevMode, pd.hDevNames);
  job->hdc = pd.hDC;
  job->print_to_file = (pd.Flags & PD_PRINTTOFILE) != 0;
  return true;
}

bool NativePrinter::Spool(Job* job, PrintSpoolStatus* status) {
  HDC hdc = job->hdc;
  job->hdc = nullptr;
  PrinterDriver direct_driver;
  if (!job->printer.empty()) {
    job->journal.Stage(L"createDC");
    if (!direct_driver.Open(job->printer, &job->error)) return false;
    if (!ValidMode(job->mode)) {
      job->error = "The selected printer's preferences are unavailable.";
      return false;
    }
    hdc = ::CreateDCW(L"WINSPOOL", job->printer.c_str(), nullptr,
                      reinterpret_cast<DEVMODEW*>(job->mode.data()));
  } else {
    job->journal.Stage(L"createDC");
  }
  if (hdc == nullptr)
    return Fail(&job->error, "Could not create the printer context");
  if (job->prepared && job->mode.empty()) {
    ::DeleteDC(hdc);
    job->error = "The selected printer's preferences are unavailable.";
    return false;
  }
  auto configure_sheet = [&](double width, double height) {
    if (!SetPreparedSheet(reinterpret_cast<DEVMODEW*>(job->mode.data()),
                          width, height)) {
      job->error = "The prepared sheet has an unsupported paper size.";
      return false;
    }
    if (!job->printer.empty()) {
      std::vector<uint8_t> updated;
      if (!direct_driver.Merge(nullptr, job->mode, false, &updated,
                               &job->error)) {
        return false;
      }
      job->mode = std::move(updated);
    }
    return true;
  };
  double configured_width = 0, configured_height = 0;
  if (job->prepared && job->pages.front().is_vector) {
    configured_width = job->pages.front().width;
    configured_height = job->pages.front().height;
    if (!configure_sheet(configured_width, configured_height)) {
      ::DeleteDC(hdc);
      if (job->error.empty()) {
        job->error = "The prepared print page is invalid.";
      }
      return false;
    }
    auto* mode = reinterpret_cast<DEVMODEW*>(job->mode.data());
    job->journal.Stage(L"resetDC");
    // Apply copies=1 before StartDoc, since some drivers capture the job's
    // copy count there rather than on the first StartPage.
    const HDC updated = ::ResetDCW(hdc, mode);
    if (updated == nullptr) {
      Fail(&job->error,
           "The printer could not apply the requested paper size");
      ::DeleteDC(hdc);
      return false;
    }
    hdc = updated;
    if (!MatchesPreparedSheet(hdc, configured_width, configured_height)) {
      ::DeleteDC(hdc);
      job->error =
          "The selected printer does not support the requested paper size.";
      return false;
    }
  }

  if (status->cancel_requested) {
    ::DeleteDC(hdc);
    return false;
  }

  DOCINFOW di = {};
  di.cbSize = sizeof(di);
  di.lpszDocName = job->name.empty() ? L"Document" : job->name.c_str();
  // PrintDlgEx reports the checkbox through Flags; a printer DC alone does
  // not carry it into StartDoc. FILE: asks Windows for the output filename
  // using its localized system prompt, then writes the selected driver's data.
  di.lpszOutput = job->print_to_file ? L"FILE:" : nullptr;
  job->journal.Stage(L"startDoc");
  ::SetLastError(ERROR_SUCCESS);
  if (::StartDocW(hdc, &di) <= 0) {
    if (::GetLastError() != ERROR_CANCELLED &&
        ::GetLastError() != ERROR_PRINT_CANCELLED) {
      Fail(&job->error, "Could not start the print job");
    }
    ::DeleteDC(hdc);
    return false;
  }

  bool ok = true;
  size_t page_number = 0;
  for (auto& page : job->pages) {
    // Abort between sheets on request: the spooler deletes the partial job,
    // so nothing prints. An empty error reports it as a cancellation.
    if (status->cancel_requested) {
      ok = false;
      break;
    }
    ++page_number;
    if (page.is_vector) {
      if (job->prepared) {
        const double width = page.width, height = page.height;
        if (width != configured_width || height != configured_height) {
          if (!configure_sheet(width, height)) {
            ok = false;
            break;
          }
          auto* mode = reinterpret_cast<DEVMODEW*>(job->mode.data());
          job->journal.Stage(L"resetDC", page_number);
          // ResetDC is legal between pages and may replace the handle. Never
          // continue on failure using the preceding sheet's media size.
          const HDC updated = ::ResetDCW(hdc, mode);
          if (updated == nullptr) {
            Fail(&job->error,
                 "The printer could not apply the requested paper size");
            ok = false;
            break;
          }
          hdc = updated;
          if (!MatchesPreparedSheet(hdc, width, height)) {
            job->error =
                "The selected printer does not support the requested paper "
                "size.";
            ok = false;
            break;
          }
          configured_width = width;
          configured_height = height;
        }
      }
      std::vector<uint8_t> sheet;
      DECOMPRESSOR_HANDLE decompressor = nullptr;
      ::CreateDecompressor(COMPRESS_ALGORITHM_XPRESS_HUFF, nullptr,
                          &decompressor);
      job->journal.Stage(L"decodePage", page_number);
      const bool unpacked = page.packed.Unpack(
          &sheet, [&](const uint8_t* input, size_t bytes, uint8_t* output,
                      size_t capacity) {
            SIZE_T written = 0;
            return decompressor != nullptr &&
                   ::Decompress(decompressor, input, bytes, output, capacity,
                                &written) &&
                   written == capacity;
          });
      if (decompressor != nullptr) ::CloseDecompressor(decompressor);
      if (!unpacked) {
        job->error = "Could not decode a buffered vector print page.";
        ok = false;
        break;
      }
      // Release the packed page before replaying its image operations.
      page.packed = PrintPageBuffer();
      if (!RenderVectorPage(hdc, sheet, job->prepared, &job->journal,
                            page_number)) {
        Fail(&job->error, "Could not print a page");
        ok = false;
        break;
      }
      status->sent = page_number;
      continue;
    }
    UINT w = 0;
    UINT h = 0;
    std::vector<uint8_t> bgra;
    job->journal.Stage(L"decodePage", page_number);
    if (!DecodeToBgra(page.bytes, &w, &h, &bgra)) {
      job->error = "Could not decode a print page.";
      ok = false;
      break;
    }
    if (!BlitPage(hdc, w, h, bgra, &job->journal, page_number)) {
      Fail(&job->error, "Could not print a page");
      ok = false;
      break;
    }
    status->sent = page_number;
  }

  if (ok) {
    job->journal.Stage(L"endDoc");
    if (::EndDoc(hdc) <= 0) {
      Fail(&job->error, "Could not finish the print job");
      ok = false;
    }
  } else {
    job->journal.Stage(L"abortDoc", page_number);
    ::AbortDoc(hdc);
  }
  job->journal.Stage(L"deleteDC");
  ::DeleteDC(hdc);
  return ok;
}

NativePrinter::Progress NativePrinter::progress() const {
  Progress current;
  if (spooling_ == nullptr) return current;
  current.running = spooling_->running;
  current.stage = spooling_->stage();
  current.sent = spooling_->sent;
  current.sheets = spooling_->sheets;
  return current;
}

void NativePrinter::Cancel() {
  if (spooling()) spooling_->cancel_requested = true;
  journal_.Finish(L"cancelled");
  doc_name_.clear();
  pages_.clear();
  buffered_bytes_ = 0;
  use_document_page_size_ = false;
  printer_.clear();
  driver_mode_.clear();
}
