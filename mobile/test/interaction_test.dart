import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:budong_tongxue/interaction/dictation.dart';
import 'package:budong_tongxue/data/teaching_api.dart';
import 'package:budong_tongxue/interaction/rich_message.dart';
import 'package:budong_tongxue/interaction/voice.dart';
import 'package:budong_tongxue/pages/teach_page.dart';
import 'package:budong_tongxue/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _Recognizer extends Fake implements SpeechToText {
  _Recognizer({this.allowed = true});
  final bool allowed;
  late SpeechStatusListener status;
  SpeechResultListener? result;
  SpeechListenOptions? config;
  int starts = 0;

  @override
  Future<bool> initialize(
      {SpeechErrorListener? onError,
      SpeechStatusListener? onStatus,
      debugLogging = false,
      Duration finalTimeout = SpeechToText.defaultFinalTimeout,
      List<SpeechConfigOption>? options}) async {
    status = onStatus!;
    return allowed;
  }

  @override
  Future<List<LocaleName>> locales() async => [LocaleName('zh_CN', '普通话')];

  @override
  Future listen(
      {SpeechResultListener? onResult,
      Duration? listenFor,
      Duration? pauseFor,
      String? localeId,
      SpeechSoundLevelChange? onSoundLevelChange,
      cancelOnError = false,
      partialResults = true,
      onDevice = false,
      ListenMode listenMode = ListenMode.confirmation,
      sampleRate = 0,
      SpeechListenOptions? listenOptions}) async {
    starts++;
    config = listenOptions;
    result = onResult;
    status(SpeechToText.listeningStatus);
    onSoundLevelChange?.call(4);
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> cancel() async {}

  void say(String text) => result!(SpeechRecognitionResult.init(
      [SpeechRecognitionWords(text, null, 0.92)], ResultType.finalResult));
}

class _Audio extends Fake implements AudioPlayer {
  final events = StreamController<PlayerState>.broadcast(sync: true);
  int played = 0;
  @override
  Stream<PlayerState> get onPlayerStateChanged => events.stream;
  @override
  Future<void> play(Source source,
      {double? volume,
      double? balance,
      AudioContext? ctx,
      Duration? position,
      PlayerMode? mode}) async {
    played++;
  }

  @override
  Future<void> pause() async => events.add(PlayerState.paused);
  @override
  Future<void> resume() async => events.add(PlayerState.playing);
  @override
  Future<void> stop() async => events.add(PlayerState.stopped);
  @override
  Future<void> dispose() async => events.close();
}

class _ReferenceApi extends TeachingApi {
  _ReferenceApi() : super('http://test.invalid');
  @override
  Future<void> savePlan(int assignment, String content) async {}
  @override
  Future<int> start(int assignment, String basis) async => 10;
  @override
  Future<List> history(int session) async => [
        {'id': 1, 'role': 'student', 'text': '先看题目。'},
      ];
  @override
  Future<Map> reference(int session) async => {
        'question': '怎样计算循环队列指针？',
        'requirements': '使用取模运算',
        'lesson_plan': '先演算指针',
        'goals': ['写出下一格的位置'],
      };
}

