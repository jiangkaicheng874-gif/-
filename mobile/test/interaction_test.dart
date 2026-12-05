import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:budong_tongxue/interaction/dictation.dart';
import 'package:budong_tongxue/interaction/mac_dictation.dart';
import 'package:budong_tongxue/data/api_client.dart';
import 'package:budong_tongxue/data/teaching_api.dart';
import 'package:budong_tongxue/interaction/rich_message.dart';
import 'package:budong_tongxue/interaction/voice.dart';
import 'package:budong_tongxue/pages/teach_page.dart';
import 'package:budong_tongxue/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  Future<bool> get hasPermission async => allowed;

  @override
  Future<List<LocaleName>> locales() async =>
      throw StateError('Vendor did not report languages');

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
  final positions = StreamController<Duration>.broadcast(sync: true);
  final audioEvents = StreamController<AudioEvent>.broadcast(sync: true);
  int played = 0;
  @override
  Stream<AudioEvent> get eventStream => audioEvents.stream;
  @override
  Stream<Duration> get onPositionChanged => positions.stream;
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
    positions.add(const Duration(milliseconds: 100));
  }

  @override
  Future<void> pause() async => events.add(PlayerState.paused);
  @override
  Future<void> resume() async => events.add(PlayerState.playing);
  @override
  Future<void> stop() async => events.add(PlayerState.stopped);
  @override
  Future<void> dispose() async {
    await Future.wait([events.close(), positions.close(), audioEvents.close()]);
  }
}

