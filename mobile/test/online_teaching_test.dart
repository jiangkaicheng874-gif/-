import 'dart:io';

import 'package:budong_tongxue/data/teaching_api.dart';
import 'package:budong_tongxue/models/models.dart';
import 'package:budong_tongxue/pages/prep_page.dart';
import 'package:budong_tongxue/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _RealHttp extends HttpOverrides {}

class _RetryApi extends TeachingApi {
  _RetryApi()
      : super('http://localhost',
            client: HttpOverrides.runWithHttpOverrides(
                HttpClient.new, _RealHttp()));

  final requests = <String>[];
  @override
  bool get isSignedIn => true;
  @override
  Future<int> assignmentFor(String point) async => 7;
  @override
  Future<void> savePlan(int assignment, String content) async {}
  @override
  Future<int> start(int assignment, String basis) async => 9;
  @override
  Future<List> history(int session) async => [
        {'id': 1, 'role': 'student', 'text': '你好，欢迎讲题。'},
      ];
  @override
  Future<List> send(int session, String id, String text) async {
    requests.add(id);
    if (requests.length == 1) {
      throw const TeachingApiError('tutor_unavailable', '讲题服务暂时不可用，请重试。');
    }
    return [
      {'id': 2, 'role': 'user', 'text': text},
      {'id': 3, 'role': 'student', 'text': '这是服务端返回的回复。'},
    ];
  }
}

Future<void> _load(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  addTearDown(state.dispose);
  await tester.pumpWidget(
      AppScope(state: state, child: const MaterialApp(home: PrepPage())));
  final outline = find.byType(TextField);
  await tester.ensureVisible(outline);
  await tester.enterText(outline, '先解释协方差，再举出一个例子。');
  await tester.pump();
  final start = find.text('开始教学');
  await tester.ensureVisible(start);
  await tester.tap(start);
  await tester.pumpAndSettle();
}

Future<void> _send(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('teaching-input')), text);
  await tester.tap(find.byKey(const Key('teaching-send')));
  await tester.pump();
}

Future<void> _eventually(WidgetTester tester, bool Function() check) async {
  final watch = Stopwatch()..start();
  while (!check() && watch.elapsed < const Duration(seconds: 42)) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(check(), isTrue, reason: '教学请求或 UI 未在预期时间完成');
}

void main() {
  testWidgets('在线讲题失败后保留草稿、复用 ID 并渲染服务端回复', (tester) async {
    final api = _RetryApi();
    final state = AppState(api: api);
    await _load(tester, state);
    const text = '协方差用来描述两个随机变量的线性变化关系。';
    await _send(tester, text);
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
    expect(find.textContaining('请重试'), findsOneWidget);
    await tester.tap(find.byKey(const Key('teaching-send')));
    await tester.pumpAndSettle();
    expect(find.text('这是服务端返回的回复。'), findsOneWidget);
    expect(api.requests.length, 2);
    expect(api.requests.first, api.requests.last);
  });

  final base = Platform.environment['LIVE_TEACHING_BASE_URL'];
  testWidgets('真实 Flutter 页 → Flask → Agent → 回复显示', (tester) async {
    final client =
        HttpOverrides.runWithHttpOverrides(HttpClient.new, _RealHttp());
    final state = AppState(api: TeachingApi(base!, client: client));
    await _load(tester, state);
    await tester.enterText(
        find.byKey(const Key('teaching-username')), 'demo_student');
    await tester.enterText(
        find.byKey(const Key('teaching-password')), 'Demo123456');
    await tester.runAsync(() async {
      await tester.tap(find.text('登录').last);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _eventually(tester,
        () => find.byKey(const Key('teaching-send')).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    for (final (turn, teaching) in [
      (1, '协方差用来描述两个随机变量的线性变化关系。'),
      (
        2,
        '令 X 等概率取 -1、0、1，令 Y=X²。因为 E[X]=0，E[XY]=E[X³]=0，所以协方差为零。但 Y 完全由 X 决定且不是常量，因此 X 与 Y 不独立。'
      ),
    ]) {
      await tester.runAsync(() async {
        await _send(tester, teaching);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await _eventually(
          tester,
          () =>
              state.messages.where((m) => m.role == Role.user).length == turn);
      final serverReply = state.messages.last;
      expect(serverReply.role, Role.student);
      expect(serverReply.id, isNotNull);
      await tester.pumpAndSettle();
      final bubble = find.descendant(
        of: find.byKey(ValueKey('teaching-message-${serverReply.id}')),
        matching: find.text(serverReply.text),
      );
      expect(bubble, findsOneWidget);
      debugPrint('线上界面第 $turn 轮：${serverReply.text}');
    }
    await tester.tap(find.text('结束'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('结束并查看报告'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _eventually(
        tester, () => find.text('查看本次讲题评价').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('查看本次讲题评价'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _eventually(
        tester, () => find.textContaining('本次讲题记录了 2 轮').evaluate().isNotEmpty);
    expect(tester.takeException(), isNull);
  }, skip: base == null);

  testWidgets('自由讲题可开始、展示初始知识并用题目独立解题', (tester) async {
    final client =
        HttpOverrides.runWithHttpOverrides(HttpClient.new, _RealHttp());
    final api = TeachingApi(base!, client: client);
    final state = AppState(api: api);
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(state.dispose);
    await tester.runAsync(() => api.signIn('demo_classmate', 'Demo123456'));
    await tester.pumpWidget(AppScope(
      state: state,
      child: const MaterialApp(home: PrepPage(free: true)),
    ));
    await tester.enterText(find.byType(TextField).first, '如何判断循环队列是空还是满？');
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('开始教学'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _eventually(tester, () => find.text('小知的知识状态').evaluate().isNotEmpty);
    await tester.runAsync(() async {
      await tester.tap(find.text('小知的知识状态'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _eventually(tester, () => find.text('初始知识').evaluate().isNotEmpty);
    expect(find.textContaining('教学目标覆盖 0/'), findsOneWidget);
    await tester.tap(find.text('小知的知识状态'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await _send(tester, '你自己做一下：容量为 5，front = rear = 2 且题设约定空队时两者相等。现在空吗？');
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _eventually(tester,
        () => state.messages.where((row) => row.role == Role.user).isNotEmpty);
    expect(state.messages.last.role, Role.student);
    expect(state.messages.last.id, isNotNull);
    expect(tester.takeException(), isNull);
  }, skip: base == null);
}
