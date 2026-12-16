import 'dart:async';
import 'dart:typed_data';

import 'package:dart_pdf_optimizer/dart_pdf_optimizer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart' show PdfDocument;
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

PdfCompressionResult _result(Uint8List bytes,
        {int? bytesBefore, List<String> warnings = const []}) =>
    PdfCompressionResult(
      bytes: bytes,
      bytesBefore: bytesBefore ?? bytes.length,
      bytesAfter: bytes.length,
      objectsBefore: 5,
      objectsAfter: 4,
      streamsDeflated: 1,
      compacted: bytesBefore != null,
      warnings: warnings,
      steps: [
        PdfCompressionStep(
          kind: PdfCompressionKind.structure,
          bytesBefore: bytesBefore ?? bytes.length,
          bytesAfter: bytes.length,
        ),
      ],
    );

Future<void> _openDialog(
  WidgetTester tester, {
  required PdfOptimizerRunner runner,
  bool signed = false,
  double textScale = 1,
  PdfOptimizerSaveCopy? save,
}) async {
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Builder(builder: (context) {
      return TextButton(
        onPressed: () => showPdfOptimizerDialog(
          context,
          bytes: buildClassicPdf(),
          title: 'Report.pdf',
          hasSignatures: signed,
          runner: runner,
          saveCopy: save ??
              (_, __, ___) async => const PdfOptimizerSaveOutcome.cancelled(),
        ),
        child: const Text('Open'),
      );
    }),
  ));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pump();
}

