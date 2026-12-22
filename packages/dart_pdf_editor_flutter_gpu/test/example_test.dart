import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter_test/flutter_test.dart';

import '../example/main.dart';

void main() {
  testWidgets('the example opens the reader without a GPU', (tester) async {
    await tester.pumpWidget(const GpuExample());
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PdfReader), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
