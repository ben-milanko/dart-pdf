import 'package:dart_pdf_tabs/dart_pdf_tabs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../example/main.dart';

void main() {
  testWidgets('the example adds a tab and switches from the overview',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: TabsExample()));
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.text('Untitled 1.pdf'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('desktop-tabs-button')));
    await tester.pumpAndSettle();
    expect(find.byType(DocumentTabTile), findsNWidgets(4));

    await tester.tap(find.byType(DocumentTabTile).first);
    await tester.pumpAndSettle();
    expect(find.byType(DocumentTabTile), findsNothing);
    expect(find.text('Site plan.pdf'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
