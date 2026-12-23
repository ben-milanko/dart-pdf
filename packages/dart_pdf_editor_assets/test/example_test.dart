import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';

import '../example/main.dart';

void main() {
  testWidgets('the example opens the editor', (tester) async {
    await tester.pumpWidget(const AssetsExample());
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PdfEditorView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
