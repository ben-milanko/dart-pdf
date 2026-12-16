import 'package:dart_pdf_editor_app/render_diagnostics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RenderStallWatchdog', () {
    final t0 = DateTime(2026, 12, 2, 9);
    DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

    test('frames flowing or nothing scheduled is never a stall', () {
      final watchdog = RenderStallWatchdog();
      for (var s = 0; s < 20; s++) {
        watchdog.frameDrawn(at(s * 1000 + 500));
        expect(watchdog.tick(now: at(s * 1000 + 1000), frameScheduled: true),
            isNull);
      }
      for (var s = 20; s < 40; s++) {
        expect(watchdog.tick(now: at(s * 1000), frameScheduled: false), isNull);
      }
      expect(watchdog.stallsReported, 0);
    });

    test(
        'a frame scheduled for the threshold with none drawn is reported '
        'once, then its recovery', () {
      final watchdog = RenderStallWatchdog();
      expect(watchdog.tick(now: at(0), frameScheduled: true), isNull);
      for (var s = 1; s < 5; s++) {
        expect(watchdog.tick(now: at(s * 1000), frameScheduled: true), isNull);
      }
      final stall = watchdog.tick(now: at(5000), frameScheduled: true);
      expect(stall?.kind, RenderWatchdogEventKind.stalled);
      expect(stall?.duration, const Duration(seconds: 5));
      expect(watchdog.stalled, isTrue);
      // Still stuck: no repeat.
      for (var s = 6; s < 30; s++) {
        expect(watchdog.tick(now: at(s * 1000), frameScheduled: true), isNull);
      }
      watchdog.frameDrawn(at(30500));
      final recovered = watchdog.tick(now: at(31000), frameScheduled: true);
      expect(recovered?.kind, RenderWatchdogEventKind.recovered);
      expect(recovered?.duration, const Duration(seconds: 31));
      expect(watchdog.stalled, isFalse);
      expect(watchdog.stallsReported, 1);
    });

    test('stalls are rate limited across episodes', () {
      final watchdog = RenderStallWatchdog(
        minReportInterval: const Duration(seconds: 60),
      );
      var ms = 0;
      RenderWatchdogEvent? run(int seconds) {
        RenderWatchdogEvent? last;
        for (var i = 0; i < seconds; i++) {
          final event = watchdog.tick(now: at(ms), frameScheduled: true);
          last = event ?? last;
          ms += 1000;
        }
        return last;
      }

      expect(run(6)?.kind, RenderWatchdogEventKind.stalled);
      watchdog.frameDrawn(at(ms));
      expect(run(1)?.kind, RenderWatchdogEventKind.recovered);
      // A second episode 7 s later is inside the interval: silent, and so is
      // its recovery.
      expect(run(10), isNull);
      watchdog.frameDrawn(at(ms));
      expect(run(1), isNull);
      // Still pending past the interval: reported.
      expect(run(70)?.kind, RenderWatchdogEventKind.stalled);
      expect(watchdog.stallsReported, 2);
    });

    test('a long gap between ticks (sleep) restarts the pending clock', () {
      final watchdog = RenderStallWatchdog();
      expect(watchdog.tick(now: at(0), frameScheduled: true), isNull);
      expect(watchdog.tick(now: at(1000), frameScheduled: true), isNull);
      // The machine slept for an hour with the frame still owed.
      final wake = 3600 * 1000;
      expect(watchdog.tick(now: at(wake), frameScheduled: true), isNull);
      expect(watchdog.pendingSince, at(wake));
      for (var s = 1; s < 5; s++) {
        expect(watchdog.tick(now: at(wake + s * 1000), frameScheduled: true),
            isNull);
      }
      expect(watchdog.tick(now: at(wake + 5000), frameScheduled: true)?.kind,
          RenderWatchdogEventKind.stalled);
    });

    test('a clock that steps backwards does not report', () {
      final watchdog = RenderStallWatchdog();
      expect(watchdog.tick(now: at(10000), frameScheduled: true), isNull);
      expect(watchdog.tick(now: at(0), frameScheduled: true), isNull);
      expect(watchdog.pendingSince, at(0));
    });
  });

  group('RenderDiagnostics', () {
    const channel = MethodChannel('test/render_diagnostics');
    late DateTime now;
    late List<MethodCall> calls;
    List<MethodCall> reports() =>
        calls.where((call) => call.method == 'report').toList();
    List<String> rebinds() => [
          for (final call in calls)
            if (call.method == 'rebindDisplayLinks')
              (call.arguments as Map)['reason'] as String,
        ];

    setUp(() {
      now = DateTime(2026, 12, 2, 9);
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'rebindDisplayLinks' ? 1 : null;
      });
    });

    tearDown(() {
      RenderDiagnostics.uninstall();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    RenderDiagnostics install() => RenderDiagnostics.install(
          channel: channel,
          clock: () => now,
          startTimer: false,
        );

    testWidgets('snapshot carries the scheduler, lifecycle and view state',
        (tester) async {
      final diagnostics = install();
      await tester.pumpWidget(const SizedBox());
      now = now.add(const Duration(seconds: 2));

      final snapshot = diagnostics.snapshot();
      expect(snapshot['framesEnabled'], isTrue);
      expect(snapshot['hasScheduledFrame'], isFalse);
      expect(snapshot['schedulerPhase'], 'idle');
      expect(snapshot['framesDrawn'], greaterThan(0));
      expect(snapshot['lastFrameAgoMs'], 2000);
      expect(snapshot['framePendingForMs'], isNull);
      final views = snapshot['views']! as List;
      expect(views, isNotEmpty);
      final view = views.first as Map;
      expect(view['viewId'], tester.view.viewId);
      expect(view['hasRenderView'], isTrue);
      expect(snapshot['renderViewsWithoutPlatformView'], isEmpty);
      // JSON-safe throughout: the runner serializes it as-is.
      expect(() => const StandardMethodCodec().encodeSuccessEnvelope(snapshot),
          returnsNormally);
    });

    testWidgets('answers the runner\'s snapshot call and records why',
        (tester) async {
      install();
      await tester.pumpWidget(const SizedBox());

      final reply =
          await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          const MethodCall('snapshot', {'reason': 'menu'}),
        ),
        (_) {},
      );
      final answer =
          channel.codec.decodeEnvelope(reply!)! as Map<Object?, Object?>;
      expect(answer['framesEnabled'], isTrue);

      final diagnostics = RenderDiagnostics.instance!;
      final events = diagnostics.snapshot()['events']! as List;
      expect(events.map((e) => (e as Map)['what']), contains('native:menu'));
    });

    testWidgets(
        'a frame that never arrives is reported, re-requested, its display '
        'links rebound, and its recovery logged', (tester) async {
      final diagnostics = install();
      await tester.pumpWidget(const SizedBox());

      tester.binding.scheduleFrame();
      expect(tester.binding.hasScheduledFrame, isTrue);
      // The first tick only sees the frame pumpWidget drew; the pending
      // clock starts on the second.
      for (var s = 0; s <= 6; s++) {
        diagnostics.checkNow();
        now = now.add(const Duration(seconds: 1));
      }
      await tester.idle();
      expect(reports(), hasLength(1));
      final args = reports().single.arguments as Map;
      expect(args['reason'], 'frame-stall');
      final dart = args['dart'] as Map;
      expect(dart['hasScheduledFrame'], isTrue);
      expect(dart['stalled'], isTrue);
      expect(dart['framePendingForMs'], 5000);
      // The report goes out before the rebind, so it records the stuck state.
      expect(rebinds(), ['frame-stall']);
      expect(calls.indexWhere((c) => c.method == 'report'),
          lessThan(calls.indexWhere((c) => c.method == 'rebindDisplayLinks')));

      await tester.pump();
      diagnostics.checkNow();
      await tester.idle();
      expect(reports(), hasLength(2));
      final recovered = reports().last.arguments as Map;
      expect(recovered['reason'], 'frame-stall-recovered');
      expect((recovered['dart'] as Map)['afterRerequest'], isTrue);
      expect((recovered['dart'] as Map)['displayLinkRebinds'], 1);
      expect((recovered['dart'] as Map)['stalledForMs'], 6000);
      expect(rebinds(), hasLength(1));
    });

    testWidgets('a stall that lasts keeps asking for rebinds', (tester) async {
      final diagnostics = RenderDiagnostics.install(
        channel: channel,
        clock: () => now,
        startTimer: false,
        rebindInterval: const Duration(seconds: 10),
      );
      await tester.pumpWidget(const SizedBox());

      tester.binding.scheduleFrame();
      // Reported at 6 s, then once every 10 s while it stays stuck.
      for (var s = 0; s <= 36; s++) {
        diagnostics.checkNow();
        now = now.add(const Duration(seconds: 1));
      }
      await tester.idle();
      expect(rebinds(), [
        'frame-stall',
        'frame-stall-retry',
        'frame-stall-retry',
        'frame-stall-retry',
      ]);
      expect(diagnostics.snapshot()['displayLinkRebindsThisStall'], 4);
      expect(reports(), hasLength(1));

      await tester.pump();
      diagnostics.checkNow();
      await tester.idle();
      final recovered = reports().last.arguments as Map;
      expect(recovered['reason'], 'frame-stall-recovered');
      expect((recovered['dart'] as Map)['displayLinkRebinds'], 4);
      expect(diagnostics.snapshot()['displayLinkRebindsThisStall'], 0);
    });

    testWidgets(
        'rebindDisplayLinks returns the runner\'s count, or null '
        'when the runner fails', (tester) async {
      final diagnostics = install();
      expect(await diagnostics.rebindDisplayLinks('test'), 1);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'unavailable');
      });
      expect(await diagnostics.rebindDisplayLinks('test'), isNull);
    });

    testWidgets('lifecycle changes land in the event ring', (tester) async {
      final diagnostics = install();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      final snapshot = diagnostics.snapshot();
      expect(snapshot['lifecycleState'], 'hidden');
      final events =
          (snapshot['events']! as List).map((e) => (e as Map)['what']).toList();
      expect(events,
          containsAllInOrder(['lifecycle:inactive', 'lifecycle:hidden']));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
  });
}
