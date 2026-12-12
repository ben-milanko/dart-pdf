import 'package:dart_pdf_editor_app/devtools_panel.dart';
import 'package:dart_pdf_editor_app/windows_activity.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const channel = MethodChannel('dev.milanko.dartpdf/activity');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('only known actions and renderer requests enter the report', () {
    for (final action in WindowsActivity.values) {
      final record = WindowsActivityRecord(action, DateTime.utc(2026), false);
      expect(WindowsActivityRecord.parse(record.encode())!.toJson(),
          record.toJson());
    }
    for (final invalid in [
      null,
      '',
      'v2;1000;print;1',
      'v1;1000;private.pdf;1',
      'v1;1000;print;1;name',
      'v1;1000;print;x',
      'v1;-1;print;0',
      'v1;9223372036854775807;print;1',
    ]) {
      expect(WindowsActivityRecord.parse(invalid), isNull);
    }
  });

  testWidgets('a new Windows launch keeps the prior action visible (#1368)',
      (tester) async {
    const previous = 'v1;1000;exportImage;0';
    final writes = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'previous') return previous;
      expect(call.method, 'record');
      writes.add(call.arguments as String);
      return null;
    });
    WindowsActivityJournal.start(
        ['--disable-impeller', r'C:\Private\scan.pdf']);
    WindowsActivityJournal.record(WindowsActivity.automaticOcr);
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: DevToolsPanel(onClose: () {}))));
    await tester.pump();
    expect(writes.map((value) => WindowsActivityRecord.parse(value)!.activity),
        [WindowsActivity.startup, WindowsActivity.automaticOcr]);
    expect(writes.every((value) => value.endsWith(';1')), isTrue);
    expect(writes.join(), isNot(contains('Private')));
    expect(find.text('Previous Windows session'), findsOneWidget);
    expect(find.text('exportImage'), findsOneWidget);
    expect(find.text('1970-01-01T00:00:01.000Z'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    WindowsActivityJournal.start([]);
    expect(WindowsActivityRecord.parse(writes.last)!.disableImpeller, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('diagnostics tolerate an older Windows runner', (tester) async {
    messenger.setMockMethodCallHandler(
        channel, (_) async => throw MissingPluginException());
    WindowsActivityJournal.start([]);
    expect(await WindowsActivityJournal.previous(), isNull);
    await tester.pump();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('other platforms do not send activity records', (tester) async {
    messenger.setMockMethodCallHandler(
        channel, (_) async => fail('Windows only'));
    WindowsActivityJournal.start([]);
    WindowsActivityJournal.record(WindowsActivity.print);
    expect(await WindowsActivityJournal.previous(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
