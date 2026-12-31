#ifndef DARTPDF_RUNNER_WINDOW_DESTROY_GUARD_H_
#define DARTPDF_RUNNER_WINDOW_DESTROY_GUARD_H_

#include <windows.h>

namespace dart_pdf {

// Flutter 3.50.3: during HostWindow::HandleMessage, OnTopLevelWindowProc
// first calls WindowManager::HandleMessage, which erases the HostWindow on
// WM_NCDESTROY but reports it unhandled. Supply the default result here so
// HostWindow::HandleMessage returns before reading the freed view_controller_.
// Remove once the engine stops accessing the window after erasing it.
inline bool WindowDestroyGuard(HWND hwnd, UINT message, WPARAM wparam,
                               LPARAM lparam, void*, LRESULT* result) {
  if (message != WM_NCDESTROY) return false;
  *result = ::DefWindowProcW(hwnd, message, wparam, lparam);
  return true;
}

}  // namespace dart_pdf

#endif  // DARTPDF_RUNNER_WINDOW_DESTROY_GUARD_H_
