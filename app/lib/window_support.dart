// Flutter's desktop windowing API remains experimental in 3.50. Keep every
// internal import and lifecycle assumption quarantined in this file so the
// rest of the app has a small, replaceable surface when Flutter publishes the
// API. DartPDF enables it before binding initialization, and the desktop native
// runners always use the matching headless engine bootstrap.

// ignore_for_file: implementation_imports, invalid_use_of_internal_member

import 'dart:async' show unawaited;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/src/foundation/_features.dart' show isWindowingEnabled;
import 'package:flutter/src/widgets/_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'build_channel.dart';

const Size _defaultWindowSize = Size(1100, 800);
final _windowLifetime = _WindowLifetime();

bool get _desktopPlatform => switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux =>
        true,
      _ => false,
    };

/// Enables Flutter's windowing owner for DartPDF's desktop process.
///
/// This must be called before [WidgetsFlutterBinding.ensureInitialized]. The
/// binding chooses its windowing owner during construction, so changing the
/// feature after that point is too late even though Flutter currently exposes
/// the feature gate as mutable internal state.
void enableDartPdfWindowing() {
  if (!kIsWeb &&
      _desktopPlatform &&
      defaultTargetPlatform != TargetPlatform.linux) {
    isWindowingEnabled = true;
  }
}

/// Whether this process can expose DartPDF's experimental multi-window UI.
///
bool get multiWindowSupported =>
    isWindowingEnabled && !kIsWeb && _desktopPlatform;

/// Starts DartPDF with an explicit primary native window when the experimental
/// path is enabled, otherwise uses the unchanged single-window bootstrap.
void runDartPdfApp(Widget root) {
  if (!multiWindowSupported) {
    runApp(root);
    return;
  }

  final registry = _DartPdfWindowRegistry();
  late final _RegisteredWindowDelegate delegate;
  late final WindowController controller;
  final closeCoordinator = DartPdfWindowCloseCoordinator(
    closeWindow: () => delegate.requestClose(controller),
  );
  late final _DartPdfWindowEntry entry;
  _windowLifetime.opened();
  delegate = _RegisteredWindowDelegate(
    onUnregister: () => registry.unregister(entry),
    closeCoordinator: closeCoordinator,
    onDestroyed: _windowLifetime.closed,
  );
  controller = WindowController(
    size: _defaultWindowSize,
    title: kProductDisplayName,
    delegate: delegate,
  );
  entry = _DartPdfWindowEntry(
    controller: controller,
    builder: (_) => DartPdfWindowCloseScope(
      coordinator: closeCoordinator,
      child: root,
    ),
  );
  registry.register(entry);
  controller.activate();
  runWidget(_DartPdfWindowHost(registry: registry));
}

/// Opens a new top-level window and returns whether it was registered.
///
/// Returning a result matters for tab handoff: the source tab is removed only
/// after the destination window exists, so a platform failure cannot lose an
/// unsaved document.
bool openRegularWindow(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  Size size = _defaultWindowSize,
}) {
  if (!multiWindowSupported) return false;
  final registry = _DartPdfWindowRegistryScope.maybeOf(context);
  if (registry == null) return false;

  try {
    late final _DartPdfWindowEntry entry;
    late final _RegisteredWindowDelegate delegate;
    late final WindowController controller;
    final closeCoordinator = DartPdfWindowCloseCoordinator(
      closeWindow: () => delegate.requestClose(controller),
    );
    _windowLifetime.opened();
    delegate = _RegisteredWindowDelegate(
      onUnregister: () => registry.unregister(entry),
      closeCoordinator: closeCoordinator,
      onDestroyed: _windowLifetime.closed,
    );
    controller = WindowController(
      size: size,
      title: title,
      delegate: delegate,
    );
    entry = _DartPdfWindowEntry(
      controller: controller,
      builder: (context) => DartPdfWindowCloseScope(
        coordinator: closeCoordinator,
        child: builder(context),
      ),
    );
    registry.register(entry);
    controller.activate();
    return true;
  } on UnsupportedError {
    _windowLifetime.abandonOpen();
    return false;
  }
}

/// Keeps the window registry outside every native view.
///
/// Flutter's stock [WindowManager] is designed to sit inside an existing view.
/// DartPDF's engine-owned runner deliberately has no implicit view, and putting
/// the manager inside the primary window would make every secondary window a
/// descendant of that primary view. This root host lets the primary close while
/// a secondary remains alive and treats every regular window as an equal view.
class _DartPdfWindowHost extends StatelessWidget {
  const _DartPdfWindowHost({required this.registry});

  final _DartPdfWindowRegistry registry;