class _DraftTransport extends ApiClient {
  _DraftTransport() : super(baseUrl: 'http://localhost');
  int uploads = 0;
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    expectSync(path, '/sessions/7/dictation');
    return {'available': true};
  }

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    expectSync(path, '/sessions/7/dictation');
    expectSync(body, isA<Uint8List>());
    uploads++;
    return {'text': '协方差的解释'};
  }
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
    expect(recognizer.config!.localeId, 'zh-CN');
    expect(recognizer.config!.contextualPhrases, contains('协方差'));
    expect(find.textContaining('正在听'), findsOneWidget);
    recognizer.say('第一段中文讲解');
    recognizer.status(SpeechToText.doneStatus);
    await tester.pump(const Duration(milliseconds: 400));
    expect(recognizer.starts, 2);
    recognizer.say('第二段协方差');
    await tester.pump();
    expect(find.textContaining('第二段协方差'), findsOneWidget);
    expect(find.byKey(const Key('teaching-send')), findsNothing);
    await tester.tap(find.text('完成识别'));
    await tester.pump();
    expect(find.text('正在转成文字…'), findsOneWidget);
    expect(find.byKey(const Key('teaching-send')), findsNothing);
    await tester.pump(const Duration(milliseconds: 1300));
    final input = find.byKey(const Key('teaching-input'));
    expect(tester.widget<TextField>(input).controller!.text, '第一段中文讲解 第二段协方差');
    expect(find.textContaining('文字已填入下方'), findsOneWidget);
    expect(find.text('发送文字'), findsOneWidget);
    expect(state.messages.where((msg) => msg.role.name == 'user'), isEmpty);
    await tester.enterText(input, '手动更正后的协方差讲解');
    await tester.pump();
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

  testWidgets('Mac 音频仅在完成识别时上传并返回可编辑草稿', (tester) async {
    const channel = MethodChannel('budong/teaching_recording');
    final methods = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        methods.add(call.method);
        if (call.method == 'finish') return Uint8List(100);
        return null;
      },
    );
    final transport = _DraftTransport();
    final fakeSpeech = _Recognizer();
    final dictation = Dictation(speech: fakeSpeech, supported: true);
    addTearDown(transport.close);
    addTearDown(dictation.dispose);
    final drafts = <String>[];
    final mac = MacDictation(transport, 7);
    final first = dictation.begin(drafts.add, mac: mac);
    await tester.pump();
    await first;
    expect(dictation.usingMac, isTrue);
    expect(fakeSpeech.starts, 0);
    expect(transport.uploads, 0);
    dictation.cancel();
    await tester.pump();
    expect(methods, ['start', 'cancel']);
    expect(transport.uploads, 0);
    expect(drafts, isEmpty);
    final second = dictation.begin(drafts.add, mac: mac);
    await tester.pump();
    await second;
    final finish = dictation.finish();
    await tester.pump();
    await finish;
    expect(methods, ['start', 'cancel', 'start', 'finish']);
    expect(transport.uploads, 1,
        reason: '${dictation.error} · ${dictation.diagnostic}');
    expect(drafts, ['协方差的解释']);
    expect(dictation.hasDraft, isTrue);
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
    final players = <_Audio>[];
    final audio = VoicePlayback(createPlayer: () {
      final player = _Audio();
      players.add(player);
      return player;
    });
    addTearDown(audio.dispose);
    var downloads = 0;
    Future<SpeechAudio> bytes() async {
      downloads++;
      return SpeechAudio(Uint8List(100)..setAll(0, [0x49, 0x44, 0x33]),
          cache: 'miss', serverMs: '41');
    }

    await audio.play(1, bytes);
    expect(audio.state, PlaybackState.playing);
    expect(audio.diagnostic, contains('服务端 41ms'));
    await audio.pause();
    expect(audio.state, PlaybackState.paused);
    await audio.resume();
    expect(audio.state, PlaybackState.playing);
    await audio.play(1, bytes);
    expect(downloads, 1);
    expect(audio.diagnostic, contains('平板缓存'));
    expect(players.length, 2);
    final pending = Completer<SpeechAudio>();
    final request = audio.play(2, () => pending.future);
    expect(audio.state, PlaybackState.loading);
    await audio.stop();
    pending.complete(await bytes());
    await request;
    expect(players.length, 2);
    expect(audio.state, PlaybackState.idle);
    await audio.play(
        3,
        () => Future.error(
            const ApiException(502, 'speech_upstream_failed', '微软合成失败')));
    expect(audio.state, PlaybackState.failed);
    expect(audio.diagnostic, contains('502/speech_upstream_failed'));
    await audio.testOutput();
    expect(audio.state, PlaybackState.playing);
    players.last.audioEvents.addError(StateError('native media error'));
    expect(audio.state, PlaybackState.failed);
    expect(audio.diagnostic, contains('播放器错误'));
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

  testWidgets('实际模型公式格式、早期纯文本等式及代码展示', (tester) async {
    const text = r'''
按同一规则，每个概率是 $\frac13$：

$$
E[X]=2\times \frac13+4\times \frac13+6\times \frac13=\frac{2+4+6}{3}=4.
$$

Cov(X,Y) = E[XY] - E[X]E[Y]
双反斜杠形式：\\(x^2\\)。

```python
def find(a, target):
    for i, x in enumerate(a):
        if x == target:
            return i
    return -1
```
''';
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: RichMessage(text, style: TextStyle(fontSize: 16))))));
    await tester.pumpAndSettle();
    expect(find.byType(Math), findsNWidgets(4));
    final errors = tester
        .widgetList<Math>(find.byType(Math))
        .map((item) => item.parseError?.message)
        .nonNulls;
    expect(errors, isEmpty);
    final code = find.byType(CodePanel);
    expect(code, findsOneWidget);
    expect(find.text('python'), findsOneWidget);
    final highlighted = tester
        .widgetList<Text>(
            find.descendant(of: code, matching: find.byType(Text)))
        .where((item) => item.textSpan != null);
    expect(highlighted.single.textSpan!.toPlainText(), contains('return -1'));
    bool hasKeywordStyle(InlineSpan span) =>
        span.style?.color == const Color(0xffb251ad) ||
        (span is TextSpan && (span.children ?? []).any(hasKeywordStyle));
    expect(hasKeywordStyle(highlighted.single.textSpan!), isTrue);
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
    expect(find.text('我来考考你'), findsNothing);
    await tester.tap(find.text('讲题快捷指令'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我来考考你'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '未发送的讲解\n我来考考你：');
    expect(state.messages.length, 1);
    expect(tester.takeException(), isNull);
  });
}
