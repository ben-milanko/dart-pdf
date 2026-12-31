#include "../runner/crash_note.h"

#include <windows.h>
#include <intrin.h>

#include <cstdio>
#include <cstdlib>
#include <string>

namespace {
volatile int* invalid;
volatile unsigned char sink;
__declspec(noinline) void Fault() { *invalid = 42; }

DWORD WINAPI Worker(void*) {
  Fault();
  return 1;
}

__declspec(noinline) void Overflow(unsigned depth) {
  volatile unsigned char page[8192];
  page[0] = static_cast<unsigned char>(depth);
  if (depth) Overflow(depth - 1);
  sink = page[0];
}

LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM w, LPARAM l) {
  if (message == WM_NCDESTROY) Fault();
  return DefWindowProcW(window, message, w, l);
}
}  // namespace

int wmain(int argc, wchar_t** argv) {
  if (argc < 2) return 1;
  std::wstring mode = argv[1];
  if (mode == L"event" && argc == 4) {
    auto fields = crash_note::FindEvent(_wtoi64(argv[2]), _wtoi64(argv[3]));
    for (const auto& field : fields) printf("%ls\n", field.c_str());
    return 0;
  }
  if (argc != 4) return 2;
  HANDLE file = CreateFileW(argv[3], GENERIC_READ | GENERIC_EXECUTE,
                            FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                            FILE_ATTRIBUTE_NORMAL, nullptr);
  HANDLE mapping =
      CreateFileMappingW(file, nullptr, PAGE_EXECUTE_READ, 0, 0, nullptr);
  auto pdf = MapViewOfFile(mapping, FILE_MAP_READ | FILE_MAP_EXECUTE, 0, 0, 0);
  if (!pdf) return 3;
  char stack[] = "private-stack-marker";
  auto heap = new wchar_t[64];
  wcscpy_s(heap, 64, L"private-heap-marker");
  const auto header = "DartPDF crash note 1\nApp: 16.7.1 (65), Direct download\n" +
                      crash_note::SystemLines();
  if (!crash_note::Install(argv[2], header)) return 4;
  if (mode == L"access") Fault();
  if (mode == L"thread") {
    HANDLE worker = CreateThread(nullptr, 0, Worker, nullptr, 0, nullptr);
    WaitForSingleObject(worker, INFINITE);
  }
  if (mode == L"overflow") Overflow(1000000);
  if (mode == L"mapped") {
    // The mapped PDF contains a deliberate invalid write at offset 64.
    auto target = static_cast<unsigned char*>(pdf) + 64;
    reinterpret_cast<void (*)()>(target)();
  }
  if (mode == L"destroy") {
    WNDCLASSW wc{};
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"CrashNoteTest";
    wc.lpfnWndProc = WindowProc;
    if (!RegisterClassW(&wc)) return 5;
    auto window = CreateWindowW(wc.lpszClassName, L"", WS_OVERLAPPEDWINDOW,
                                0, 0, 100, 100, nullptr, nullptr, wc.hInstance, nullptr);
    if (!window) return 6;
    DestroyWindow(window);
  }
  if (mode == L"abort") abort();
  if (mode == L"fastfail") __fastfail(FAST_FAIL_FATAL_APP_EXIT);
  printf("%s %ls", stack, heap);
  return 7;
}
