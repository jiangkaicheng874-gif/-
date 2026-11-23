import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:budong_tongxue/main.dart';

void main() {
  testWidgets('App launches and switches tabs', (WidgetTester tester) async {
    await tester.pumpWidget(const BudongApp());
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoTabBar), findsOneWidget);

    await tester.tap(find.text('授课').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('即将开放'), findsWidgets);

    await tester.tap(find.text('报告').last);
    await tester.pumpAndSettle();
    expect(find.text('还没有新的学习报告'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });
}
