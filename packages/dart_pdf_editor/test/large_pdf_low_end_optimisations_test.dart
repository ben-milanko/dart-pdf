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
  ) {}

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

  group('Large PDF low-end optimisations', () {
    test(
      'PdfEditingController._commitSavedTail grows large buffers with bounded slack instead of 2x doubling',
      () {
        final padded16MiB = _buildPaddedPdf(16 * 1024 * 1024);
        final controller = PdfEditingController(padded16MiB);
        addTearDown(controller.dispose);

        final beforeCap = controller.bytes.buffer.lengthInBytes;
        controller.apply((editor) {
          editor.addInk(
            0,
            [
              [(10.0, 10.0), (50.0, 50.0)],
            ],
            name: 'ink_1',
          );
        });
        final afterCap = controller.bytes.buffer.lengthInBytes;

        // 16 MiB must grow by bounded slack (~2 MiB), NOT double to 32 MiB.
        expect(afterCap, lessThan((beforeCap * 1.25).round()));
        expect(afterCap, greaterThanOrEqualTo(controller.bytes.length));
      },
    );

    test(
      'PdfEditingController.applyRemoteChanges replays a batch in 1 commit, seals undo, and emits nothing',
      () {
        final pdfBytes = buildMultiPagePdf(20);
        final source = PdfEditingController(pdfBytes);
        final changes = <PdfAnnotationChange>[];
        for (var i = 0; i < 40; i++) {
          final page = i % 20;
          source.apply((editor) {
            editor.addInk(
              page,
              [
                [(20.0 + i, 20.0), (60.0 + i, 60.0)],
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

        final target = PdfEditingController(pdfBytes);
        addTearDown(target.dispose);
        final emitted = <List<PdfAnnotationChange>>[];
        final sub = target.annotationChanges.listen(emitted.add);
        addTearDown(sub.cancel);

        var commits = 0;
        target.addListener(() => commits++);

        // Apply all 40 creations in a single commit.
        expect(target.applyRemoteChanges(changes), isTrue);
        expect(commits, 1);
        expect(emitted, isEmpty);
        expect(target.canUndo, isFalse, reason: 'batch seals the undo floor');
        for (var i = 0; i < 40; i++) {
          expect(target.findAnnotationByName('mark_$i'), isNotNull);
        }

        // Subsequent local edit stays undoable down to the batch checkpoint.
        target.apply((editor) {
          editor.addInk(
            0,
            [
              [(10.0, 10.0), (20.0, 20.0)],
            ],
            name: 'local_1',
          );
        });
        expect(target.canUndo, isTrue);
        target.undo();
        expect(target.findAnnotationByName('local_1'), isNull);
        expect(target.findAnnotationByName('mark_0'), isNotNull);

        // Batch remove 20 marks + update mark_0 twice in one batch.
        commits = 0;
        final secondBatch = <PdfAnnotationChange>[
          for (var i = 20; i < 40; i++)
            PdfAnnotationChange(
              kind: PdfAnnotationChangeKind.removed,
              pageIndex: i % 20,
              name: 'mark_$i',
            ),
          changes.first,
          PdfAnnotationChange(
            kind: PdfAnnotationChangeKind.removed,
            pageIndex: 0,
            name: 'mark_0',
          ),
        ];
        expect(target.applyRemoteChanges(secondBatch), isTrue);
        expect(commits, 1);
        expect(target.findAnnotationByName('mark_0'), isNull);
        expect(target.findAnnotationByName('mark_1'), isNotNull);
        expect(target.findAnnotationByName('mark_39'), isNull);
      },
    );

    test(
      'PdfPerformancePolicy puts 183 MiB / 214p Combined Sets into conservative 1-worker mode',
      () {
        const auto = PdfPerformanceMode.auto();
        final desktopEnv = PdfPerformanceEnvironment(
          platform: PdfPerformancePlatform.desktop,
          logicalProcessors: 8,
          pageCount: 214,
          documentBytes: 183 * 1024 * 1024,
        );
        final desktopTier = PdfPerformancePolicy.initialTier(desktopEnv);
        final desktopTuning = PdfPerformancePolicy.tuning(
          environment: desktopEnv,
          mode: auto,
          tier: desktopTier,
        );
        expect(desktopTier, PdfPerformanceTier.conservative);
        expect(desktopTuning.workerCount, 1);

        final mobileEnv = PdfPerformanceEnvironment(
          platform: PdfPerformancePlatform.mobile,
          logicalProcessors: 6,
          pageCount: 60,
          documentBytes: 100 * 1024 * 1024,
        );
        expect(PdfPerformancePolicy.initialWorkerCount(mobileEnv, auto), 1);
      },
    );

    test(
      'PdfEditingController.bytes caches its view and PdfShellSessionLifecycle.update causes 0 worker respawns',
      () {
        var workerSpawns = 0;
        PdfRenderWorkerHost.debugSpawnOverride =
            (bytes, {required pageCount, workerCount, copySource = true}) {
          workerSpawns++;
          return _FakeRenderWorker();
        };
        addTearDown(() => PdfRenderWorkerHost.debugSpawnOverride = null);

        final editing = PdfEditingController(buildMultiPagePdf(4));
        addTearDown(editing.dispose);

        final view1 = editing.bytes;
        final view2 = editing.bytes;
        expect(identical(view1, view2), isTrue);

        final shell = PdfShellSessionLifecycle(
          bytes: editing.bytes,
          controller: null,
          preferences: null,
          viewerController: null,
          performance: null,
          documentId: 'stable-doc',
        );
        addTearDown(shell.dispose);

        workerSpawns = 0;
        // Repeated updates with editing.bytes or an equivalent sublistView
        // must not tear down the document or respawn workers.
        for (var i = 0; i < 10; i++) {
          final update = shell.update(
            bytes: i.isEven
                ? editing.bytes
                : Uint8List.sublistView(view1, 0, view1.length),
            controller: null,
            preferences: null,
            viewerController: null,
            performanceController: null,
            documentId: 'stable-doc',
          );
          expect(update.sessionChanged, isFalse);
        }
        expect(workerSpawns, 0);

        // An actual edit invalidates the cached bytes view and updates the shell.
        editing.apply((editor) {
          editor.addInk(
            0,
            [
              [(10.0, 10.0), (20.0, 20.0)],
            ],
            name: 'after_edit',
          );
        });
        expect(identical(editing.bytes, view1), isFalse);
        final afterEdit = shell.update(
          bytes: editing.bytes,
          controller: null,
          preferences: null,
          viewerController: null,
          performanceController: null,
          documentId: 'stable-doc',
        );
        expect(afterEdit.sessionChanged, isTrue);
        expect(workerSpawns, 1);
      },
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
  final obj4Prefix = '4 0 obj\n<< /Length $padBytes >>\nstream\n'.codeUnits;
  final obj4Suffix = '\nendstream\nendobj\n'.codeUnits;
  final xrefOffset =
      obj4Offset + obj4Prefix.length + padBytes + obj4Suffix.length;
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
  var pos = 0;
  for (final chunk in [header, obj1, obj2, obj3, obj4Prefix]) {
    out.setRange(pos, pos + chunk.length, chunk);
    pos += chunk.length;
  }
  pos += padBytes;
  for (final chunk in [obj4Suffix, xref]) {
    out.setRange(pos, pos + chunk.length, chunk);
    pos += chunk.length;
  }
  return out;
}
