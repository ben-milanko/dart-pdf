import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The channel the macOS runner's `RenderDiagnostics.swift` listens on.
///
/// Native → Dart: `snapshot` (returns [RenderDiagnostics.snapshot]).
/// Dart → native: `report` with `{reason, dart}`; the runner adds its own
/// window/screen/display-link state and writes one line to the unified log.
/// Dart → native: `rebindDisplayLinks` with `{reason}`; the runner rebuilds
/// every Flutter window's CVDisplayLink for its current screen
/// (`DisplayLinkRepair.swift`) and returns how many it rebound.
const renderDiagnosticsChannel =
    MethodChannel('dev.milanko.dartpdf/render_diagnostics');

/// What [RenderStallWatchdog.tick] noticed.
enum RenderWatchdogEventKind {
  /// A frame has been scheduled for at least the threshold and none was drawn.
  stalled,

  /// Frames are flowing again after a reported stall.
  recovered,
}

@immutable
class RenderWatchdogEvent {
  const RenderWatchdogEvent(this.kind, this.duration);

  final RenderWatchdogEventKind kind;

  /// How long the frame had been pending ([RenderWatchdogEventKind.stalled])
  /// or how long the stall lasted ([RenderWatchdogEventKind.recovered]).
  final Duration duration;
}

/// Detects "a frame was requested and never arrived" (#1346).
///
/// Pure bookkeeping so the policy is unit-testable without a binding: the
/// owner reports every drawn frame with [frameDrawn] and calls [tick] on a
/// timer with whether the scheduler is still waiting on a frame. A stall is a
/// frame that stays scheduled across ticks, with no frame drawn in between,
/// for [threshold]. It is reported once per episode, and at most once per
/// [minReportInterval]; a reported stall also reports its recovery.
///
/// A tick that arrives much later than [tickInterval] (the machine slept, or
/// the isolate was suspended) restarts the pending clock rather than counting
/// the gap: no vsync is owed while the displays are asleep, so the first tick
/// after a wake must not read as a stall.
class RenderStallWatchdog {
  RenderStallWatchdog({
    this.threshold = const Duration(seconds: 5),
    this.tickInterval = const Duration(seconds: 1),
    this.minReportInterval = const Duration(seconds: 60),
  });

  final Duration threshold;
  final Duration tickInterval;
  final Duration minReportInterval;

  int _framesDrawn = 0;
  DateTime? _lastFrameAt;
  int _framesAtLastTick = 0;
  DateTime? _lastTickAt;
  DateTime? _pendingSince;
  DateTime? _reportedStallSince;
  DateTime? _lastReportAt;
  int _stallsReported = 0;

  int get framesDrawn => _framesDrawn;
  DateTime? get lastFrameAt => _lastFrameAt;
  int get stallsReported => _stallsReported;

  /// When the currently pending frame was first observed, if one is.
  DateTime? get pendingSince => _pendingSince;

  /// Whether a reported stall has not recovered yet.
  bool get stalled => _reportedStallSince != null;

  void frameDrawn(DateTime now) {
    _framesDrawn++;
    _lastFrameAt = now;
  }

  RenderWatchdogEvent? tick({
    required DateTime now,
    required bool frameScheduled,
  }) {
    final lastTick = _lastTickAt;
    _lastTickAt = now;
    final progressed = _framesDrawn != _framesAtLastTick;
    _framesAtLastTick = _framesDrawn;

    if (progressed || !frameScheduled) {
      _pendingSince = null;
      final since = _reportedStallSince;
      if (since == null) return null;
      _reportedStallSince = null;
      return RenderWatchdogEvent(
        RenderWatchdogEventKind.recovered,
        _nonNegative(now.difference(since)),
      );
    }

    final gap = lastTick == null ? Duration.zero : now.difference(lastTick);
    if (_pendingSince == null ||
        gap < Duration.zero ||
        gap > tickInterval * 3) {
      _pendingSince = now;
      return null;
    }
    if (_reportedStallSince != null) return null;
    final pending = now.difference(_pendingSince!);
    if (pending < threshold) return null;
    final lastReport = _lastReportAt;
    if (lastReport != null &&
        now.difference(lastReport) < minReportInterval &&
        !now.isBefore(lastReport)) {
      return null;
    }
    _lastReportAt = now;
    _reportedStallSince = _pendingSince;
    _stallsReported++;
    return RenderWatchdogEvent(RenderWatchdogEventKind.stalled, pending);
  }

  static Duration _nonNegative(Duration d) => d.isNegative ? Duration.zero : d;
}

