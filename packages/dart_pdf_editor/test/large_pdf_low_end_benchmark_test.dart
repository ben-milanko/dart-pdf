import 'dart:typed_data';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:dart_pdf_editor/src/render_worker_host.dart';
import 'package:dart_pdf_editor/src/shell_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRenderWorker extends PdfRenderWorker {
  int revisionUpdates = 0;

  @override
  bool get isActive => true;

  @override
  bool get supportsRevisionUpdate => true;

  @override
  void updateRevision(
    int baseLength,
    Uint8List appendedBytes,
    int newLength,
    Set<int>? changedPages,
  ) {
    revisionUpdates++;
  }

  @override
  void cancel(int pageIndex, {int priority = 0}) {}

  @override
  void dispose() {}

  @override
  Future<List<PdfRenderCommand>?> record(
    int pageIndex, {
    bool annotations = true,
    Set<String> hiddenAnnotationSubtypes = const {},
    int priority = 0,
    double? imagePixelRatio,
    bool decodeImages = true,
    int? commandLimit,
    PdfRect? imageDecodeRegion,
    PdfPartialRecordSink? onPartial,
    PdfRecordDecodeGate? decodeGate,
  }) async =>
      null;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('large PDF low-end baseline benchmark', () {
    // 1. Buffer growth on first edit of a large (16 MiB) PDF.
    final bigPdf = _buildPaddedPdf(16 << 20);
    final bigController = PdfEditingController(bigPdf);
    final beforeCap = bigController.bytes.buffer.lengthInBytes;
    final swFirstEdit = Stopwatch()..start();
    bigController.apply((editor) {
      editor.addInk(
        0,
        [
          [(10.0, 10.0), (50.0, 50.0)],
        ],
        name: 'first-mark',
      );
    });
    swFirstEdit.stop();
    final afterCap = bigController.bytes.buffer.lengthInBytes;
    final capRatio = afterCap / beforeCap;
    bigController.dispose();

    // 2. Policy tier & worker count for 183 MB / 214p Combined Set &
    //    224 MB / 87p Correlation Pack on desktop & mobile.
    final combinedDesktop = PdfPerformanceEnvironment(
      platform: PdfPerformancePlatform.desktop,
      logicalProcessors: 8,
      pageCount: 214,
      documentBytes: 183 * 1024 * 1024,
    );
    final combinedDesktopTier =
        PdfPerformancePolicy.initialTier(combinedDesktop);
    final combinedDesktopTuning = PdfPerformancePolicy.tuning(
      environment: combinedDesktop,
      mode: const PdfPerformanceMode.auto(),
      tier: combinedDesktopTier,
    );
    final combinedMobile = PdfPerformanceEnvironment(
      platform: PdfPerformancePlatform.mobile,
      logicalProcessors: 6,
      pageCount: 214,
      documentBytes: 183 * 1024 * 1024,
    );
    final combinedMobileTier = PdfPerformancePolicy.initialTier(combinedMobile);
    final combinedMobileTuning = PdfPerformancePolicy.tuning(
      environment: combinedMobile,
      mode: const PdfPerformanceMode.auto(),
      tier: combinedMobileTier,
    );

    // 3. 200 remote annotation changes across a 214-page PDF.
    final pdf214 = buildMultiPagePdf(214);
    final source = PdfEditingController(pdf214);
    final changes = <PdfAnnotationChange>[];
    for (var i = 0; i < 200; i++) {
      final page = i % 214;
      source.apply((editor) {
        editor.addInk(
          page,
          [
            [(50.0, 50.0), (90.0, 90.0)],
          ],
          name: 'mark_$i',
        );
      });
      final ann = source.document
          .page(page)
          .annotations
          .firstWhere((a) => a.name == 'mark_$i');
      changes.add(
        PdfAnnotationChange(
          kind: PdfAnnotationChangeKind.created,
          pageIndex: page,
          name: 'mark_$i',
          snapshot: PdfAnnotationSnapshot.capture(
            source.document,
            ann,
            keepName: true,
          ),
        ),
      );
    }
    source.dispose();

    final target = PdfEditingController(pdf214);
    final sub = target.annotationChanges.listen((_) {});
    var targetCommits = 0;
    target.addListener(() => targetCommits++);
    final swRemote = Stopwatch()..start();
    for (final change in changes) {
      target.applyRemoteChange(change);
    }
    swRemote.stop();
    sub.cancel();
    target.dispose();

    final batchTarget = PdfEditingController(pdf214);
    final batchSub = batchTarget.annotationChanges.listen((_) {});
    var batchCommits = 0;
    batchTarget.addListener(() => batchCommits++);
    final swBatch = Stopwatch()..start();
    batchTarget.applyRemoteChanges(changes);
    swBatch.stop();
    batchSub.cancel();
    batchTarget.dispose();

    // 4. ShellSession byte-view rebuild restarts when controller.bytes is
    //    passed across 20 parent rebuilds.
    var workerSpawns = 0;
    PdfRenderWorkerHost.debugSpawnOverride =
        (bytes, {required pageCount, workerCount, copySource = true}) {
      workerSpawns++;
      return _FakeRenderWorker();
    };
    addTearDown(() => PdfRenderWorkerHost.debugSpawnOverride = null);

    final editing = PdfEditingController(buildMultiPagePdf(10));
    final shell = PdfShellSessionLifecycle(
      bytes: editing.bytes,
      controller: null,
      preferences: null,
      viewerController: null,
      performance: null,
      documentId: 'bench-doc',
    );
    addTearDown(() {
      shell.dispose();
      editing.dispose();
    });
    workerSpawns = 0;
    for (var i = 0; i < 20; i++) {
      shell.update(
        bytes: editing.bytes,
        controller: null,
        preferences: null,
        viewerController: null,
        performanceController: null,
        documentId: 'bench-doc',
      );
    }
    final spawnsAcrossRebuilds = workerSpawns;

    // ignore: avoid_print
    print(
      '\n=========== DART_PDF LARGE PDF LOW-END BENCHMARK ===========\n'
      '1. First edit on 16 MiB PDF:\n'
      '   beforeCap=${(beforeCap / (1024 * 1024)).toStringAsFixed(2)} MiB  '
      'afterCap=${(afterCap / (1024 * 1024)).toStringAsFixed(2)} MiB  '
      'ratio=${capRatio.toStringAsFixed(2)}x  '
      'time=${(swFirstEdit.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms\n'
      '2. Policy for 183 MB / 214p Combined Set:\n'
      '   desktop: tier=${combinedDesktopTier.name}, workers=${combinedDesktopTuning.workerCount}, '
      'preview=${combinedDesktopTuning.previewWindow}, cap=${combinedDesktopTuning.imagePixelRatioCap}\n'
      '   mobile:  tier=${combinedMobileTier.name}, workers=${combinedMobileTuning.workerCount}, '
      'preview=${combinedMobileTuning.previewWindow}, cap=${combinedMobileTuning.imagePixelRatioCap}\n'
      '3. 200 remote annotation changes on 214p PDF:\n'
      '   loop:  time=${(swRemote.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms  commits=$targetCommits\n'
      '   batch: time=${(swBatch.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms  commits=$batchCommits\n'
      '4. PdfShellSessionLifecycle.update with controller.bytes x20:\n'
      '   workerRespawns=$spawnsAcrossRebuilds\n'
      '============================================================\n',
    );
  });
}

