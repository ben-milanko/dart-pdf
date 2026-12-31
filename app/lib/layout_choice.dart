import 'dart:async';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'layout_choice_dialog.dart';

/// One launch decision shared by all the native windows.
class LayoutChoice {
  LayoutChoice._(this._store, this._pending);

  static const _marker = 'dart_pdf_editor_app.toolbarLayoutChosen';
  static const _mode = 'dart_pdf_editor.editing.toolbarFloating';
  final SharedPreferences? _store;
  bool _pending;
  bool get pending => _pending;

  static Future<LayoutChoice> read() async {
    try {
      final store = await SharedPreferences.getInstance();
      // Some app services predate the two main preferences namespaces.
      final existing = store.getKeys().any((key) =>
          key == 'devtools.options' ||
          const [
            'dart_pdf_editor.',
            'dart_pdf_editor_app.',
            'dartpdf.',
            'digitalSignature.',
            'crashNotes.',
          ].any(key.startsWith));
      final pending =
          existing && !store.containsKey(_marker) && !store.containsKey(_mode);
      if (!pending && !store.containsKey(_marker)) {
        await store.setBool(_marker, true);
      }
      return LayoutChoice._(store, pending);
    } catch (_) {
      return LayoutChoice._(null, false);
    }
  }

  final _windows = <BuildContext, bool Function()>{};
  final _pointers = <int>{};
  BuildContext? _owner;
  bool _scheduled = false;
  final _startup = Completer<void>();

  /// Register before restore so even a pointer already down when it finishes
  /// is accounted for. A layout change affects every open window.
  void attach(BuildContext context, bool Function() quiet) {
    if (!_pending) return;
    if (_windows.isEmpty) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
      FocusManager.instance.addListener(_schedule);
    }
    _windows[context] = quiet;
  }

  void detach(BuildContext context) {
    if (_windows.remove(context) == null) return;
    if (context == _owner) _owner = null;
    if (_windows.isEmpty) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
      FocusManager.instance.removeListener(_schedule);
      _pointers.clear();
    } else {
      _schedule();
    }
  }

  void _pointer(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerPanZoomStartEvent) {
      _pointers.add(event.pointer);
    } else if (event is PointerUpEvent ||
        event is PointerCancelEvent ||
        event is PointerPanZoomEndEvent) {
      _pointers.remove(event.pointer);
      _schedule();
    }
  }

  PdfEditingPreferences? _prefs;

  /// The crash prompt waits for this only when a wide window is available.
  Future<void> afterRestore(PdfEditingPreferences prefs) async {
    if (!_pending) return;
    await prefs.ready;
    _prefs = prefs;
    _schedule();
    await _startup.future;
  }

  // Recheck after actual frames (resize, edit, route change). While busy or
  // compact, never drive a frame loop or leave a polling timer behind.
  void _schedule({bool wake = true}) {
    if (_prefs == null || !_pending || _windows.isEmpty || _owner != null) {
      return;
    }
    final binding = WidgetsBinding.instance;
    if (!_scheduled) {
      _scheduled = true;
      binding.addPostFrameCallback((_) {
        _scheduled = false;
        unawaited(_tryShow());
      });
    }
    if (wake) binding.ensureVisualUpdate();
  }

  bool _wide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= pdfCompactWidthOf(context);

  bool get _quiet {
    final focus = FocusManager.instance.primaryFocus?.context;
    return _pointers.isEmpty &&
        focus?.findAncestorStateOfType<EditableTextState>() == null &&
        _windows.entries.every(
            (e) => ModalRoute.of(e.key)?.isCurrent != false && e.value());
  }

  Future<void> _tryShow() async {
    if (!_pending || _owner != null || _windows.isEmpty) return;
    final context = _windows.keys.where(_wide).firstOrNull;
    if (context == null || !_quiet) {
      if (context == null && !_startup.isCompleted) _startup.complete();
      _schedule(wake: false);
      return;
    }
    _owner = context;
    final store = _store!;
    try {
      try {
        await store.reload();
      } catch (_) {
        _pending = false;
        return;
      }
      if (!context.mounted || _owner != context) return;
      if (!_wide(context) || !_quiet) return;
      if (store.containsKey(_marker) || store.containsKey(_mode)) {
        _pending = false;
        final mode = store.get(_mode);
        if (mode is bool) _prefs!.toolbarFloating = mode;
        if (!store.containsKey(_marker)) {
          store.setBool(_marker, true).ignore();
        }
        return;
      }
      final result = await showLayoutChoice(context, _prefs!);
      if (result == null || _owner != context) return;
      _pending = false;
      // A failed marker write must not leave a mode key masquerading as
      // a deliberate Settings switch on the next launch.
      var saved = false;
      try {
        if (await _prefs!.saveToolbarLayout(floating: result)) {
          saved = await store.setBool(_marker, true);
        }
      } catch (_) {
        // Shared preferences can either reject the write or return false.
      }
      if (!saved) {
        store.remove(_mode).ignore();
        store.remove(_marker).ignore();
      }
    } finally {
      if (_owner == context) _owner = null;
      if (!_pending) {
        if (!_startup.isCompleted) _startup.complete();
        for (final window in _windows.keys.toList()) {
          if (window.mounted) detach(window);
        }
      } else {
        _schedule();
      }
    }
  }
}
