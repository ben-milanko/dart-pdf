// printDocumentPages prints a PDF through the platform runner: natively as
// vector where the OS can (printPdf), else by rasterising each page and
// streaming it (beginJob/printPage/endJob) on Windows/Linux. The real channel
// needs a runner, so here we mock it and assert both paths.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart';
import 'package:pdf_test_fixtures/pdf_test_fixtures.dart';

import 'package:dart_pdf_printing/src/native_print_io.dart';
import 'package:dart_pdf_printing/dart_pdf_printing.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.milanko.dart_pdf_printing');
  final messenger = binding.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('an explicit printer goes straight to the selected Windows queue',
      (tester) async {
    await tester.runAsync(() async {
      final methods = <String>[];
      Map? options;
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'beginJob') {
          options = call.arguments as Map;
          return {'vector': true};
        }
        return true;
      });
      final result = await printDocumentPages(
        buildMultiPagePdf(1),
        name: 'Direct',
        useDocumentPageSize: true,
        destination: const PrintDestination(
          printer: 'Office printer',
          color: false,
          duplex: PrintDuplex.longEdge,
          tray: 7,
        ),
      );
      expect(methods, ['beginJob', 'printPageVector', 'endJob']);
      expect(result, PrintDialogResult.handedToSystem);
      expect(options, containsPair('printer', 'Office printer'));
      expect(options, containsPair('color', false));
      expect(options, containsPair('duplex', 'longEdge'));
      expect(options, containsPair('tray', 7));
      expect(options, containsPair('pageWidth', 612));
      expect(options, containsPair('pageHeight', 792));
    });
  });

  test('an unavailable selected printer never falls back to a print dialog',
      () async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      throw PlatformException(code: 'print_failed', message: 'Printer removed');
    });
    await expectLater(
      printDocumentPages(
        buildMultiPagePdf(1),
        name: 'Direct',
        destination: const PrintDestination(printer: 'Removed printer'),
      ),
      throwsA(isA<PlatformException>()),
    );
    expect(methods, ['beginJob']);
  });

  testWidgets('direct spooling failures are reported and the job is discarded',
      (tester) async {
    await tester.runAsync(() async {
      final methods = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'beginJob') return {'vector': true};
        if (call.method == 'endJob') {
          throw PlatformException(
              code: 'print_failed', message: 'Spool failure');
        }
        return true;
      });
      await expectLater(
        printDocumentPages(
          buildMultiPagePdf(1),
          name: 'Direct',
          destination: const PrintDestination(printer: 'Office printer'),
        ),
        throwsA(isA<PlatformException>()),
      );
      expect(methods, ['beginJob', 'printPageVector', 'endJob', 'cancelJob']);
    });
  });

  testWidgets(
      'a rejected vector sheet discards the job before submission and can retry',
      (tester) async {
    await tester.runAsync(() async {
      final methods = <String>[];
      var rejectAfterOneSheet = true;
      var pages = 0;
      const reason =
          'The print job exceeds the memory limit. Print fewer pages at once.';
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'beginJob') {
          pages = 0;
          return {'vector': true, 'positionedGdiText': true};
        }
        if (call.method == 'printPageVector' &&
            ++pages == 2 &&
            rejectAfterOneSheet) {
          throw PlatformException(code: 'print_failed', message: reason);
        }
        return true;
      });
      const destination = PrintDestination(printer: 'Office printer');
      await expectLater(
        printDocumentPages(
          buildMultiPagePdf(2),
          name: 'Over budget',
          destination: destination,
        ),
        throwsA(isA<PlatformException>()
            .having((error) => error.message, 'message', reason)),
      );
      expect(methods,
          ['beginJob', 'printPageVector', 'printPageVector', 'cancelJob']);

      methods.clear();
      rejectAfterOneSheet = false;
      expect(
        await printDocumentPages(
          buildMultiPagePdf(1),
          name: 'Smaller retry',
          destination: destination,
        ),
        PrintDialogResult.handedToSystem,
      );
      expect(methods, ['beginJob', 'printPageVector', 'endJob']);
    });
  });

  test('prints the PDF as vector via printPdf when supported', () async {
    Uint8List? sentPdf;
    String? name;
    var beginJobs = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'printPdf':
          final args = call.arguments as Map;
          sentPdf = args['pdf'] as Uint8List;
          name = args['name'] as String?;
          return true;
        case 'beginJob':
          beginJobs += 1;
          return {'dpi': 72};
      }
      return null;
    });

    final pdf = Uint8List.fromList('%PDF-1.7 vector'.codeUnits);
    final result = await printDocumentPages(pdf, name: 'Report');
    expect(result, PrintDialogResult.handedToSystem);

    expect(sentPdf, pdf); // the whole document went over verbatim
    expect(name, 'Report');
    expect(beginJobs, 0); // never rasterised
  });

  test('legacy PDF jobs leave native paper selection unchanged', () async {
    Map? sent;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent = call.arguments as Map;
      return true;
    });
    final pdf = buildMultiPagePdf(1);
    await printDocumentPages(pdf, name: 'Legacy');
    expect(sent, {'name': 'Legacy', 'pdf': pdf});
  });

  testWidgets('prepared sheets preserve physical dimensions on both channels',
      (tester) async {
    await tester.runAsync(() async {
      final requests = <String, Map>{};
      Uint8List? stream;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'printPdf':
            requests[call.method] = call.arguments as Map;
            throw MissingPluginException('streaming native runner');
          case 'beginJob':
            requests[call.method] = call.arguments as Map;
            return {'vector': true};
          case 'printPageVector':
            stream = (call.arguments as Map)['page'] as Uint8List;
            return true;
          case 'endJob':
            return true;
        }
        return null;
      });

      await printDocumentPages(buildMultiPagePdf(1),
          name: 'Prepared', useDocumentPageSize: true);

      for (final method in ['printPdf', 'beginJob']) {
        expect(requests[method]?['useDocumentPageSize'], isTrue);
        expect(requests[method]?['pageWidth'], 612);
        expect(requests[method]?['pageHeight'], 792);
      }
      // The per-page native path receives the same physical dimensions that
      // seed the PDF-native print dialog, in the vector stream's f32 header.
      final header = ByteData.sublistView(stream!);
      expect(header.getFloat32(4, Endian.little), 612);
      expect(header.getFloat32(8, Endian.little), 792);
    });
  });

  test('a cancelled vector dialog completes without rasterising', () async {
    var beginJobs = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'printPdf':
          return false; // user cancelled the native print dialog
        case 'beginJob':
          beginJobs += 1;
          return {'dpi': 72};
      }
      return null;
    });

    final result = await printDocumentPages(
        Uint8List.fromList('%PDF-1.7'.codeUnits),
        name: 'Report');
    expect(result, PrintDialogResult.cancelled);
    expect(beginJobs, 0);
  });

  testWidgets('a cancelled desktop dialog reports the cancel', (tester) async {
    await tester.runAsync(() async {
      final methods = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        switch (call.method) {
          case 'printPdf':
            throw MissingPluginException('no printPdf on this platform');
          case 'beginJob':
            return {'vector': true};
          case 'endJob':
            return false; // user cancelled the system print dialog
        }
        return true;
      });

      final result =
          await printDocumentPages(buildMultiPagePdf(1), name: 'Report');
      expect(result, PrintDialogResult.cancelled);
      // A cancel is not a failure: the job is not torn down a second time.
      expect(methods, ['printPdf', 'beginJob', 'printPageVector', 'endJob']);
    });
  });

  test('a runner that answers null is taken as having printed', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    final result = await printDocumentPages(
        Uint8List.fromList('%PDF-1.7'.codeUnits),
        name: 'Report');
    expect(result, PrintDialogResult.handedToSystem);
  });

  testWidgets('prints vector op streams when the runner reports vector support',
      (tester) async {
    await tester.runAsync(() async {
      var ends = 0;
      final streams = <Uint8List>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'printPdf':
            throw MissingPluginException('no printPdf on this platform');
          case 'beginJob':
            return {'dpi': 300, 'vector': true};
          case 'printPageVector':
            streams.add((call.arguments as Map)['page'] as Uint8List);
            return true;
          case 'printPage':
            fail('must not rasterise when the runner supports vector');
          case 'endJob':
            ends += 1;
            return true;
        }
        return null;
      });

      final progress = <(int, int)>[];
      await printDocumentPages(buildMultiPagePdf(2),
          name: 'Report',
          onProgress: (rendered, total) => progress.add((rendered, total)));

      expect(streams, hasLength(2));
      for (final stream in streams) {
        // The vector-print magic header: 'V' 'P' 'R' 1.
        expect(stream.sublist(0, 4), [0x56, 0x50, 0x52, 0x01]);
      }
      expect(ends, 1);
      expect(progress, [(1, 2), (2, 2)]);
    });
  });

  testWidgets('Windows runner enables positioned text without rasterising',
      (tester) async {
    await tester.runAsync(() async {
      Future<Uint8List> streamFor(bool positioned) async {
        Uint8List? stream;
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'printPdf':
              throw MissingPluginException();
            case 'beginJob':
              return {'vector': true, 'positionedGdiText': positioned};
            case 'printPageVector':
              stream = (call.arguments as Map)['page'] as Uint8List;
              return true;
            case 'printPage':
              fail('positioned text must remain vector');
            case 'endJob':
              return true;
          }
          return null;
        });
        expect(await printDocumentPages(buildClassicPdf(), name: 'Report'),
            PrintDialogResult.handedToSystem);
        return stream!;
      }

      final legacy = decodeVectorPrint(await streamFor(false))
          .ops
          .whereType<VpText>()
          .toList();
      final positioned = decodeVectorPrint(await streamFor(true))
          .ops
          .whereType<VpText>()
          .toList();
      expect(legacy.single.text, 'Hello, world!');
      expect(positioned.map((op) => op.text).join(), 'Hello,world!');
      expect(positioned.every((op) => op.text.length == 1), isTrue);
      expect(positioned[6].matrix[4] - positioned[5].matrix[4],
          greaterThan(3)); // a real word gap, not a drawable space
    });
  });

  testWidgets('copies reuse each sheet and progress counts distinct sheets',
      (tester) async {
    await tester.runAsync(() async {
      final streams = <Uint8List>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'printPdf':
            throw MissingPluginException('no printPdf on this platform');
          case 'beginJob':
            return {'vector': true};
          case 'printPageVector':
            streams.add((call.arguments as Map)['page'] as Uint8List);
            return true;
          case 'endJob':
            return true;
        }
        return null;
      });

      final source = PdfDocument.open(buildMultiPagePdf(3));
      final job = preparePrintDocument(
          source, PrintSettings(pages: [0, 1, 2], copies: 10));
      final progress = <(int, int)>[];
      await printDocumentPages(job,
          name: 'Copies',
          useDocumentPageSize: true,
          onProgress: (rendered, total) => progress.add((rendered, total)));

      expect(streams, hasLength(30));
      // Collated: every copy replays the same three encoded sheets in order.
      for (var i = 3; i < streams.length; i++) {
        expect(streams[i], streams[i % 3], reason: '$i');
      }
      expect(progress, [(1, 3), (2, 3), (3, 3)]);
    });
  });

  testWidgets('falls back to rasterising when printPdf is unimplemented',
      (tester) async {
    await tester.runAsync(() async {
      var ends = 0;
      final images = <Uint8List>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'printPdf':
            throw MissingPluginException('no printPdf on this platform');
          case 'beginJob':
            return {'dpi': 72};
          case 'printPage':
            images.add((call.arguments as Map)['image'] as Uint8List);
            return true;
          case 'endJob':
            ends += 1;
            return true;
        }
        return null;
      });

      final progress = <(int, int)>[];
      await printDocumentPages(buildMultiPagePdf(2),
          name: 'Report',
          onProgress: (rendered, total) => progress.add((rendered, total)));

      expect(images, hasLength(2));
      for (final image in images) {
        expect(image[0], 0xFF); // JPEG SOI
        expect(image[1], 0xD8);
      }
      expect(ends, 1);
      expect(progress, [(1, 2), (2, 2)]);
    });
  });

  testWidgets('propagates MissingPluginException when there is no printer',
      (tester) async {
    await tester.runAsync(() async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        // Neither native PDF printing nor rasterising is available.
        throw MissingPluginException('no native printer');
      });

      await expectLater(
        printDocumentPages(buildMultiPagePdf(1), name: 'Report'),
        throwsA(isA<MissingPluginException>()),
      );
    });
  });

  testWidgets('aborts and throws when the printer rejects a rastered page',
      (tester) async {
    await tester.runAsync(() async {
      var cancels = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'printPdf':
            throw MissingPluginException('no printPdf');
          case 'beginJob':
            return {'dpi': 72};
          case 'printPage':
            return false; // rejected
          case 'cancelJob':
            cancels += 1;
            return null;
        }
        return null;
      });

      await expectLater(
        printDocumentPages(buildMultiPagePdf(1), name: 'Report'),
        throwsA(isA<PlatformException>()),
      );
      expect(cancels, 1);
    });
  });

  group('spool progress and cancellation (#1377)', () {
    const direct = PrintDestination(printer: 'Office printer');
    const fast = Duration(milliseconds: 5);

    testWidgets('a runner without spool progress is reported once, unknown',
        (tester) async {
      await tester.runAsync(() async {
        final methods = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          methods.add(call.method);
          if (call.method == 'beginJob') return {'vector': true};
          if (call.method == 'endJob') {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          return true;
        });
        final sending = <PrintSpoolProgress>[];
        final result = await printDocumentPages(buildMultiPagePdf(3),
            name: 'Direct',
            destination: direct,
            spoolPollInterval: fast,
            onSending: sending.add);
        expect(result, PrintDialogResult.handedToSystem);
        expect(sending, [const PrintSpoolProgress(total: 3)]);
        expect(methods, isNot(contains('jobProgress')));
      });
    });

    testWidgets('polls the sheets sent while the runner spools',
        (tester) async {
      await tester.runAsync(() async {
        final spooled = Completer<bool>();
        var sent = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'beginJob':
              return {'vector': true, 'spoolProgress': true};
            case 'endJob':
              return spooled.future;
            case 'jobProgress':
              // A poll that races the reply is not reported, so finish one
              // poll after the last sheet.
              if (sent > 3 && !spooled.isCompleted) spooled.complete(true);
              return {
                'stage': 'drawPage',
                'sent': (sent++).clamp(0, 3),
                'sheets': 3
              };
          }
          return true;
        });
        final sending = <PrintSpoolProgress>[];
        final result = await printDocumentPages(buildMultiPagePdf(3),
            name: 'Direct',
            destination: direct,
            spoolPollInterval: fast,
            onSending: sending.add);
        expect(result, PrintDialogResult.handedToSystem);
        expect(sending.map((p) => p.sent), [0, 1, 2, 3]);
        expect(sending.every((p) => p.total == 3 && !p.stalled), isTrue);
      });
    });

    testWidgets('a spool that stops moving is flagged as stalled',
        (tester) async {
      await tester.runAsync(() async {
        final spooled = Completer<bool>();
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'beginJob':
              return {'vector': true, 'spoolProgress': true};
            case 'endJob':
              return spooled.future;
            case 'jobProgress':
              return {'stage': 'drawPage', 'sent': 1, 'sheets': 3};
          }
          return true;
        });
        final sending = <PrintSpoolProgress>[];
        final job = printDocumentPages(buildMultiPagePdf(3),
            name: 'Direct',
            destination: direct,
            spoolPollInterval: fast,
            stallAfter: const Duration(milliseconds: 40), onSending: (p) {
          sending.add(p);
          if (p.stalled && !spooled.isCompleted) spooled.complete(true);
        });
        expect(await job.timeout(const Duration(seconds: 10)),
            PrintDialogResult.handedToSystem);
        expect(sending.first.stalled, isFalse);
        expect(sending.last,
            const PrintSpoolProgress(total: 3, sent: 1, stalled: true));
      });
    });

    testWidgets('cancelling while preparing stops before submission',
        (tester) async {
      await tester.runAsync(() async {
        final methods = <String>[];
        final cancellation = PrintJobCancellation();
        messenger.setMockMethodCallHandler(channel, (call) async {
          methods.add(call.method);
          if (call.method == 'beginJob') return {'vector': true};
          return true;
        });
        final result = await printDocumentPages(buildMultiPagePdf(3),
            name: 'Direct',
            destination: direct,
            cancellation: cancellation, onProgress: (rendered, _) {
          if (rendered == 1) cancellation.cancel();
        });
        expect(result, PrintDialogResult.cancelled);
        expect(methods, ['beginJob', 'printPageVector', 'cancelJob']);
      });
    });

    testWidgets('cancelling while spooling asks the runner to abandon the job',
        (tester) async {
      await tester.runAsync(() async {
        final methods = <String>[];
        final cancellation = PrintJobCancellation();
        final spooled = Completer<bool>();
        messenger.setMockMethodCallHandler(channel, (call) async {
          methods.add(call.method);
          switch (call.method) {
            case 'beginJob':
              return {'vector': true, 'spoolProgress': true};
            case 'endJob':
              return spooled.future;
            case 'jobProgress':
              return {'stage': 'drawPage', 'sent': 1, 'sheets': 3};
            case 'cancelJob':
              // The runner aborts at the next sheet and reports a cancel.
              spooled.complete(false);
              return null;
          }
          return true;
        });
        final result = await printDocumentPages(buildMultiPagePdf(3),
            name: 'Direct',
            destination: direct,
            cancellation: cancellation,
            spoolPollInterval: fast, onSending: (progress) {
          // The user presses Cancel once a sheet is through.
          if (progress.sent == 1) cancellation.cancel();
        });
        expect(result, PrintDialogResult.cancelled);
        expect(methods.where((m) => m == 'cancelJob'), hasLength(1));
        expect(methods.last, 'cancelJob');
      });
    });

    for (final cancel in [false, true]) {
      testWidgets(
          'a lost status reply cannot block ${cancel ? 'Cancel' : 'completion'}',
          (tester) async {
        await tester.runAsync(() async {
          final cancellation = PrintJobCancellation();
          final spooled = Completer<bool>();
          final polling = Completer<void>();
          var cancels = 0;
          messenger.setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'beginJob':
                return {'vector': true, 'spoolProgress': true};
              case 'endJob':
                return spooled.future;
              case 'jobProgress':
                polling.complete();
                return Completer<Object>().future;
              case 'cancelJob':
                cancels++;
                return Completer<Object?>().future;
            }
            return true;
          });
          final job = printDocumentPages(buildMultiPagePdf(1),
              name: 'Direct',
              destination: direct,
              cancellation: cancellation,
              spoolPollInterval: fast,
              cancelGrace: const Duration(milliseconds: 40),
              onSending: (_) {});
          await polling.future.timeout(const Duration(seconds: 5));
          final result = job.timeout(const Duration(seconds: 2));
          if (cancel) {
            cancellation.cancel();
            await expectLater(
                result,
                throwsA(isA<PlatformException>()
                    .having((e) => e.code, 'code', printNotRespondingCode)));
            expect(cancels, 1);
            spooled.complete(false);
          } else {
            spooled.complete(true);
            expect(await result, PrintDialogResult.handedToSystem);
            expect(cancels, 0);
          }
        });
      });
    }

    testWidgets('a runner stuck after a cancel is abandoned with an error',
        (tester) async {
      await tester.runAsync(() async {
        final cancellation = PrintJobCancellation();
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'beginJob':
              return {'vector': true, 'spoolProgress': true};
            case 'endJob':
              return Completer<bool>().future; // a driver that never returns
            case 'jobProgress':
              return {'stage': 'endDoc', 'sent': 3, 'sheets': 3};
          }
          return null;
        });
        final job = printDocumentPages(buildMultiPagePdf(3),
            name: 'Direct',
            destination: direct,
            cancellation: cancellation,
            spoolPollInterval: fast,
            cancelGrace: const Duration(milliseconds: 50),
            onSending: (p) => cancellation.cancel());
        await expectLater(
            job.timeout(const Duration(seconds: 10)),
            throwsA(isA<PlatformException>()
                .having((e) => e.code, 'code', printNotRespondingCode)));
        // The channel is free for the next attempt.
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'beginJob') return {'vector': true};
          return true;
        });
        expect(
            await printDocumentPages(buildMultiPagePdf(1),
                name: 'Again', destination: direct),
            PrintDialogResult.handedToSystem);
      });
    });
  });
}
