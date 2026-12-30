import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('stock panels and tools all have artwork and distinct tool IDs', () {
    final seen = <IconData>{};
    for (final panel in PdfDockablePanel.values) {
      expect(PdfIcon.hasArtwork(panel.icon), isTrue, reason: panel.name);
    }
    for (final group in pdfToolGroups) {
      expect(PdfIcon.hasArtwork(group.icon), isTrue, reason: group.id);
      for (final item in group.tools) {
        final name = item.tool?.name ?? item.markup?.name;
        expect(PdfIcon.hasArtwork(item.icon), isTrue, reason: name);
        expect(seen.add(item.icon), isTrue, reason: name);
      }
    }
  });

  testWidgets('size, semantics, text scaling and a host font are preserved',
      (tester) async {
    const host = IconData(0xe013, fontFamily: 'HostIcons');
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.rtl,
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
        child: Row(children: [
          PdfIcon(Icons.undo,
              size: 16, semanticLabel: 'Reverse edit', applyTextScaling: true),
          PdfIcon(host, size: 18),
        ]),
      ),
    ));
    expect(find.bySemanticsLabel('Reverse edit'), findsOneWidget);
    expect(tester.getSize(find.byIcon(Icons.undo)), const Size.square(24));
    expect(tester.getSize(find.byIcon(host)), const Size.square(18));
    expect(
        find.descendant(of: find.byIcon(host), matching: find.byType(RichText)),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byIcon(Icons.undo), matching: find.byType(RichText)),
        findsNothing);
  });

  // Set PDF_ICON_SHEETS to an output directory for a visual review.
  for (final brightness in Brightness.values) {
    for (final size in [16, 32]) {
      testWidgets('every $size px vector paints in ${brightness.name} mode',
          (tester) async {
        const columns = 16, cell = 48;
        final icons = PdfIcon.artwork.toList();
        final rows = (icons.length / columns).ceil();
        final key = GlobalKey();
        tester.view.physicalSize =
            Size(columns * cell.toDouble(), rows * cell.toDouble());
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: RepaintBoundary(
              key: key,
              child: Wrap(
                children: [
                  for (final icon in icons)
                    SizedBox.square(
                        dimension: cell.toDouble(),
                        child: PdfIcon(icon, size: size.toDouble())),
                ],
              )),
        ));
        expect(find.byType(RichText), findsNothing);
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = (await image.toByteData())!;
            for (final (i, icon) in icons.indexed) {
              final left = i % columns * cell;
              final top = i ~/ columns * cell;
              var painted = false;
              for (var y = top; y < top + cell && !painted; y++) {
                for (var x = left; x < left + cell; x++) {
                  if (data.getUint8((y * image.width + x) * 4 + 3) > 0) {
                    painted = true;
                    break;
                  }
                }
              }
              expect(painted, isTrue, reason: 'Empty icon $icon');
            }
            final dir = Platform.environment['PDF_ICON_SHEETS'];
            if (dir != null) {
              final png =
                  await image.toByteData(format: ui.ImageByteFormat.png);
              File('$dir/${brightness.name}-$size.png')
                ..parent.createSync(recursive: true)
                ..writeAsBytesSync(png!.buffer.asUint8List());
            }
          } finally {
            image.dispose();
          }
        });
      });
    }
  }
}
