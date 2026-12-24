import 'dart:async';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/design/auto_hide_chrome.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Swiping in and out of full screen on a phone: the header and the docked
// toolbar move with the finger, the page moves by the finger and nothing
// else, and lifting it finishes the move the way the finger was going.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const phone = Size(402, 874);
  const frame = Duration(milliseconds: 16);
  final page = find
      .byWidgetPredicate((w) => w.runtimeType.toString() == '_PdfViewerPage');

  double top(WidgetTester tester) =>
      tester.getTopLeft(find.byType(PdfViewer)).dy;
  double bottom(WidgetTester tester) =>
      tester.getBottomLeft(find.byType(PdfViewer)).dy;
  // one page throughout: the bars going can bring another into view above it
  var tracked = 0;
  double pageY(WidgetTester tester) => tester
      .getTopLeft(find.byWidgetPredicate((w) =>
          w.runtimeType.toString() == '_PdfViewerPage' &&
          (w as dynamic).index == tracked))
      .dy;

  Future<void> pump(WidgetTester tester, Widget body,
      {Size size = phone,
      MediaQueryData Function(MediaQueryData)? media}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: media?.call(MediaQuery.of(context)) ?? MediaQuery.of(context),
          child: Scaffold(body: body),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Widget reader() =>
      PdfReader(bytes: buildMultiPagePdf(6), initialFit: PdfViewerFit.width);

  // The app opens the editor with Select armed, where the viewer pans itself
  // instead of leaving the drag to the list: both paths have to feel alike.
  Widget editor(WidgetTester tester, {PdfEditTool? tool = PdfEditTool.select}) {
    final editing = PdfEditingController(buildMultiPagePdf(6))..tool = tool;
    addTearDown(editing.dispose);
    final viewer = PdfViewerController();
    addTearDown(viewer.dispose);
    return PdfEditorView(
      controller: editing,
      viewerController: viewer,
      initialFit: PdfViewerFit.width,
      // sized by the status-bar inset, like the app's own bar
      headerBuilder: (context, parts) => SizedBox(
        height: 56 + MediaQuery.paddingOf(context).top,
        child: const Placeholder(),
      ),
    );
  }

  /// A jump, which leaves the bars alone, to somewhere mid-document: at the
  /// very top the page is attached to the header.
  Future<void> openMiddle(WidgetTester tester) async {
    tracked = 2;
    addTearDown(() => tracked = 0);
    unawaited(tester
        .widget<PdfViewer>(find.byType(PdfViewer))
        .controller!
        .jumpToPage(2));
    await tester.pumpAndSettle();
  }

  /// Puts a finger down and moves it just far enough to be scrolling.
  Future<TestGesture> grab(WidgetTester tester, {bool up = true}) async {
    final finger = await tester.startGesture(const Offset(200, 500));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(Offset(0, up ? -4 : 4));
      await tester.pump(frame);
    }
    return finger;
  }

  Future<void> hold(WidgetTester tester, TestGesture finger) async {
    // a finger at rest has no speed to lift off with
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(Offset.zero, timeStamp: frame * (100 + i));
      await tester.pump(frame);
    }
  }

  group('under the finger', () {
    for (final (name, tool) in [
      ('Select armed', PdfEditTool.select),
      ('no tool', null),
    ]) {
      testWidgets('editor, $name: the page moves by the finger, both ways',
          (tester) async {
        await pump(tester, editor(tester, tool: tool));
        final header = top(tester);
        final dock = phone.height - bottom(tester);
        expect(header, greaterThan(30));
        expect(dock, greaterThan(30));

        final finger = await grab(tester);
        Future<void> move(double dy, int times) async {
          for (var i = 0; i < times; i++) {
            final before = pageY(tester);
            await finger.moveBy(Offset(0, dy));
            await tester.pump(frame);
            expect(pageY(tester) - before, moreOrLessEquals(dy, epsilon: 0.01));
            // the toolbar goes in step with the header
            expect((phone.height - bottom(tester)) / dock,
                moreOrLessEquals(top(tester) / header, epsilon: 0.001));
          }
        }

        await move(-5, 20);
        expect(top(tester), 0);
        expect(bottom(tester), phone.height);
        // turned round part way: straight back with the finger
        await move(5, 4);
        expect(top(tester), moreOrLessEquals(20, epsilon: 0.01));
        await move(-5, 2);
        expect(top(tester), moreOrLessEquals(10, epsilon: 0.01));
        await move(5, 12);
        expect(top(tester), header);
        await finger.up();
        await tester.pumpAndSettle();
      });
    }

    testWidgets('a swipe with Select armed starts without a lurch',
        (tester) async {
      await pump(tester, editor(tester));
      final start = pageY(tester);
      final finger = await tester.startGesture(const Offset(200, 500));
      var last = start;
      for (var i = 0; i < 20; i++) {
        await finger.moveBy(const Offset(0, -4));
        await tester.pump(frame);
        expect(last - pageY(tester), lessThanOrEqualTo(4.01));
        last = pageY(tester);
      }
      expect(last, lessThan(start - 30));
      await finger.up();
      await tester.pumpAndSettle();
    });

    testWidgets('reading view: the text holds still while the header goes',
        (tester) async {
      final prefs = PdfEditingPreferences();
      addTearDown(prefs.dispose);
      prefs.showReflowView = true;
      await pump(
          tester,
          PdfReader(
              bytes: buildMultiPagePdf(12),
              preferences: prefs,
              initialFit: PdfViewerFit.width));
      final view = find.byType(PdfReflowView);
      expect(view, findsOneWidget);
      double line() => tester.getTopLeft(find.byType(RichText).last).dy;
      final finger = await grab(tester);
      final header = tester.getTopLeft(view).dy;
      for (var i = 0; i < 6; i++) {
        final before = line();
        await finger.moveBy(const Offset(0, -4));
        await tester.pump(frame);
        expect(line() - before, moreOrLessEquals(-4, epsilon: 0.01));
      }
      expect(tester.getTopLeft(view).dy, lessThan(header));
      await finger.up();
      await tester.pumpAndSettle();
    });

    testWidgets('zoomed in: the bars still move at the speed of the finger',
        (tester) async {
      final viewer = PdfViewerController();
      addTearDown(viewer.dispose);
      await pump(
          tester,
          PdfReader(
              bytes: buildMultiPagePdf(6),
              controller: viewer,
              initialFit: PdfViewerFit.width));
      viewer.setZoom(viewer.zoom * 2);
      await tester.pumpAndSettle();
      expect(viewer.scrollScale, moreOrLessEquals(2, epsilon: 0.01));
      await openMiddle(tester);

      final finger = await grab(tester);
      final header = top(tester);
      final before = pageY(tester);
      await finger.moveBy(const Offset(0, -10));
      await tester.pump(frame);
      expect(top(tester), moreOrLessEquals(header - 10, epsilon: 0.01));
      expect(pageY(tester), moreOrLessEquals(before - 10, epsilon: 0.01));
      await finger.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a second finger is a pinch: the bars finish their move',
        (tester) async {
      await pump(tester, reader());
      final header = top(tester);
      final finger = await grab(tester);
      expect(top(tester), lessThan(header));
      expect(top(tester), greaterThan(header / 2));
      final second = await tester.startGesture(const Offset(100, 300));
      await tester.pump();
      await tester.pump(PdfAutoHideBar.duration);
      expect(top(tester), header);
      await second.up();
      await finger.up();
      await tester.pumpAndSettle();
    });
  });

  group('lifting the finger', () {
    Future<double> swipe(WidgetTester tester, double fraction,
        {bool rest = true}) async {
      final header = top(tester);
      final finger = await grab(tester);
      while (top(tester) > header * (1 - fraction)) {
        await finger.moveBy(const Offset(0, -2));
        await tester.pump(frame);
      }
      if (rest) await hold(tester, finger);
      await finger.up();
      return header;
    }

    testWidgets('short of half way, at rest: the bars come back, page still',
        (tester) async {
      await pump(tester, editor(tester));
      await openMiddle(tester);
      final header = await swipe(tester, 0.45);
      final before = pageY(tester);
      await tester.pumpAndSettle();
      expect(top(tester), header);
      expect(pageY(tester), moreOrLessEquals(before, epsilon: 0.01));
    });

    testWidgets('past half way, at rest: they finish going, page still',
        (tester) async {
      await pump(tester, editor(tester));
      await openMiddle(tester);
      await swipe(tester, 0.7);
      expect(top(tester), greaterThan(0));
      final before = pageY(tester);
      await tester.pumpAndSettle();
      expect(top(tester), 0);
      expect(pageY(tester), moreOrLessEquals(before, epsilon: 0.01));
    });

    testWidgets('at the very top the page goes back down with the header',
        (tester) async {
      await pump(tester, editor(tester));
      final start = pageY(tester);
      final header = await swipe(tester, 0.4);
      expect(pageY(tester), lessThan(start));
      await tester.pumpAndSettle();
      expect(top(tester), header);
      expect(pageY(tester), moreOrLessEquals(start, epsilon: 0.01));
    });

    testWidgets('a flick decides by its direction, and the page glides on',
        (tester) async {
      await pump(tester, editor(tester));
      final header = top(tester);
      Future<void> flick(double dy) async {
        final finger = await tester.startGesture(const Offset(200, 450));
        for (var i = 1; i <= 5; i++) {
          await finger.moveBy(Offset(0, dy), timeStamp: frame * i);
          await tester.pump(frame);
        }
        await finger.up(timeStamp: frame * 6);
      }

      // too short to have pushed the bars half way out by itself
      await flick(-11);
      expect(top(tester), greaterThan(header / 2));
      // the page only ever slows down: no kick as the bars finish
      var last = double.infinity;
      for (var i = 0; i < 20; i++) {
        final before = pageY(tester);
        await tester.pump(frame);
        final step = before - pageY(tester);
        expect(step, greaterThanOrEqualTo(-0.01));
        if (i > 1) expect(step, lessThanOrEqualTo(last + 0.5));
        last = step;
      }
      await tester.pumpAndSettle();
      expect(top(tester), 0);

      await flick(11);
      await tester.pumpAndSettle();
      expect(top(tester), header);
    });
  });

  testWidgets('a tap in and out of full screen leaves the page where it was',
      (tester) async {
    await pump(tester, reader());
    final header = top(tester);
    await tester.drag(find.byType(PdfViewer), const Offset(0, -400));
    await tester.pumpAndSettle();
    Future<void> tap() async {
      await tester.tapAt(const Offset(200, 500));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    expect(top(tester), 0);
    final before = pageY(tester);
    await tap();
    expect(top(tester), header);
    expect(pageY(tester), moreOrLessEquals(before, epsilon: 0.01));
    await tap();
    expect(top(tester), 0);
    expect(pageY(tester), moreOrLessEquals(before, epsilon: 0.01));
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final armed in [true, false]) {
      testWidgets(
          'full screen on the very first page: pulling down brings the bars '
          'back (${platform.name}, ${armed ? 'Select' : 'no tool'})',
          (tester) async {
        await pump(
            tester, editor(tester, tool: armed ? PdfEditTool.select : null));
        final header = top(tester);
        await tester.tapAt(const Offset(200, 500));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(top(tester), 0);

        final finger = await grab(tester, up: false);
        for (var i = 0; i < 30; i++) {
          await finger.moveBy(const Offset(0, 5));
          await tester.pump(frame);
        }
        expect(top(tester), moreOrLessEquals(header, epsilon: 0.01));
        await finger.up();
        await tester.pumpAndSettle();
        expect(top(tester), header);
        expect(pageY(tester), moreOrLessEquals(header, epsilon: 0.01));
      }, variant: TargetPlatformVariant.only(platform));
    }
  }

  testWidgets('at the end of the document the bars never push the page back',
      (tester) async {
    final viewer = PdfViewerController();
    addTearDown(viewer.dispose);
    final editing = PdfEditingController(buildMultiPagePdf(6))
      ..tool = PdfEditTool.select;
    addTearDown(editing.dispose);
    await pump(
        tester,
        PdfEditorView(
            controller: editing,
            viewerController: viewer,
            initialFit: PdfViewerFit.width));
    final last = viewer.pageCount - 1;
    viewer.jumpToPage(last);
    await tester.pumpAndSettle();
    final header = top(tester);
    expect(header, greaterThan(0));

    final finger = await grab(tester);
    var before = tester.getTopLeft(page.last).dy;
    for (var i = 0; i < 30; i++) {
      await finger.moveBy(const Offset(0, -6));
      await tester.pump(frame);
      final now = tester.getTopLeft(page.last).dy;
      expect(now, lessThanOrEqualTo(before + 0.01));
      before = now;
    }
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('sideways pages keep the threshold: a drag does not drag bars',
      (tester) async {
    await pump(
        tester,
        PdfReader(
            bytes: buildMultiPagePdf(6),
            pageLayout: const PdfPageLayout.horizontalContinuous(),
            initialFit: PdfViewerFit.width));
    final header = top(tester);
    final finger = await tester.startGesture(const Offset(300, 500));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(-4, 0));
      await tester.pump(frame);
    }
    expect(top(tester), header);
    await finger.moveBy(const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(top(tester), 0);
    await finger.up();
    await tester.pumpAndSettle();
  });

  group('accessibility', () {
    testWidgets('reduced motion: the bars follow, but never slide',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await pump(tester, reader());
      final header = top(tester);
      final finger = await grab(tester);
      expect(top(tester), lessThan(header));
      await hold(tester, finger);
      await finger.up();
      await tester.pump();
      expect(top(tester), header);
      await tester.tapAt(const Offset(200, 500));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(top(tester), 0);
      await tester.pumpAndSettle();
    });

    testWidgets('a screen reader keeps the bars', (tester) async {
      await pump(tester, reader(),
          media: (data) => data.copyWith(accessibleNavigation: true));
      final header = top(tester);
      await tester.drag(find.byType(PdfViewer), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(top(tester), header);
    });
  });

  testWidgets('the status bar goes and returns once per swipe, no jolt',
      (tester) async {
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 40);
    final modes = <Object?>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
        modes.add(call.arguments);
        // Android takes the insets away with the bars
        tester.view.padding = call.arguments == 'SystemUiMode.immersiveSticky'
            ? FakeViewPadding.zero
            : const FakeViewPadding(top: 24, bottom: 40);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await pump(tester, editor(tester));
    await openMiddle(tester);
    final header = top(tester);
    final dock = bottom(tester);

    final finger = await grab(tester);
    expect(modes, isEmpty, reason: 'still there as the bars start to leave');
    Future<void> move(double dy, int times) async {
      for (var i = 0; i < times; i++) {
        final before = pageY(tester);
        await finger.moveBy(Offset(0, dy));
        await tester.pump(frame);
        expect(pageY(tester) - before, moreOrLessEquals(dy, epsilon: 0.01));
      }
    }

    // gone before the header's title reaches it, and a wobble there does not
    // blink it
    await move(-5, 3);
    expect(modes, ['SystemUiMode.immersiveSticky']);
    await move(3, 2);
    await move(-3, 3);
    expect(modes, hasLength(1));
    await move(-5, 20);
    await move(3, 2);
    await move(-3, 3);
    await move(3, 2);
    expect(modes, hasLength(1));
    await move(5, 24);
    expect(modes, ['SystemUiMode.immersiveSticky', 'SystemUiMode.edgeToEdge']);
    expect(top(tester), header);
    expect(bottom(tester), dock);
    await finger.up();
    await tester.pumpAndSettle();
    expect(top(tester), header);
    expect(bottom(tester), dock);
    expect(modes, hasLength(2));
  });

  testWidgets('insets the platform never gives back are let go',
      (tester) async {
    tester.view.padding = const FakeViewPadding(top: 24);
    await pump(tester, editor(tester));
    final header = top(tester);
    Future<void> tap() async {
      await tester.tapAt(const Offset(200, 500));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    await tap();
    tester.view.padding = FakeViewPadding.zero;
    await tester.pump();
    await tap();
    expect(top(tester), header, reason: 'held while they may still return');
    await tester.pump(const Duration(seconds: 1));
    expect(top(tester), header - 24);
  });

  group('pdfScrollThroughHeader', () {
    double at(double pixels, double dy,
            {double scale = 1, bool atTop = false, double max = 1000}) =>
        pdfScrollThroughHeader(pixels, dy,
            scale: scale, atTop: atTop, maxExtent: max);

    test('scrolls by the slide, in scroll pixels', () {
      expect(at(200, -50), 150);
      expect(at(200, 50), 250);
      expect(at(200, 50, scale: 2), 225);
    });
    test('stops at either end of the document', () {
      expect(at(20, -50), 0);
      expect(at(50.0000001, -50), 0, reason: 'the top, not just short of it');
      expect(at(980, 50), 1000);
      expect(at(500, -50, max: 400), 450);
    });
    test('at the top the page is attached to the header', () {
      expect(at(0, 50, atTop: true), 0);
      expect(at(0, -50, atTop: true), 0);
      expect(at(-30, 20, atTop: true), -10);
      expect(at(-30, 50, atTop: true), 0);
    });
  });
}
