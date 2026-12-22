import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../example/main.dart';

void main() {
  testWidgets('Sign asks for an identity the first time', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: SecureStorageExample()));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Sign'));
    await tester.pumpAndSettle();
    expect(find.byType(CreateSigningIdentityForm), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