void main() {
  test('copy filenames never suggest the original name', () {
    expect(optimizedPdfFileName('Report.PDF'), 'Report-reduced.pdf');
    expect(optimizedPdfFileName(' report '), 'report-reduced.pdf');
    expect(optimizedPdfFileName('.pdf'), 'document-reduced.pdf');
  });

  test('the background worker returns a complete readable PDF', () async {
    final original = buildClassicPdf();
    final result = await optimizePdfInBackground(original);
    expect(result.bytesAfter, lessThanOrEqualTo(original.length));
    expect(PdfDocument.open(result.bytes).pageCount, 1);
  });

  testWidgets('defaults to lossless and reports savings before saving a copy',
      (tester) async {
    PdfCompressionOptions? requested;
    final output = Uint8List(1024);
    var saves = 0;
    await _openDialog(
      tester,
      runner: (bytes, options) async {
        requested = options;
        return _result(output, bytesBefore: 4096);
      },
      save: (_, bytes, name) async {
        saves++;
        expect(bytes, same(output));
        expect(name, 'Report-reduced.pdf');
        return const PdfOptimizerSaveOutcome.saved();
      },
    );
    expect(find.text('Lossless — preserve image quality'), findsOneWidget);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();

    expect(requested!.targetDpi, isNull);
    expect(requested!.recompressStreams, isTrue);
    expect(requested!.removeUnusedResources, isTrue);
    expect(requested!.deduplicate, isTrue);
    expect(requested!.subsetFonts, isTrue);
    expect(requested!.allowInvalidateSignatures, isFalse);
    expect(find.byKey(const ValueKey('reduce-size-report')), findsOneWidget);
    expect(find.text('4.0 KiB'), findsOneWidget);
    expect(find.text('1.0 KiB'), findsOneWidget);
    expect(find.text('3.0 KiB (75%)'), findsOneWidget);
    expect(find.text('Document structure'), findsOneWidget);
    expect(saves, 0);

    await _tap(tester, 'reduce-size-save');
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsNothing);
  });

  testWidgets('screen preset and independent advanced options reach the worker',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    PdfCompressionOptions? requested;
    await _openDialog(tester, runner: (bytes, options) async {
      requested = options;
      return _result(bytes);
    });
    await _tap(tester, 'reduce-size-preset');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Screen — 72 DPI, JPEG quality 60').last);
    await tester.pumpAndSettle();
    await _tap(tester, 'reduce-size-advanced');
    await tester.pumpAndSettle();
    await _tap(tester, 'reduce-size-resources');
    await _tap(tester, 'reduce-size-fonts');
    await _tap(tester, 'reduce-size-dpi-72.0');
    await tester.pumpAndSettle();
    await tester.tap(find.text('300 dpi').last);
    await tester.pumpAndSettle();
    final quality = tester
        .widget<Slider>(find.byKey(const ValueKey('reduce-size-jpeg-quality')));
    expect(quality.value, 60);
    quality.onChanged!(82);
    await tester.pump();
    expect(find.text('Custom settings'), findsOneWidget);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();

    expect(requested!.targetDpi, 300);
    expect(requested!.jpegQuality, 82);
    expect(requested!.removeUnusedResources, isFalse);
    expect(requested!.subsetFonts, isFalse);
    expect(requested!.recompressStreams, isTrue);
    expect(requested!.deduplicate, isTrue);
    expect(find.textContaining('original bytes were kept'), findsOneWidget);
  });

  testWidgets('signed document requires explicit consent before optimizing',
      (tester) async {
    PdfCompressionOptions? requested;
    await _openDialog(tester, signed: true, runner: (bytes, options) async {
      requested = options;
      return _result(bytes);
    });
    final run = find.byKey(const ValueKey('reduce-size-run'));
    expect(tester.getSemantics(run), isSemantics(isEnabled: false));
    expect(find.textContaining('invalidates its digital signatures'),
        findsOneWidget);
    await _tap(tester, 'reduce-size-signature-consent');
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(requested!.allowInvalidateSignatures, isTrue);
  });

  testWidgets('cancel while working discards the result and never saves',
      (tester) async {
    final pending = Completer<PdfCompressionResult>();
    var saves = 0;
    await _openDialog(
      tester,
      runner: (_, __) => pending.future,
      save: (_, __, ___) async {
        saves++;
        return const PdfOptimizerSaveOutcome.cancelled();
      },
    );
    await _tap(tester, 'reduce-size-run');
    await tester.pump();
    expect(find.byKey(const ValueKey('reduce-size-progress')), findsOneWidget);
    // pumpAndSettle cannot finish while an indeterminate spinner runs.
    await tester.tap(find.byKey(const ValueKey('reduce-size-cancel')));
    await tester.pumpAndSettle();
    pending.complete(_result(buildClassicPdf()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsNothing);
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel before the next frame never starts optimisation',
      (tester) async {
    var runs = 0;
    await _openDialog(tester, runner: (bytes, _) async {
      runs++;
      return _result(bytes);
    });
    await tester.tap(find.byKey(const ValueKey('reduce-size-run')));
    // Dismiss before endOfFrame resumes _run. The route is still mounted
    // during its reverse transition, so a mounted-only guard is insufficient.
    await tester.tap(find.byKey(const ValueKey('reduce-size-cancel')));
    await tester.pumpAndSettle();
    expect(runs, 0);
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a result arriving during dismissal stays discarded',
      (tester) async {
    final pending = Completer<PdfCompressionResult>();
    await _openDialog(tester, runner: (_, __) => pending.future);
    await _tap(tester, 'reduce-size-run');
    await tester.tap(find.byKey(const ValueKey('reduce-size-cancel')));
    pending.complete(_result(buildClassicPdf()));
    await tester.pump();
    // The closing dialog remains in the tree until its animation completes.
    expect(find.byKey(const ValueKey('reduce-size-report')), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('worker errors leave the settings available for a retry',
      (tester) async {
    var runs = 0;
    await _openDialog(tester, runner: (bytes, _) async {
      if (runs++ == 0) throw StateError('Unsupported document');
      return _result(bytes);
    });
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(find.textContaining('Unsupported document'), findsOneWidget);
    expect(find.byKey(const ValueKey('reduce-size-run')), findsOneWidget);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reduce-size-error')), findsNothing);
    expect(find.byKey(const ValueKey('reduce-size-report')), findsOneWidget);
  });

  testWidgets(
      'phone layout preserves full preset labels and large-text reports',
      (tester) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const warning = 'Embedded font XYZ+EngineeringFont was preserved because '
        'this font format cannot be safely subset. Images with unsupported '
        'color spaces and transparency masks were kept unchanged.';
    await _openDialog(tester, textScale: 2, runner: (bytes, _) async {
      return _result(bytes, bytesBefore: 1 << 30, warnings: [warning]);
    });
    const label = 'Lossless — preserve image quality';
    final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
    final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: label.length));
    // Dense dropdowns can silently clip the lower text lines without throwing
    // a RenderFlex overflow, hiding the actual quality setting on phones.
    expect(boxes.last.bottom, lessThanOrEqualTo(paragraph.size.height + 1));
    expect(tester.takeException(), isNull);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text(warning));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
    await _tap(tester, 'reduce-size-save');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reduce-size-report')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelled or failed save keeps the report for another attempt',
      (tester) async {
    var saves = 0;
    await _openDialog(
      tester,
      runner: (bytes, _) async => _result(bytes),
      save: (_, __, name) async {
        if (saves++ == 0) return const PdfOptimizerSaveOutcome.cancelled();
        if (saves == 2) throw StateError('Disk full');
        return const PdfOptimizerSaveOutcome.saved();
      },
    );
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    await _tap(tester, 'reduce-size-save');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reduce-size-report')), findsOneWidget);
    await _tap(tester, 'reduce-size-save');
    await tester.pumpAndSettle();
    expect(find.textContaining('Disk full'), findsOneWidget);
    await _tap(tester, 'reduce-size-save');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsNothing);
    expect(saves, 3);
  });

  testWidgets('scanned line-art conversion is its own advanced toggle',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    final requests = <PdfCompressionOptions>[];
    await _openDialog(tester, runner: (bytes, options) async {
      requests.add(options);
      return _result(bytes);
    });
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(requests.last.convertScannedLineArt, isFalse);

    await _tap(tester, 'reduce-size-settings');
    await tester.pumpAndSettle();
    await _tap(tester, 'reduce-size-advanced');
    await tester.pumpAndSettle();
    await _tap(tester, 'reduce-size-line-art');
    expect(find.text('Custom settings'), findsOneWidget);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(requests.last.convertScannedLineArt, isTrue);
    expect(requests.last.targetDpi, isNull,
        reason: 'line art alone does not make image handling lossy');
  });

  testWidgets('a lossless run that finds a scanned drawing offers to convert',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    final requests = <PdfCompressionOptions>[];
    final small = Uint8List(160 * 1024);
    await _openDialog(tester, runner: (bytes, options) async {
      requests.add(options);
      if (!options.convertScannedLineArt) {
        return PdfCompressionResult(
          bytes: Uint8List(1700 * 1024),
          bytesBefore: 1700 * 1024,
          bytesAfter: 1700 * 1024,
          objectsBefore: 7,
          objectsAfter: 7,
          streamsDeflated: 0,
          compacted: false,
          unconvertedLineArtStrokes: 298854,
        );
      }
      return PdfCompressionResult(
        bytes: small,
        bytesBefore: 1700 * 1024,
        bytesAfter: small.length,
        objectsBefore: 7,
        objectsAfter: 8,
        streamsDeflated: 0,
        compacted: true,
        lineArtConverted: 1,
        steps: [
          PdfCompressionStep(
            kind: PdfCompressionKind.lineArt,
            bytesBefore: 1700 * 1024,
            bytesAfter: small.length,
          ),
        ],
      );
    });
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(
        find.text('This PDF stores scanned drawings as 298,854 vector '
            'strokes. Converting them to images makes the file much smaller '
            'and faster to display.'),
        findsOneWidget);
    await _tap(tester, 'reduce-size-convert-line-art');
    await tester.pumpAndSettle();

    expect(requests, hasLength(2));
    expect(requests.last.convertScannedLineArt, isTrue);
    expect(requests.last.targetDpi, isNull,
        reason: 'only line art changes; images stay lossless');
    expect(
        find.byKey(const ValueKey('reduce-size-line-art-hint')), findsNothing);
    expect(find.text('Scanned line art'), findsOneWidget);
    expect(find.text('160.0 KiB'), findsWidgets);
  });

  testWidgets('convertScannedLineArt opens lossless with line art on',
      (tester) async {
    PdfCompressionOptions? requested;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return TextButton(
          onPressed: () => showPdfOptimizerDialog(
            context,
            bytes: buildClassicPdf(),
            title: 'Drawing.pdf',
            convertScannedLineArt: true,
            runner: (bytes, options) async {
              requested = options;
              return _result(bytes);
            },
            saveCopy: (_, __, ___) async =>
                const PdfOptimizerSaveOutcome.cancelled(),
          ),
          child: const Text('Open'),
        );
      }),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Custom settings'), findsOneWidget);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(requested!.convertScannedLineArt, isTrue);
    expect(requested!.targetDpi, isNull,
        reason: 'only line art changes; images stay lossless');
  });

  testWidgets('initialPreset opens the dialog on that preset', (tester) async {
    PdfCompressionOptions? requested;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return TextButton(
          onPressed: () => showPdfOptimizerDialog(
            context,
            bytes: buildClassicPdf(),
            title: 'Scan.pdf',
            initialPreset: PdfCompressionPreset.printer,
            runner: (bytes, options) async {
              requested = options;
              return _result(bytes);
            },
            saveCopy: (_, __, ___) async =>
                const PdfOptimizerSaveOutcome.cancelled(),
          ),
          child: const Text('Open'),
        );
      }),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Print — 300 DPI, JPEG quality 90'), findsOneWidget);
    await _tap(tester, 'reduce-size-run');
    await tester.pumpAndSettle();
    expect(requested!.targetDpi, 300);
    expect(requested!.convertScannedLineArt, isTrue);
  });
}
