import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../example/main.dart';

void main() {
  testWidgets('the example opens the optimizer dialog', (tester) async {
    await tester.pumpWidget(const OptimizerExample());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reduce file size…'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reduce-size-dialog')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