void main() {
  testWidgets('模拟中文识别分段续接、实时草稿、编辑确认才发送', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final recognizer = _Recognizer();
    final dictation = Dictation(speech: recognizer, supported: true);
    final state = AppState()..startSession();
    addTearDown(state.dispose);
    await tester.pumpWidget(AppScope(
        state: state,
        child: MaterialApp(home: TeachPage(dictation: dictation))));
    await tester.tap(find.byTooltip('开始录音'));
    await tester.pump();
    expect(recognizer.config!.localeId, 'zh_CN');
    expect(recognizer.config!.contextualPhrases, contains('协方差'));
    expect(find.textContaining('正在听'), findsOneWidget);
    recognizer.say('第一段中文讲解');
    recognizer.status(SpeechToText.doneStatus);
    await tester.pump(const Duration(milliseconds: 400));
    expect(recognizer.starts, 2);
    recognizer.say('第二段协方差');
    await tester.pump();
    expect(find.textContaining('第二段协方差'), findsOneWidget);
    await tester.tap(find.byTooltip('结束录音'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    final input = find.byKey(const Key('teaching-input'));
    expect(tester.widget<TextField>(input).controller!.text, '第一段中文讲解 第二段协方差');
    expect(state.messages.where((msg) => msg.role.name == 'user'), isEmpty);
    await tester.enterText(input, '手动更正后的协方差讲解');
    await tester.tap(find.byKey(const Key('teaching-send')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(
        state.messages.any((message) => message.text == '手动更正后的协方差讲解'), isTrue);
    await tester.tap(find.byTooltip('开始录音'));
    await tester.pump();
    await tester.tap(find.text('取消录音'));
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
  });

  test('模拟麦克风未授权时不给出提交内容', () async {
    final recognizer = _Recognizer(allowed: false);
    final dictation = Dictation(speech: recognizer, supported: true);
    addTearDown(dictation.dispose);
    await dictation.begin((_) => fail('禁止自动发送内容'));
    expect(dictation.error, contains('不可用'));
    expect(dictation.recording, isFalse);
    expect(recognizer.starts, 0);
  });

  test('音色速率音调和自动朗读按地址、账号及角色保存', () async {
    SharedPreferences.setMockInitialValues({});
    final first = VoicePreferences('http://one/api/v1', 1);
    await first.save(const VoiceSettings(
        voice: 'zh-CN-YunxiNeural', rate: 15, pitch: -20, autoRead: true));
    final saved = await VoicePreferences('http://one/api/v1', 1).load();
    expect(saved.request,
        {'voice': 'zh-CN-YunxiNeural', 'rate': 15, 'pitch': -20});
    expect(saved.autoRead, isTrue);
    for (final store in [
      VoicePreferences('http://one/api/v1', 2),
      VoicePreferences('http://two/api/v1', 1),
      VoicePreferences('http://one/api/v1', 1, speaker: 'teacher')
    ]) {
      expect((await store.load()).autoRead, isFalse);
    }
  });

  test('模拟播放器暂停继续、重播、打断加载和失败回退', () async {
    final fake = _Audio();
    final audio = VoicePlayback(createPlayer: () => fake);
    addTearDown(audio.dispose);
    Future<Uint8List> bytes() async => Uint8List.fromList([1, 2, 3]);
    await audio.play(1, bytes);
    expect(audio.state, PlaybackState.playing);
    await audio.pause();
    expect(audio.state, PlaybackState.paused);
    await audio.resume();
    expect(audio.state, PlaybackState.playing);
    await audio.play(1, bytes);
    expect(fake.played, 2);
    final pending = Completer<Uint8List>();
    final request = audio.play(2, () => pending.future);
    expect(audio.state, PlaybackState.loading);
    await audio.stop();
    pending.complete(await bytes());
    await request;
    expect(fake.played, 2);
    expect(audio.state, PlaybackState.idle);
    await audio.play(3, () => Future.error(StateError('provider failure')));
    expect(audio.state, PlaybackState.failed);
  });

  testWidgets('富文本渲染表格、数学、代码并保留原始消息', (tester) async {
    const text = r'''
### **例题**
费用 \$20 和 \$30。
- 先列式 \(E[X^2]\)

$$\frac{1}{2}+\sqrt{x}$$

\[\sum_{i=0}^{n} i + \int_0^1 x dx\]

$$\begin{pmatrix}1&2\\3&4\end{pmatrix}$$

|项|值|
|---|---|
|A|1|

```python
print("answer")
```
''';
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: RichMessage(text, style: TextStyle(fontSize: 14))))));
    await tester.pumpAndSettle();
    expect(find.byType(Math), findsNWidgets(4));
    expect(
        tester
            .widgetList<Math>(find.byType(Math))
            .every((item) => item.parseError == null),
        isTrue);
    expect(find.byType(Table), findsOneWidget);
    expect(find.byTooltip('复制代码'), findsOneWidget);
    expect(RichMessage.codeBlocks(text), ['print("answer")']);
    expect(RichMessage.formulaSource(text), contains(r'\frac{1}{2}'));
    expect(RichMessage.formulaSource(r'普通金额 $20 和 $30'), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机与平板参考资料保留输入，考考你填入但不发送', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.reset);
    final state = AppState(api: _ReferenceApi());
    addTearDown(state.dispose);
    await state.startRemoteSession('先演算指针', assignmentId: 8);
    await tester.pumpWidget(
        AppScope(state: state, child: const MaterialApp(home: TeachPage())));
    final input = find.byKey(const Key('teaching-input'));
    await tester.enterText(input, '未发送的讲解');
    await tester.tap(find.byTooltip('原题与教案'));
    await tester.pumpAndSettle();
    expect(find.text('先演算指针'), findsOneWidget);
    Navigator.of(tester.element(find.text('先演算指针'))).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '未发送的讲解');
    tester.view.physicalSize = const Size(1300, 800);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('原题与教案'));
    await tester.pumpAndSettle();
    expect(find.text('使用取模运算'), findsOneWidget);
    await tester.tap(find.text('我来考考你'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '未发送的讲解\n我来考考你：');
    expect(state.messages.length, 1);
    expect(tester.takeException(), isNull);
  });
}
