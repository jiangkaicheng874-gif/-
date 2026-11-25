import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:budong_tongxue/main.dart';

void main() {
  testWidgets('手机：底部标签栏可切换', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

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

  testWidgets('平板：左侧边栏 + 双栏', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(2560, 1600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const BudongApp());
    await tester.pumpAndSettle();

    // 宽屏不再显示底部标签栏，改为左侧边栏
    expect(find.byType(CupertinoTabBar), findsNothing);
    expect(find.text('AI 主动学习系统'), findsOneWidget);

    await tester.tap(find.text('授课').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('即将开放'), findsWidgets);

    expect(tester.takeException(), isNull);
  });
}