Uint8List _buildPaddedPdf(int padBytes) {
  final header = '%PDF-1.4\n'.codeUnits;
  final obj1Offset = header.length;
  final obj1 = '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n'.codeUnits;
  final obj2Offset = obj1Offset + obj1.length;
  final obj2 =
      '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n'.codeUnits;
  final obj3Offset = obj2Offset + obj2.length;
  final obj3 =
      '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> /Contents 4 0 R >>\nendobj\n'
          .codeUnits;
  final obj4Offset = obj3Offset + obj3.length;
  final obj4Head = '4 0 obj\n<< /Length $padBytes >>\nstream\n'.codeUnits;
  final obj4Tail = '\nendstream\nendobj\n'.codeUnits;
  final xrefOffset = obj4Offset + obj4Head.length + padBytes + obj4Tail.length;
  final xref = 'xref\n0 5\n'
          '0000000000 65535 f \n'
          '${obj1Offset.toString().padLeft(10, '0')} 00000 n \n'
          '${obj2Offset.toString().padLeft(10, '0')} 00000 n \n'
          '${obj3Offset.toString().padLeft(10, '0')} 00000 n \n'
          '${obj4Offset.toString().padLeft(10, '0')} 00000 n \n'
          'trailer\n<< /Size 5 /Root 1 0 R >>\n'
          'startxref\n$xrefOffset\n%%EOF\n'
      .codeUnits;
  final total = xrefOffset + xref.length;
  final out = Uint8List(total);
  var p = 0;
  void put(List<int> src) {
    out.setRange(p, p + src.length, src);
    p += src.length;
  }

  put(header);
  put(obj1);
  put(obj2);
  put(obj3);
  put(obj4Head);
  out.fillRange(p, p + padBytes, 0x20);
  p += padBytes;
  put(obj4Tail);
  put(xref);
  return out;
}