/// Render-state diagnostics for the macOS window freeze in #1346.
///
/// A release build has no Dart output in the unified log and no debugger, so
/// a frozen window left no evidence of whether the scheduler never asked for
/// a frame, asked and the engine never answered, or had frames disabled by a
/// stuck lifecycle. This keeps the few facts that tell those apart and hands
/// them to the native runner, which logs them next to its own window, screen
/// and display-link state:
///
/// - on demand, from the native **Help ▸ Dump Render State** item (AppKit
///   menu, so it works when every Flutter view is wedged);
/// - after a display reconfiguration or wake, from the runner;
/// - from [RenderStallWatchdog], when a frame stays scheduled for 5 s.
///
/// After reporting a stall the watchdog re-asks the engine for a frame
/// (`PlatformDispatcher.scheduleFrame`, harmless if one is already pending).
/// It also asks the runner to rebind every display link
/// ([rebindDisplayLinks]), which delivers a frame request parked on a link
/// whose display has gone away. While the stall lasts it asks again every
/// [rebindInterval], because a rebind made while CoreVideo still rejects the
/// display binds to a link that never ticks either. The recovery report says
/// how many rebinds it took, so the next occurrence shows what brought it
/// back.
class RenderDiagnostics with WidgetsBindingObserver {
  RenderDiagnostics._({
    required this.channel,
    required this.watchdog,
    required this.rebindInterval,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final MethodChannel channel;
  final RenderStallWatchdog watchdog;

  /// How often a stall that has not recovered asks for another rebind.
  final Duration rebindInterval;
  final DateTime Function() _clock;

  late final DateTime _installedAt;
  Timer? _timer;
  bool _rerequestedThisStall = false;
  int _rebindsThisStall = 0;
  DateTime? _lastRebindAt;
  final List<_RenderEvent> _events = [];
  static const _maxEvents = 16;

  static RenderDiagnostics? _instance;

  /// The installed instance, if any.
  static RenderDiagnostics? get instance => _instance;

  /// Installs the diagnostics on macOS (the only runner with the native half).
  /// Call after the binding is initialized. A no-op elsewhere and when called
  /// twice.
  static void installIfSupported() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
    install();
  }

  /// Installs unconditionally; tests inject the channel, watchdog and clock.
  @visibleForTesting
  static RenderDiagnostics install({
    MethodChannel channel = renderDiagnosticsChannel,
    RenderStallWatchdog? watchdog,
    Duration rebindInterval = const Duration(seconds: 30),
    DateTime Function()? clock,
    bool startTimer = true,
  }) {
    final existing = _instance;
    if (existing != null) return existing;
    final diagnostics = RenderDiagnostics._(
      channel: channel,
      watchdog: watchdog ?? RenderStallWatchdog(),
      rebindInterval: rebindInterval,
      clock: clock,
    );
    _instance = diagnostics;
    diagnostics._start(startTimer: startTimer);
    return diagnostics;
  }

  /// Removes the installed instance (tests).
  @visibleForTesting
  static void uninstall() {
    final diagnostics = _instance;
    if (diagnostics == null) return;
    _instance = null;
    diagnostics._timer?.cancel();
    WidgetsBinding.instance.removeObserver(diagnostics);
    diagnostics.channel.setMethodCallHandler(null);
    // A persistent frame callback cannot be removed; it checks [_instance].
  }

  void _start({required bool startTimer}) {
    _installedAt = _clock();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    binding.addPersistentFrameCallback(_onFrame);
    channel.setMethodCallHandler(_handleCall);
    if (startTimer) {
      _timer = Timer.periodic(watchdog.tickInterval, (_) => checkNow());
    }
  }

  void _onFrame(Duration _) {
    if (!identical(_instance, this)) return;
    watchdog.frameDrawn(_clock());
  }

  Future<Object?> _handleCall(MethodCall call) async {
    switch (call.method) {
      case 'snapshot':
        final reason = call.arguments is Map
            ? (call.arguments as Map)['reason'] as String?
            : null;
        if (reason != null) _record('native:$reason');
        return snapshot();
      default:
        throw MissingPluginException('${call.method} is not implemented');
    }
  }

  /// One watchdog step: reports a stall or a recovery to the runner, and
  /// keeps asking for display-link rebinds while a reported stall lasts.
  @visibleForTesting
  void checkNow() {
    final now = _clock();
    final event = watchdog.tick(
      now: now,
      frameScheduled: SchedulerBinding.instance.hasScheduledFrame,
    );
    if (event == null) {
      final last = _lastRebindAt;
      if (watchdog.stalled &&
          last != null &&
          (now.difference(last) >= rebindInterval || now.isBefore(last))) {
        _rebind(now, 'frame-stall-retry');
      }
      return;
    }
    switch (event.kind) {
      case RenderWatchdogEventKind.stalled:
        _record('stall');
        unawaited(report('frame-stall'));
        // Re-ask the engine directly: the binding's own scheduleFrame is a
        // no-op while hasScheduledFrame is already true, which is exactly the
        // state a dropped vsync request leaves behind. The engine drops it
        // too while its own request is still waiting on a vsync, so also
        // rebuild the display links that request may be waiting on.
        _rerequestedThisStall = true;
        SchedulerBinding.instance.platformDispatcher.scheduleFrame();
        _rebind(now, 'frame-stall');
      case RenderWatchdogEventKind.recovered:
        _record('recovered');
        unawaited(report('frame-stall-recovered', extra: {
          'stalledForMs': event.duration.inMilliseconds,
          'afterRerequest': _rerequestedThisStall,
          'displayLinkRebinds': _rebindsThisStall,
        }));
        _rerequestedThisStall = false;
        _rebindsThisStall = 0;
        _lastRebindAt = null;
    }
  }

  void _rebind(DateTime now, String reason) {
    _lastRebindAt = now;
    _rebindsThisStall++;
    _record('rebind:$reason');
    unawaited(rebindDisplayLinks(reason));
  }

  /// Asks the runner to rebind every Flutter window's display link. Returns
  /// how many it rebound, or null without the native half. Never throws.
  Future<int?> rebindDisplayLinks(String reason) async {
    try {
      return await channel.invokeMethod<int>(
        'rebindDisplayLinks',
        <String, Object?>{'reason': reason},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Sends a snapshot to the runner for logging. Never throws.
  Future<void> report(String reason, {Map<String, Object?>? extra}) async {
    try {
      await channel.invokeMethod<void>('report', <String, Object?>{
        'reason': reason,
        'dart': {...snapshot(), if (extra != null) ...extra},
      });
    } on MissingPluginException {
      // Runner without the native half (tests, other platforms).
    } on PlatformException {
      // Logging is best effort.
    }
  }

  /// The Dart half of a render-state dump. JSON-safe values only.
  Map<String, Object?> snapshot() {
    final now = _clock();
    final scheduler = SchedulerBinding.instance;
    final lastFrame = watchdog.lastFrameAt;
    final pending = watchdog.pendingSince;
    final dispatcher = scheduler.platformDispatcher;
    final renderViewIds = {
      for (final view in RendererBinding.instance.renderViews)
        view.flutterView.viewId,
    };
    return <String, Object?>{
      'uptimeMs': now.difference(_installedAt).inMilliseconds,
      'lifecycleState': ServicesBinding.instance.lifecycleState?.name,
      'framesEnabled': scheduler.framesEnabled,
      'hasScheduledFrame': scheduler.hasScheduledFrame,
      'schedulerPhase': scheduler.schedulerPhase.name,
      'transientCallbacks': scheduler.transientCallbackCount,
      'framesDrawn': watchdog.framesDrawn,
      'lastFrameAgoMs':
          lastFrame == null ? null : now.difference(lastFrame).inMilliseconds,
      'framePendingForMs':
          pending == null ? null : now.difference(pending).inMilliseconds,
      'stalled': watchdog.stalled,
      'stallsReported': watchdog.stallsReported,
      'displayLinkRebindsThisStall': _rebindsThisStall,
      'views': [
        for (final view in dispatcher.views)
          _viewSnapshot(view,
              hasRenderView: renderViewIds.contains(view.viewId)),
      ],
      'renderViewsWithoutPlatformView': [
        for (final id in renderViewIds)
          if (!dispatcher.views.any((view) => view.viewId == id)) id,
      ],
      'displays': [
        for (final display in dispatcher.displays)
          <String, Object?>{
            'id': display.id,
            'size': [display.size.width, display.size.height],
            'devicePixelRatio': display.devicePixelRatio,
            'refreshRate': display.refreshRate,
          },
      ],
      'events': [
        for (final event in _events)
          <String, Object?>{
            'what': event.what,
            'agoMs': now.difference(event.at).inMilliseconds,
            if (event.count > 1) 'count': event.count,
          },
      ],
    };
  }

  Map<String, Object?> _viewSnapshot(
    ui.FlutterView view, {
    required bool hasRenderView,
  }) {
    final result = <String, Object?>{
      'viewId': view.viewId,
      'physicalSize': [view.physicalSize.width, view.physicalSize.height],
      'devicePixelRatio': view.devicePixelRatio,
      'hasRenderView': hasRenderView,
    };
    try {
      // FlutterView.display null-checks a lookup by id; a view left pointing
      // at a display the engine dropped throws here, which is itself a finding.
      final display = view.display;
      result['displayId'] = display.id;
      result['displayRefreshRate'] = display.refreshRate;
    } catch (error) {
      result['displayError'] = error.runtimeType.toString();
    }
    return result;
  }

  /// Appends to the small event ring, folding repeats of the latest event
  /// (a window resize sends a burst of metrics changes).
  void _record(String what) {
    final now = _clock();
    if (_events.isNotEmpty && _events.last.what == what) {
      _events.last
        ..at = now
        ..count += 1;
      return;
    }
    _events.add(_RenderEvent(what, now));
    if (_events.length > _maxEvents) _events.removeAt(0);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _record('lifecycle:${state.name}');
  }

  @override
  void didChangeMetrics() {
    _record('metrics');
  }
}

class _RenderEvent {
  _RenderEvent(this.what, this.at);

  final String what;
  DateTime at;
  int count = 1;
}
