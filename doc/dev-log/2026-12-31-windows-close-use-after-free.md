# Windows crash when closing a Flutter window

The Windows runner starts a headless engine and Dart creates the native
windows. A symbolized dump under full page heap showed an access violation
(`0xC0000005`, surfaced as `0xC000041D`) in `flutter_windows.dll` on close.

## Cause and workaround

In Flutter 3.50.3, `HostWindow::HandleMessage` dispatches `WM_NCDESTROY`
through `OnTopLevelWindowProc`. The engine's delegate calls
`WindowManager::HandleMessage`, where `active_windows_.erase(hwnd)` deletes
the very `HostWindow` handling the message. The delegate returns
`nullopt`, so dispatch falls through and the handler reads
`view_controller_` from the freed object.

Delegates run in registration order. The engine registers its own during
construction. The headless runner registers `WindowDestroyGuard` after
plugins and before `Run()`. This lets the engine erase the window first.
For `WM_NCDESTROY` the guard supplies the result of `DefWindowProcW` and
reports the message handled, so the handler returns immediately. All other
messages pass through. The legacy single-window runner is unchanged.

When the message loop ends or startup fails, the runner closes the
single-instance mutex handle immediately so a relaunch can skip the
five-second search for a message window. The message host, platform
channels and engine then go out of scope in that order before COM shuts down.

## Reproduce and verify

On a disposable Windows CI runner with Flutter 3.50.3, run these commands
from the repository root in PowerShell.

```powershell
flutter pub get
Push-Location app
flutter build windows --release
Pop-Location
./app/tool/windows_close_check.ps1 -App app/build/windows/x64/runner/Release
```

The check enables LocalDumps and full page heap for
`dart_pdf_editor_app.exe` (Image File Execution Options DWORDs
`GlobalFlag=0x02000000` and `PageHeapFlags=3`). Page heap makes the freed
memory inaccessible, exposing the stale read immediately. The script
requires CI because it changes machine-wide settings and removes the
values in a finally block.

To reproduce the fault, omit the guard registration and rebuild. With the
guard in place, two empty launches and two with the PDF fixture should
each show a window and exit with code zero after `WM_CLOSE`.

Remove the guard when the pinned engine no longer reads the window after
erasing it. Confirm that the same page heap check passes without the guard.
