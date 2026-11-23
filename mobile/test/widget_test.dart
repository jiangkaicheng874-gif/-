import 'package:flutter_test/flutter_test.dart';

import 'package:budong_tongxue/main.dart';

void main() {
  testWidgets('App launches and shows the home page', (WidgetTester tester) async {
    await tester.pumpWidget(const BudongApp());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(BudongApp), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
