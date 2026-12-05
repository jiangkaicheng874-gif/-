import 'dart:io';

import 'package:budong_tongxue/data/teaching_api.dart';
import 'package:budong_tongxue/interaction/rich_message.dart';
import 'package:budong_tongxue/pages/teach_page.dart';
import 'package:budong_tongxue/models/models.dart';
import 'package:budong_tongxue/main.dart';
import 'package:budong_tongxue/widgets/xiaozhi.dart';
import 'package:budong_tongxue/widgets/assignment_list.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:budong_tongxue/pages/prep_page.dart';
import 'package:budong_tongxue/pages/assignment_detail_page.dart';
import 'package:budong_tongxue/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:budong_tongxue/interaction/dictation.dart';
import 'package:budong_tongxue/interaction/mac_dictation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:budong_tongxue/data/api_client.dart';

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
  await tester.pump();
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
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('teaching-input')))
            .controller!
            .text,
        text);
    expect(find.textContaining('请重试'), findsOneWidget);
    await tester.tap(find.textContaining('请重试'));
    await tester.pumpAndSettle();
    expect(find.text('这是服务端返回的回复。'), findsOneWidget);
    expect(api.requests.length, 2);
    expect(api.requests.first, api.requests.last);
  });

  final base = Platform.environment['LIVE_TEACHING_BASE_URL'];
  final wavPath = Platform.environment['LIVE_DICTATION_WAV'];
  testWidgets('Flutter 上传录音到 Mac Whisper，返回草稿且会话消息不增加', (tester) async {
    const channel = MethodChannel('budong/teaching_recording');
    final wav = File(wavPath!).readAsBytesSync();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'finish' ? wav : null,
    );
    final client = ApiClient(
      baseUrl: base!,
      client: HttpOverrides.runWithHttpOverrides(HttpClient.new, _RealHttp()),
    );
    final dictation = Dictation(supported: true);
    addTearDown(client.close);
    addTearDown(dictation.dispose);
    await tester.runAsync(() async {
      final login = await client.post('/auth/login', body: {
        'username': 'demo_student',
        'password': 'Demo123456',
      }) as Map;
      client.token = login['access_token'] as String;
      final session = await client.post('/practice/sessions', body: {
        'topic': '语音输入联调',
        'requirements': '仅验证转写',
        'basis': 'normal',
        'request_id': 'dictation-${DateTime.now().microsecondsSinceEpoch}',
      }) as Map;
      final sessionId = session['id'] as int;
      final before = await client.get('/sessions/$sessionId/messages');
      final drafts = <String>[];
      for (var i = 0; i < 2; i++) {
        await dictation.begin(drafts.add, mac: MacDictation(client, sessionId));
        expect(dictation.usingMac, isTrue, reason: dictation.diagnostic);
        await dictation.finish();
        expect(drafts, hasLength(i + 1), reason: dictation.error);
        expect(drafts.last, contains('为什么'));
      }
      expect(await client.get('/sessions/$sessionId/messages'), before);
    });
  }, skip: base == null || wavPath == null);

  testWidgets('Flutter 手写画布经真实视觉转录、确认后发给 Agent 并载入板书', (tester) async {
    tester.view.physicalSize = const Size(1280, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final client =
        HttpOverrides.runWithHttpOverrides(HttpClient.new, _RealHttp());
    final api = TeachingApi(base!, client: client);
    final state = AppState(api: api);
    addTearDown(state.dispose);
    await tester.runAsync(() async {
      await api.signIn('demo_student', 'Demo123456');
      await state.startPractice('从手写板复述小算式', '将用户确认的板书作为题设。');
    });
    await tester.pumpWidget(
        AppScope(state: state, child: const MaterialApp(home: TeachPage())));
    await tester.tap(find.byTooltip('打开手写板'));
    await tester.pumpAndSettle();
    final home = tester.getCenter(find.byKey(const Key('handwriting-canvas')));
    final pointer = await tester.startGesture(home - const Offset(40, 28));
    await pointer.moveBy(const Offset(22, 0));
    await pointer.moveBy(const Offset(-24, 39));
    await pointer.moveBy(const Offset(28, 0));
    await pointer.up();
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('识别板书'));
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await _eventually(tester, () => find.text('核对板书').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsWidgets);
    await tester.enterText(find.byType(TextField).first, '2+5=9');
    await tester.pump();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    await _eventually(
        tester, () => find.text('当前消息附带已确认板书').evaluate().isNotEmpty);
    expect(state.messages.where((message) => message.hasBoard), isEmpty);
    final input = find.byKey(const Key('teaching-input'));
    await tester.enterText(input, '我来考考你，请复述板书原式。');
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('teaching-send')));
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await _eventually(
      tester,
      () =>
          state.messages.any((message) => message.hasBoard) ||
          find.textContaining('点此重试').evaluate().isNotEmpty ||
          find.textContaining('请重试').evaluate().isNotEmpty,
    );
    if (!state.messages.any((message) => message.hasBoard)) {
      final retry = find.textContaining('请重试');
      if (retry.evaluate().isNotEmpty) {
        await tester.runAsync(() async {
          await tester.tap(retry.first);
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
      }
    }
    await _eventually(
        tester, () => state.messages.any((message) => message.hasBoard));
    final user = state.messages.singleWhere((message) => message.hasBoard);
    final board = await tester.runAsync(
      () => api.board(state.remoteSessionId!, user.id!, preview: false),
    );
    expect(board!['blocks'][0]['content'], '2+5=9');
    expect(board['ink']['strokes'], hasLength(1));
    expect(board['mode'], 'reference');
    await _eventually(
        tester, () => find.text('已确认板书 · 题设 / 提问').evaluate().isNotEmpty);
    expect(state.messages.last.role, Role.student);
  }, skip: base == null);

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
        matching: find.byWidgetPredicate(
            (w) => w is RichMessage && w.raw == serverReply.text),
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

  testWidgets('整合入口学生与教师登录、作业和教案保存、小知形象及昵称', (tester) async {
    SharedPreferences.setMockInitialValues({'ai.nickname': '小知'});
    final connection =
        HttpOverrides.runWithHttpOverrides(HttpClient.new, _RealHttp());
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> tapWidget(Finder target,
        {Duration wait = const Duration(milliseconds: 330)}) async {
      await tester.ensureVisible(target);
      await tester.runAsync(() async {
        await tester.tap(target);
        await Future<void>.delayed(wait);
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    Future<void> tap(String label) => tapWidget(find.text(label).first);
    final assignment = find.descendant(
        of: find.byType(AssignmentList), matching: find.text('协方差为零与独立性'));
    await tester
        .pumpWidget(BudongApp(api: TeachingApi(base!, client: connection)));
    await _eventually(tester, () => find.text('登录').evaluate().isNotEmpty);
    await tap('学生');
    await tap('登录');
    await _eventually(tester, () => find.text('授课').evaluate().isNotEmpty);
    expect(find.byType(XiaozhiAvatar), findsWidgets);
    await tap('授课');
    await _eventually(tester, () => assignment.evaluate().isNotEmpty);
    await tapWidget(assignment.first);
    await _eventually(tester, () => find.text('保存教案').evaluate().isNotEmpty);
    await _eventually(
        tester, () => find.byType(TextField).evaluate().isNotEmpty);
    await tester.enterText(
        find.byType(TextField).first, '整合版验收：先解释定义，再验证一个反例。');
    await tester.pump();
    await tap('保存教案');
    await _eventually(tester, () => find.text('已保存').evaluate().isNotEmpty);
    await tap('保存并去讲题');
    await _eventually(tester, () => find.text('智能备课').evaluate().isNotEmpty);
    expect(find.text('基础一般'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(PrepPage),
            matching: find.text('整合版验收：先解释定义，再验证一个反例。')),
        findsOneWidget);
    Navigator.of(tester.element(find.byType(PrepPage))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    Navigator.of(tester.element(find.byType(AssignmentDetailPage))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tap('小知');
    await tap('修改昵称');
    await tester.enterText(find.byType(TextField).last, '知知');
    await tap('就叫这个名字');
    await _eventually(
        tester, () => find.text('给你的 AI 同学起个名字').evaluate().isEmpty);
    expect(find.text('知知'), findsWidgets);
    await tap('退出登录');
    await _eventually(tester, () => find.text('登录').evaluate().isNotEmpty);

    await tap('教师');
    await tap('登录');
    await _eventually(tester, () => find.text('我的作业').evaluate().isNotEmpty);
    await _eventually(tester, () => assignment.evaluate().isNotEmpty);
    await tapWidget(assignment.first);
    await _eventually(tester, () => find.text('学生名单').evaluate().isNotEmpty);
    expect(find.text('完成情况'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: base == null);
}
