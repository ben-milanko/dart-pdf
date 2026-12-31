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

  test('secondary icon accent is an independent SDK theme token', () {
    const primary = Color(0xFF14672D);
    const accent = Color(0xFF1F91BD);
    const changed = Color(0xFFEB3470);
    const original =
        PdfEditorThemeData(primary: primary, iconSecondaryAccent: accent);
    const next = PdfEditorThemeData(iconSecondaryAccent: changed);
    expect(original.merge(next).primary, primary);
    expect(original.merge(next).iconSecondaryAccent, changed);
    expect(
        original.merge(const PdfEditorThemeData()).iconSecondaryAccent, accent);
    expect(original.copyWith(iconSecondaryAccent: changed).iconSecondaryAccent,
        changed);
    expect(original, isNot(original.copyWith(iconSecondaryAccent: changed)));
    expect(
        original,
        const PdfEditorThemeData(
            primary: primary, iconSecondaryAccent: accent));
    expect(
        original.hashCode,
        const PdfEditorThemeData(primary: primary, iconSecondaryAccent: accent)
            .hashCode);
    expect(PdfEditorThemeData.lerp(original, next, 0.5).iconSecondaryAccent,
        Color.lerp(accent, changed, 0.5));
    expect(PdfEditorThemeData.fallback.iconSecondaryAccent, isNull);
  });

  testWidgets('vector ink follows the live theme and keeps semantic accents',
      (tester) async {
    final key = GlobalKey();
    Future<Set<int>> paintColors(ColorScheme scheme,
        {IconData icon = Icons.rectangle_outlined,
        Color? color,
        Color? secondaryAccent,
        double opacity = 1}) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: PdfEditorScope(
          presenter: const PdfEditorPresenter(),
          theme: PdfEditorThemeData(iconSecondaryAccent: secondaryAccent),
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: IconTheme(
                data: IconThemeData(
                    color: const Color(0xFF222222), opacity: opacity),
                child: PdfIcon(icon, size: 64, color: color),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final data = (await image.toByteData())!;
          return {
            for (var i = 0; i < data.lengthInBytes; i += 4)
              if (data.getUint8(i + 3) == 255)
                0xFF000000 |
                    (data.getUint8(i) << 16) |
                    (data.getUint8(i + 1) << 8) |
                    data.getUint8(i + 2),
          };
        } finally {
          image.dispose();
        }
      }))!;
    }

    final base = ColorScheme.fromSeed(seedColor: Colors.blue);
    final scheme = base.copyWith(
      primary: const Color(0xFF14672D),
      tertiary: const Color(0xFF834716),
      error: const Color(0xFFA50020),
    );
    final first = await paintColors(scheme);
    expect(first, contains(scheme.primary.toARGB32()));
    expect(first, contains(0xFFE07A00));
    expect(first, isNot(contains(scheme.tertiary.toARGB32())));

    final next = scheme.copyWith(
      primary: const Color(0xFF58249B),
      tertiary: const Color(0xFF875300),
    );
    final second = await paintColors(next);
    expect(second, contains(next.primary.toARGB32()));
    expect(second, contains(0xFFE07A00));
    expect(second, isNot(contains(next.tertiary.toARGB32())));
    expect(second, isNot(contains(scheme.primary.toARGB32())));
    final dark = ColorScheme.fromSeed(
      seedColor: Colors.purple,
      brightness: Brightness.dark,
    ).copyWith(tertiary: const Color(0xFF253B70));
    final darkColors = await paintColors(dark);
    expect(darkColors, contains(dark.primary.toARGB32()));
    expect(darkColors, contains(0xFFFFB454));
    expect(darkColors, isNot(contains(0xFFE07A00)));
    expect(darkColors, isNot(contains(dark.tertiary.toARGB32())));
    // The SDK token is independent of the primary and the host tertiary.
    const custom = Color(0xFF1F91BD);
    final customColors = await paintColors(next, secondaryAccent: custom);
    expect(customColors, contains(next.primary.toARGB32()));
    expect(customColors, contains(custom.toARGB32()));
    expect(customColors, isNot(contains(0xFFE07A00)));
    const changed = Color(0xFFF353A2);
    final changedColors = await paintColors(next, secondaryAccent: changed);
    expect(changedColors, contains(next.primary.toARGB32()));
    expect(changedColors, contains(changed.toARGB32()));
    expect(changedColors, isNot(contains(custom.toARGB32())));
    final darkCustom = await paintColors(dark, secondaryAccent: custom);
    expect(darkCustom, contains(dark.primary.toARGB32()));
    expect(darkCustom, contains(custom.toARGB32()));
    expect(darkCustom, isNot(contains(0xFFFFB454)));
    final reset = await paintColors(next);
    expect(reset, contains(0xFFE07A00));
    expect(reset, isNot(contains(custom.toARGB32())));
    final destructive = await paintColors(next,
        icon: Icons.cloud_outlined, secondaryAccent: custom);
    expect(destructive, contains(next.error.toARGB32()));

    final solid =
        await paintColors(next, color: next.onPrimary, secondaryAccent: custom);
    expect(solid, {next.onPrimary.toARGB32()});
    const swatch = Color(0xFF18B365);
    final swatchColors = await paintColors(next,
        icon: Icons.palette_outlined, color: swatch, secondaryAccent: custom);
    expect(swatchColors, {swatch.toARGB32()});
    final textColors = await paintColors(next,
        icon: Icons.format_color_text, color: swatch, secondaryAccent: custom);
    expect(textColors, {swatch.toARGB32()});
    final disabled =
        await paintColors(next, icon: Icons.horizontal_rule, opacity: 0.2);
    expect(disabled, isEmpty, reason: 'no disabled stroke is fully opaque');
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
