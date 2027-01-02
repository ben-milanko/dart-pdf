import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final hosted in [false, true]) {
    for (final floating in hosted ? [false, true] : [false]) {
      testWidgets(
          'mobile toolbar counts bottom padding once, hosted=$hosted floating=$floating',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final editing = PdfEditingController(buildMultiPagePdf(3));
        final viewer = PdfViewerController();
        addTearDown(editing.dispose);
        addTearDown(viewer.dispose);
        await editing.preferences.ready;
        editing.preferences.toolbarFloating = floating;
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: Directionality(
                    textDirection:
                        floating ? TextDirection.rtl : TextDirection.ltr,
                    child: hosted
                        ? PdfEditorView(
                            controller: editing, viewerController: viewer)
                        : Column(children: [
                            const Spacer(),
                            PdfEditingToolbar(
                                compact: true,
                                controller: editing,
                                viewerController: viewer)
                          ])))));
        await tester.pumpAndSettle();
        final bar = find.byType(PdfEditingToolbar);
        final height = tester.getSize(bar).height;
        for (final bottom in [48.0, 24.0, 34.0, 21.0, 0.0]) {
          tester.view.padding =
              tester.view.viewPadding = FakeViewPadding(bottom: bottom);
          await tester.pumpAndSettle();
          expect(tester.getSize(bar).height, height + bottom);
          expect(tester.getBottomLeft(bar).dy, 844);
        }
        // An open keyboard consumes the bottom system inset.
        tester.view.viewPadding = const FakeViewPadding(bottom: 34);
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(tester.getSize(bar).height, height);
        expect(tester.getBottomLeft(bar).dy, 544);
        tester.view.resetViewInsets();
        tester.view.physicalSize = const Size(568, 320);
        for (final (left, right, bottom) in const <(double, double, double)>[
          (48, 0, 0),
          (0, 48, 0),
          (59, 59, 21),
          (0, 0, 24)
        ]) {
          tester.view.padding = tester.view.viewPadding =
              FakeViewPadding(left: left, right: right, bottom: bottom);
          await tester.pumpAndSettle();
          expect(tester.getSize(bar).height, height + bottom);
          final controls =
              find.descendant(of: bar, matching: find.byType(Row)).first;
          expect(tester.getTopLeft(controls).dx, greaterThanOrEqualTo(left));
          expect(
              tester.getTopRight(controls).dx, lessThanOrEqualTo(568 - right));
        }
      });
    }
  }
}
