#include "crash_note.h"

#include <windows.h>
#include <dxgi.h>
#include <psapi.h>
#include <winevt.h>
#include <wrl/client.h>

#include <cstdio>
#include <cstring>
#include <string>

#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "wevtapi.lib")
#pragma comment(lib, "advapi32.lib")

namespace crash_note {
namespace {
// All crash-time storage is reserved before installing the filter. No
// symbolization, loader enumeration, formatting library or dynamic strings.
wchar_t file_path[32768];
wchar_t mapped[32768];
char note[4096];
DWORD used;
CONTEXT context;
LONG entered;
LPTOP_LEVEL_EXCEPTION_FILTER previous;

void Put(char c) {
  if (used < sizeof(note)) note[used++] = c;
}

void Append(const char* s) {
  while (*s) Put(*s++);
}

void Hex(DWORD value, bool pad) {
  for (int shift = 28; shift >= 0; shift -= 4) {
    unsigned digit = (value >> shift) & 15;
    if (digit || pad || !shift) {
      Put("0123456789abcdef"[digit]);
      pad = true;
    }
  }
}

// Reject the whole name on a mismatch. Never truncate or substitute
// individual characters from an arbitrary filename.
bool Module(const wchar_t* name, size_t length, char* out) {
  if (length < 5 || length > 40) return false;
  for (size_t i = 0; i < length; ++i) {
    wchar_t c = name[i];
    if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
    if (!(c >= 'a' && c <= 'z') && !(c >= '0' && c <= '9') &&
        c != '_' && c != '-' && c != '.') return false;
    out[i] = static_cast<char>(c);
  }
  out[length] = 0;
  const char* e = out + length - 4;
  return e[0] == '.' &&
         ((e[1] == 'd' && e[2] == 'l' && e[3] == 'l') ||
          (e[1] == 'e' && e[2] == 'x' && e[3] == 'e') ||
          (e[1] == 'd' && e[2] == 'r' && e[3] == 'v'));
}

bool Frame(DWORD64 pc) {
  MEMORY_BASIC_INFORMATION region;
  auto address = reinterpret_cast<void*>(pc);
  if (!VirtualQuery(address, &region, sizeof(region)) ||
      region.State != MEM_COMMIT || !region.AllocationBase) return false;
  auto offset = pc - reinterpret_cast<DWORD64>(region.AllocationBase);
  if (offset > MAXDWORD) return false;
  char name[41];
  const char* label = "other";
  if (region.Type == MEM_IMAGE) {
    DWORD n = K32GetMappedFileNameW(GetCurrentProcess(), address, mapped,
                                    ARRAYSIZE(mapped));
    if (n && n < ARRAYSIZE(mapped)) {
      DWORD start = n;
      while (start && mapped[start - 1] != L'\\') --start;
      if (Module(mapped + start, n - start, name)) label = name;
    }
  }
  Put('\n');
  Append(label);
  Append("+0x");
  Hex(static_cast<DWORD>(offset), false);
  return true;
}

void Walk(EXCEPTION_POINTERS* fault) {
  __try {
    context = *fault->ContextRecord;
    for (int i = 0; i < 32; ++i) {
#if defined(_M_ARM64)
      DWORD64 pc = context.Pc;
#else
      DWORD64 pc = context.Rip;
#endif
      if (!pc || !Frame(pc)) break;
      DWORD64 base = 0;
      auto entry = RtlLookupFunctionEntry(pc, &base, nullptr);
      if (entry) {
        void* data = nullptr;
        DWORD64 frame = 0;
        RtlVirtualUnwind(UNW_FLAG_NHANDLER, base, pc, entry, &context,
                         &data, &frame, nullptr);
      } else {
#if defined(_M_ARM64)
        if (pc == context.Lr) break;
        context.Pc = context.Lr;
#else
        context.Rip = *reinterpret_cast<DWORD64*>(context.Rsp);
        context.Rsp += sizeof(DWORD64);
#endif
      }
    }
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    // Retain complete frames preceding a damaged stack.
  }
}

LONG WINAPI Filter(EXCEPTION_POINTERS* fault) {
  if (InterlockedExchange(&entered, 1)) return EXCEPTION_CONTINUE_SEARCH;
  Append("\nStopped: ");
  Hex(fault->ExceptionRecord->ExceptionCode, true);
  Append("\nWhere:");
  DWORD start = used;
  Walk(fault);
  if (used > start) {
    HANDLE file = CreateFileW(file_path, GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                              FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file != INVALID_HANDLE_VALUE) {
      DWORD written;
      WriteFile(file, note, used, &written, nullptr);
      CloseHandle(file);
    }
  }
  return previous ? previous(fault) : EXCEPTION_CONTINUE_SEARCH;
}

std::string Graphics() {
  using Microsoft::WRL::ComPtr;
  ComPtr<IDXGIFactory1> factory;
  ComPtr<IDXGIAdapter1> adapter;
  DXGI_ADAPTER_DESC1 desc{};
  LARGE_INTEGER driver{};
  if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory))) ||
      FAILED(factory->EnumAdapters1(0, &adapter)) ||
      FAILED(adapter->GetDesc1(&desc)) ||
      FAILED(adapter->CheckInterfaceSupport(__uuidof(IDXGIDevice), &driver)) ||
      desc.VendorId > 0xffff || desc.DeviceId > 0xffff) return "unknown";
  const char* vendor = "Other";
  switch (desc.VendorId) {
    case 0x10de: vendor = "NVIDIA"; break;
    case 0x1002: case 0x1022: vendor = "AMD"; break;
    case 0x8086: vendor = "Intel"; break;
    case 0x5143: case 0x4d4f: vendor = "Qualcomm"; break;
    case 0x1414: vendor = "Microsoft"; break;
  }
  char line[96];
  sprintf_s(line, "%s %04x:%04x, driver %u.%u.%u.%u", vendor, desc.VendorId,
            desc.DeviceId, HIWORD(driver.HighPart), LOWORD(driver.HighPart),
            HIWORD(driver.LowPart), LOWORD(driver.LowPart));
  return line;
}
}  // namespace

