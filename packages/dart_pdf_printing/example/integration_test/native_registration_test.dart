import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native printer automatically registers in a plain Flutter host',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    const channel = MethodChannel('dev.milanko.dart_pdf_printing');
    final desktop = defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux;
    // Invalid arguments are rejected by the registered platform backend.
    // This never opens a print dialog or sends anything to a printer.
    await expectLater(
      channel.invokeMethod<void>(desktop ? 'printPageVector' : 'printPdf', {}),
      throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'bad_args')),
    );
    if (desktop) {
      final info = await channel.invokeMapMethod<String, dynamic>(
          'beginJob', {'name': 'Registration test'});
      expect(info?['vector'], isTrue);
      await channel.invokeMethod<void>('cancelJob');
    }
    if (defaultTargetPlatform == TargetPlatform.windows) {
      for (final method in [
        'printerSettings',
        'printerProperties',
        'beginJob'
      ]) {
        await expectLater(
          channel.invokeMethod<void>(method, {'printer': ''}),
          throwsA(isA<PlatformException>()
              .having((e) => e.code, 'code', 'bad_args')),
        );
      }
      // The crash breadcrumb journal (#1353) recorded the cancelled job
      // above in the registry, with no document name in it.
      final journal =
          await channel.invokeMapMethod<String, dynamic>('printJobDiagnostics');
      expect(journal?['active'], isFalse);
      final last = journal?['last'] as String?;
      expect(last, startsWith('v1;state=cancelled;stage=receiving;'));
      expect(last, contains(';route=systemDialog;'));
      expect(last, isNot(contains('Registration test')));

      // #1377: endJob answers through a callback (from the spool worker once
      // a job has sheets), and jobProgress reports between jobs. An empty
      // job fails before any dialog or printer DC, so this prints nothing.
      final idle =
          await channel.invokeMapMethod<String, dynamic>('jobProgress');
      expect(idle?['running'], isFalse);
      final begun = await channel.invokeMapMethod<String, dynamic>(
          'beginJob', {'name': 'Registration test'});
      expect(begun?['spoolProgress'], isTrue);
      await expectLater(
        channel.invokeMethod<bool>('endJob'),
        throwsA(isA<PlatformException>()
            .having((e) => e.code, 'code', 'print_failed')),
      );
      final failed =
          await channel.invokeMapMethod<String, dynamic>('printJobDiagnostics');
      expect(failed?['active'], isFalse);
      final record = failed?['last'] as String?;
      expect(record, startsWith('v1;state=failed;stage=submitted;'));
      expect(record, contains(';submitted='));
    }
  });
}