  @override
  Widget build(BuildContext context) {
    return _DartPdfWindowRegistryScope(
      registry: registry,
      child: ListenableBuilder(
        listenable: registry,
        builder: (context, _) => ViewCollection(
          views: [
            for (final entry in registry.entries)
              Window(
                key: ObjectKey(entry.controller),
                controller: entry.controller,
                child: DartPdfNativeWindowScope(
                  windowHandle: entry.windowHandle,
                  child: entry.builder(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DartPdfWindowRegistry extends ChangeNotifier {
  final List<_DartPdfWindowEntry> _entries = [];

  List<_DartPdfWindowEntry> get entries => List.unmodifiable(_entries);

  void register(_DartPdfWindowEntry entry) {
    _entries.add(entry);
    notifyListeners();
  }

  void unregister(_DartPdfWindowEntry entry) {
    if (_entries.remove(entry)) notifyListeners();
  }
}

class _DartPdfWindowEntry {
  const _DartPdfWindowEntry({
    required this.controller,
    required this.builder,
  });

  final WindowController controller;
  final WidgetBuilder builder;

  /// Flutter 3.50 exposes the platform controller's HWND, NSWindow, or
  /// GtkWindow as a pointer. Keep the platform casts quarantined here beside
  /// the rest of the experimental API: every desktop implementation exposes
  /// the same `windowHandle.address` shape even though the common controller
  /// interface intentionally does not yet declare it.
  int get windowHandle {
    final dynamic platformController = controller;
    final dynamic handle = platformController.windowHandle;
    return handle.address as int;
  }
}

/// Supplies the direct native handle for the [Window] containing a
/// subtree. Tab dragging uses it to route a desktop pointer release back to the
/// correct Flutter view.
class DartPdfNativeWindowScope extends InheritedWidget {
  const DartPdfNativeWindowScope({
    super.key,
    required this.windowHandle,
    required super.child,
  });

  final int windowHandle;

  static int? maybeHandleOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DartPdfNativeWindowScope>()
      ?.windowHandle;

  @override
  bool updateShouldNotify(DartPdfNativeWindowScope oldWidget) =>
      windowHandle != oldWidget.windowHandle;
}

class _DartPdfWindowRegistryScope extends InheritedWidget {
  const _DartPdfWindowRegistryScope({
    required this.registry,
    required super.child,
  });

  final _DartPdfWindowRegistry registry;

  static _DartPdfWindowRegistry? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_DartPdfWindowRegistryScope>()
      ?.registry;

  @override
  bool updateShouldNotify(_DartPdfWindowRegistryScope oldWidget) =>
      !identical(registry, oldWidget.registry);
}

/// Per-window close handshake used by [EditorScreen] without exposing
/// Flutter's internal controller classes outside this file.
class DartPdfWindowCloseCoordinator {
  DartPdfWindowCloseCoordinator({Future<void> Function()? closeWindow})
      : _closeWindow = closeWindow;

  final Future<void> Function()? _closeWindow;
  Object? _owner;
  Future<bool> Function()? _handler;

  void register(Object owner, Future<bool> Function() handler) {
    _owner = owner;
    _handler = handler;
  }

  void unregister(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _handler = null;
  }

  Future<bool> requestClose() => _handler?.call() ?? Future<bool>.value(true);

  /// Requests the containing native window to close through the same delegate
  /// handshake as its title-bar close button.
  Future<void> closeWindow() => _closeWindow?.call() ?? Future<void>.value();
}

class DartPdfWindowCloseScope extends InheritedWidget {
  const DartPdfWindowCloseScope({
    super.key,
    required this.coordinator,
    required super.child,
  });

  final DartPdfWindowCloseCoordinator coordinator;

  static DartPdfWindowCloseCoordinator? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DartPdfWindowCloseScope>()
      ?.coordinator;

  @override
  bool updateShouldNotify(DartPdfWindowCloseScope oldWidget) =>
      !identical(coordinator, oldWidget.coordinator);
}

@visibleForTesting
WindowControllerDelegate createWindowDelegateForTest({
  required DartPdfWindowCloseCoordinator closeCoordinator,
  required VoidCallback onUnregister,
  required VoidCallback onDestroyed,
}) =>
    _RegisteredWindowDelegate(
      closeCoordinator: closeCoordinator,
      onUnregister: onUnregister,
      onDestroyed: onDestroyed,
    );

/// Removes a registered window from the registry exactly once as it closes.
///
/// The close-request path unregisters before destroying the controller, as the
/// 3.47 API contract requests. [onWindowDestroyed] is a fallback for a window
/// the platform destroys without first issuing a close request.
class _RegisteredWindowDelegate with WindowControllerDelegate {
  _RegisteredWindowDelegate({
    this.onUnregister,
    required this.closeCoordinator,
    required this.onDestroyed,
  });

  final VoidCallback? onUnregister;
  final DartPdfWindowCloseCoordinator closeCoordinator;
  final VoidCallback onDestroyed;
  bool _unregistered = false;
  bool _closePending = false;
  bool _destroyed = false;

  void _unregister() {
    if (_unregistered) return;
    _unregistered = true;
    onUnregister?.call();
  }

  Future<void> requestClose(WindowController controller) async {
    if (_closePending || _destroyed || _unregistered) return;
    _closePending = true;
    // WM_CLOSE need not flush microtasks. Schedule the handshake itself so
    // even an idle window can close without another input event.
    try {
      await Future<void>(() async {
        if (_destroyed) return;
        final allowed = await closeCoordinator.requestClose();
        if (!allowed || _destroyed) return;

        // A dialog click can resume this await inside Flutter's pointer
        // dispatch. On merged threads the engine still uses the view after
        // Dart returns, so destroy it only from a fresh event-loop turn.
        await Future<void>(() {
          if (_destroyed) return;
          _unregister();
          controller.destroy();
        });
      });
    } finally {
      _closePending = false;
    }
  }

  @override
  void onWindowCloseRequested(WindowController controller) {
    unawaited(requestClose(controller));
  }

  @override
  void onWindowDestroyed() {
    if (_destroyed) return;
    _destroyed = true;
    _unregister();
    onDestroyed();
    super.onWindowDestroyed();
  }
}

class _WindowLifetime {
  int _count = 0;

  void opened() => _count++;

  void abandonOpen() {
    if (_count > 0) _count--;
  }

  void closed() {
    if (_count > 0) _count--;
    if (_count == 0) {
      // The headless runners have no template view/window to end their event
      // loop. System.exitApplication is implemented by all three desktop
      // embedders (unlike SystemNavigator.pop on Windows) and gives each engine
      // a clean required-exit path after every window has confirmed closure.
      unawaited(
        ServicesBinding.instance.exitApplication(ui.AppExitType.required),
      );
    }
  }
}