bool Install(const std::wstring& path, const std::string& header) {
  if (used || path.empty() || path.size() >= ARRAYSIZE(file_path) ||
      header.empty() || header.size() > 512) return false;
  memcpy(file_path, path.c_str(), (path.size() + 1) * sizeof(wchar_t));
  Append(header.c_str());
  ULONG reserve = 64 * 1024;
  SetThreadStackGuarantee(&reserve);
  previous = SetUnhandledExceptionFilter(Filter);
  return true;
}

std::string SystemLines() {
  OSVERSIONINFOW os{};
  os.dwOSVersionInfoSize = sizeof(os);
  using Version = LONG(WINAPI*)(OSVERSIONINFOW*);
  auto proc = GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "RtlGetVersion");
  Version version;
  memcpy(&version, &proc, sizeof(version));
  DWORD ubr = 0, size = sizeof(ubr);
  if (!version || version(&os) ||
      RegGetValueW(HKEY_LOCAL_MACHINE,
                   L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion", L"UBR",
                   RRF_RT_REG_DWORD, nullptr, &ubr, &size)) return {};
#if defined(_M_ARM64)
  const char* arch = "arm64";
#else
  const char* arch = "x64";
#endif
  return "System: Windows " + std::to_string(os.dwMajorVersion) + "." +
         std::to_string(os.dwMinorVersion) + "." +
         std::to_string(os.dwBuildNumber) + "." + std::to_string(ubr) +
         ", " + arch + "\nGraphics: " + Graphics();
}

namespace {
// Classic providers return hex strings. Manifest-based providers may
// expose the same fields as typed integers through EvtRender.
const wchar_t* HexField(const EVT_VARIANT& field, wchar_t (&buffer)[17]) {
  switch (field.Type) {
    case EvtVarTypeString:
      return field.StringVal;
    case EvtVarTypeHexInt32:
    case EvtVarTypeUInt32:
      swprintf_s(buffer, L"%x", static_cast<unsigned>(field.UInt32Val));
      return buffer;
    case EvtVarTypeHexInt64:
    case EvtVarTypeUInt64:
      swprintf_s(buffer, L"%llx", field.UInt64Val);
      return buffer;
    default:
      return nullptr;
  }
}

struct EventHandle {
  EVT_HANDLE handle;
  ~EventHandle() { if (handle) EvtClose(handle); }
};

std::wstring Timestamp(long long ms) {
  if (ms <= 0 || ms > 253402300799999LL) return {};
  ULARGE_INTEGER ticks{};
  ticks.QuadPart = (ms + 11644473600000LL) * 10000;
  FILETIME time{ticks.LowPart, ticks.HighPart};
  SYSTEMTIME t{};
  if (!FileTimeToSystemTime(&time, &t)) return {};
  wchar_t text[32];
  swprintf_s(text, L"%04u-%02u-%02uT%02u:%02u:%02u.%03uZ", t.wYear,
             t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
  return text;
}
}  // namespace

std::vector<std::wstring> FindEvent(long long since_ms, long long until_ms) {
  auto start = Timestamp(since_ms), end = Timestamp(until_ms);
  if (start.empty() || end.empty() || since_ms >= until_ms) return {};
  auto query = L"*[System[Provider[@Name='Application Error'] and EventID=1000 "
               L"and TimeCreated[@SystemTime >= '" + start +
               L"' and @SystemTime < '" + end + L"']]]";
  EventHandle events{EvtQuery(nullptr, L"Application", query.c_str(),
                              EvtQueryChannelPath | EvtQueryReverseDirection)};
  // Values in EventData order. Positional XPath is refused here, and the
  // fields only have names on newer Windows. Never touch the later values:
  // they include the application and module paths.
  constexpr int kApp = 0, kVersion = 1, kModule = 3, kCode = 6, kOffset = 7;
  EventHandle fields{EvtCreateRenderContext(0, nullptr, EvtRenderContextUser)};
  if (!events.handle || !fields.handle) return {};
  for (int i = 0; i < 512; ++i) {
    EventHandle event{};
    DWORD count = 0, bytes = 0;
    if (!EvtNext(events.handle, 1, &event.handle, 500, 0, &count)) break;
    EVT_VARIANT values[256]{};
    if (!EvtRender(fields.handle, event.handle, EvtRenderEventValues,
                   sizeof(values), values, &bytes, &count) ||
        count <= kOffset) continue;
    if (values[kApp].Type != EvtVarTypeString ||
        values[kVersion].Type != EvtVarTypeString ||
        values[kModule].Type != EvtVarTypeString) continue;
    wchar_t code[17], offset[17];
    const auto app = values[kApp].StringVal;
    if (!app || _wcsicmp(app, L"dart_pdf_editor_app.exe")) continue;
    const auto exception = HexField(values[kCode], code);
    const auto relative = HexField(values[kOffset], offset);
    if (values[kVersion].StringVal && values[kModule].StringVal && exception &&
        relative) {
      return {app, values[kVersion].StringVal, values[kModule].StringVal,
              exception, relative};
    }
  }
  return {};
}
}  // namespace crash_note
