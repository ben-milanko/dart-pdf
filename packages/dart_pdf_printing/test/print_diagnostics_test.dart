import 'package:dart_pdf_printing/dart_pdf_printing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.milanko.dart_pdf_printing');
  final messenger = binding.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  group('PrintJobTrace.parse', () {
    test('reads every field of a native record', () {
      final trace = PrintJobTrace.parse(
          'v1;state=active;stage=drawPage;page=3;pages=12;route=direct;'
          'format=vector;started=1764633600000;updated=1764633601250')!;
      expect(trace.state, PrintJobState.active);
      expect(trace.finished, isFalse);
      expect(trace.stage, 'drawPage');
      expect(trace.page, 3);
      expect(trace.pages, 12);
      expect(trace.route, 'direct');
      expect(trace.format, 'vector');
      expect(trace.reachedNativeSubmission, isTrue);
      expect(trace.started, DateTime.utc(2025, 12, 2));
      expect(trace.updated!.difference(trace.started!),
          const Duration(milliseconds: 1250));
      expect(trace.describe(),
          'active at drawPage on sheet 3 of 12 after 1250 ms (direct, vector)');
    });

    test('splits preparation from spooling once the job was submitted', () {
      final trace = PrintJobTrace.parse(
          'v1;state=active;stage=drawPage;page=87;pages=87;route=direct;'
          'format=vector;started=1000;submitted=61000;updated=181000')!;
      expect(trace.submitted,
          DateTime.fromMillisecondsSinceEpoch(61000, isUtc: true));
      expect(trace.toJson()['submitted'], trace.submitted!.toIso8601String());
      expect(
          trace.describe(),
          'active at drawPage on sheet 87 of 87 after 180000 ms '
          '(60000 ms preparing, 120000 ms spooling) (direct, vector)');
    });

    test('a record that stops while receiving never reached Windows', () {
      final trace = PrintJobTrace.parse(
          'v1;state=active;stage=receiving;page=4;pages=0;route=direct;'
          'started=1;updated=2')!;
      expect(trace.reachedNativeSubmission, isFalse);
      expect(trace.format, isEmpty);
      expect(
          trace.describe(),
          'active at preparing sheet 5 in the app (4 received) after 1 ms '
          '(direct)');
    });

    test('tolerates new fields and rejects unknown versions or states', () {
      expect(
          PrintJobTrace.parse('v1;state=printed;stage=deleteDC;future=x;page=0')
              ?.state,
          PrintJobState.printed);
      expect(PrintJobTrace.parse('v2;state=printed;stage=deleteDC'), isNull);
      expect(PrintJobTrace.parse('v1;state=exploded;stage=endDoc'), isNull);
      expect(PrintJobTrace.parse('v1;state=failed'), isNull);
      expect(PrintJobTrace.parse(''), isNull);
      expect(PrintJobTrace.parse(null), isNull);
    });
  });

  group('printJobDiagnostics', () {
    test('an unfinished last job with no job running is the interrupted one',
        () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'printJobDiagnostics');
        return {
          'last': 'v1;state=active;stage=endDoc;page=0;pages=2;'
              'route=direct;format=vector;started=1;updated=9',
          'interrupted': null,
          'active': false,
        };
      });
      final diagnostics = (await printJobDiagnostics())!;
      expect(diagnostics.interrupted?.stage, 'endDoc');
      expect(diagnostics.toJson()['interrupted'], isA<Map<String, Object?>>());
    });

    test('a job running in this process is not reported as interrupted',
        () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        return {
          'last': 'v1;state=active;stage=receiving;page=1;pages=0;'
              'route=direct;started=1;updated=2',
          'interrupted': 'v1;state=active;stage=startPage;page=7;pages=9;'
              'route=systemDialog;format=vector;started=1;updated=2',
          'active': true,
        };
      });
      final diagnostics = (await printJobDiagnostics())!;
      expect(diagnostics.last?.stage, 'receiving');
      // The earlier crash is still reported; the live job is not.
      expect(diagnostics.interrupted?.stage, 'startPage');
      expect(diagnostics.interrupted?.page, 7);
    });

    test('a finished last job leaves only the preserved interruption',
        () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        return {
          'last': 'v1;state=printed;stage=deleteDC;page=0;pages=1;'
              'route=direct;format=vector;started=1;updated=2',
          'interrupted': null,
          'active': false,
        };
      });
      final diagnostics = (await printJobDiagnostics())!;
      expect(diagnostics.last?.finished, isTrue);
      expect(diagnostics.interrupted, isNull);
    });

    test('platforms without the journal answer null', () async {
      // No handler: MissingPluginException, as on Linux, Apple and Android.
      expect(await printJobDiagnostics(), isNull);
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'print_failed');
      });
      expect(await printJobDiagnostics(), isNull);
    });
  });
}
