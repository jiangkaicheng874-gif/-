import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../interaction/dictation.dart';
import '../interaction/handwriting/board_attachment.dart';
import '../interaction/handwriting/board_draft_store.dart';
import '../interaction/handwriting/board_review.dart';
import '../interaction/handwriting/board_flow.dart';
import '../interaction/handwriting/handwriting_dock.dart';
import '../interaction/handwriting/ink_document.dart';
import '../interaction/mac_dictation.dart';
import '../interaction/rich_message.dart';
import '../interaction/teaching_mascot.dart';
import '../interaction/teaching_reference.dart';
import '../interaction/voice.dart';
import '../models/models.dart';
import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import 'knowledge_panel.dart';
import 'report_page.dart';

class TeachPage extends StatefulWidget {
  const TeachPage({super.key, this.dictation, this.initialBoard});
  final Dictation? dictation;
  final Map? initialBoard;
  @override
  State<TeachPage> createState() => _TeachPageState();
}

class _TeachPageState extends State<TeachPage> with WidgetsBindingObserver {
  static const _shortcuts = {
    '你复述一下': '请用自己的话复述目前听到的讲解。',
    '你自己算算': '你自己算算当前题目。',
    '哪里没听懂': '请说说哪里没听懂。',
    '总结一下': '请总结一下目前的讲解。',
  };

  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _playback = VoicePlayback();
  final _board = InkDocument();
  late final _boardFlow = BoardFlow(_board);
  late final _dictation = widget.dictation ?? Dictation();
  VoiceSettings _voice = const VoiceSettings();
  bool _loaded = false;
  bool _reduceMotion = false;
  bool _thinking = false;
  bool _sideReference = false;
  bool _showShortcuts = false;
  bool _openingMic = false;
  bool _boardOpen = false;
  bool _draftRead = false;
  bool _restoreStarted = false;
  Timer? _draftTimer;
  BoardDraftStore? _draft;
  (int, ConfirmedBoard?)? _lastDraft;
  String? _error;
  ChatMessage? _quote;
  (String, ChatMessage?, Map<String, Object?>?, int?)? _failed;
  (ConfirmedBoard, String, Map<String, Object?>)? _boardShipment;
  String? _voicePrefix;
  Future<Map>? _reference;

  bool get _recording =>
      _dictation.recording || _dictation.starting || _dictation.finalizing;
  bool get _canCompose => !_thinking && !_openingMic && !_recording;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialBoard case final Map ink) {
      _board.restore(ink);
      _boardOpen = true;
    }
    _playback.addListener(_changed);
    _dictation.addListener(_changed);
    _boardFlow.addListener(_queueDraft);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _connectDraft();
    if (_loaded) return;
    _loaded = true;
    final auth = AuthScope.maybeOf(context);
    final user = auth?.user;
    unawaited(_loadSettings(auth == null || user == null
        ? null
        : VoicePreferences(auth.api.baseUrl, user.id)));
  }

  void _connectDraft() {
    if (_restoreStarted) return;
    final state = AppScope.of(context);
    final auth = AuthScope.maybeOf(context);
    final user = auth?.user;
    final session = state.remoteSessionId;
    if (auth == null || user == null || session == null) return;
    _restoreStarted = true;
    _draft = BoardDraftStore(auth.api.baseUrl, user.id, session);
    unawaited(_restoreDraft(_draft!));
  }

  Future<void> _restoreDraft(BoardDraftStore store) async {
    final revision = _board.revision;
    try {
      final saved = await store.read();
      if (!mounted ||
          saved == null ||
          widget.initialBoard != null ||
          revision != _board.revision ||
          _board.strokes.isNotEmpty) return;
      _board.restore(saved['ink'] as Map);
      setState(() => _boardOpen = true);
      final blocks = saved['blocks'];
      if (blocks is List) {
        await _boardFlow.restoreReview(
          blocks.map((item) => BoardBlock.fromJson(item as Map)).toList(),
          saved['as_teaching'] == true,
        );
      }
    } catch (_) {
      // A corrupt or incompatible local draft must not prevent a new lesson.
    } finally {
      if (mounted) {
        _draftRead = true;
        _queueDraft();
      }
    }
  }

  void _queueDraft() {
    if (!_draftRead || _draft == null) return;
    final state = (_board.revision, _boardFlow.current);
    if (_lastDraft == state) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 420), _flushDraft);
  }

  void _flushDraft() {
    _draftTimer?.cancel();
    final store = _draft;
    if (store == null || !_draftRead) return;
    final current = _boardFlow.current;
    final state = (_board.revision, current);
    if (state == _lastDraft) return;
    _lastDraft = state;
    final draft = _board.strokes.isEmpty
        ? null
        : {
            'ink': _board.toJson(),
            if (current != null) ...{
              'blocks':
                  current.review.blocks.map((block) => block.toJson()).toList(),
              'as_teaching': current.review.asTeaching,
            },
          };
    unawaited(store.save(draft).catchError((Object _) {
      if (_lastDraft == state) _lastDraft = null;
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('本机草稿保存失败，请先保留当前讲题页。')),
        );
      }
    }));
  }

  Future<void> _loadSettings(VoicePreferences? preferences) async {
    try {
      final settings = await preferences?.load() ?? const VoiceSettings();
      final prefs = await SharedPreferences.getInstance();
      if (mounted)
        setState(() {
          _voice = settings;
          _reduceMotion = prefs.getBool('teaching.reduceMotion') ?? false;
        });
    } catch (_) {/* Device preferences are optional. */}
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _board.finishGesture();
      _flushDraft();
      if (_dictation.recording) {
        if (_dictation.usingMac) {
          _dictation.cancel();
        } else {
          unawaited(_dictation.finish());
        }
      }
      unawaited(_playback.stop());
    }
  }

  @override
  void dispose() {
    _boardFlow.removeListener(_queueDraft);
    _board.finishGesture();
    _flushDraft();
    WidgetsBinding.instance.removeObserver(this);
    _playback.removeListener(_changed);
    _dictation.removeListener(_changed);
    _playback.dispose();
    _boardFlow.dispose();
    _board.dispose();
    _dictation.dispose();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _record(AppState state) async {
    if (!_canCompose) return;
    setState(() => _openingMic = true);
    _focus.unfocus();
    try {
      await _playback.stop();
      if (!mounted) return;
      final service = state.api;
      final session = state.remoteSessionId;
      final mac = service == null || session == null
          ? null
          : MacDictation(service.transport, session);
      await _dictation.begin((transcript) {
        if (!mounted) return;
        final draft = _input.text.trimRight();
        final previous = _voicePrefix;
        if (previous == null ||
            (previous.isNotEmpty && !draft.startsWith('$previous\n'))) {
          _voicePrefix = draft;
        }
        final combined =
            draft.trim().isEmpty ? transcript : '$draft\n$transcript';
        _input.value = TextEditingValue(
            text: combined,
            selection: TextSelection.collapsed(offset: combined.length));
      }, mac: mac);
    } finally {
      if (mounted) setState(() => _openingMic = false);
    }
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (!_canCompose) return;
    setState(() {
      _thinking = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) {
        setState(() => _thinking = false);
        _scrollToEnd();
      }
    }
  }

  Future<void> _send(AppState state, String raw, ChatMessage? quote,
      {bool fromInput = true,
      Map<String, Object?>? board,
      int? revision}) async {
    final text = raw.trim();
    if ((text.isEmpty && board == null) || !_canCompose) return;
    final previous = state.messages.lastOrNull?.id;
    await _perform(() async {
      try {
        if (state.onlineTeaching) {
          await state.sendRemote(text, quoteId: quote?.id, board: board);
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          if (mounted) state.send(text);
        }
      } catch (_) {
        if (mounted) setState(() => _failed = (text, quote, board, revision));
        rethrow;
      }
      if (!mounted) return;
      setState(() {
        _failed = null;
        if (_sideReference) _reference = _loadReference(state);
        if (fromInput && _input.text.trim() == text) {
          _input.clear();
          _quote = null;
          _voicePrefix = null;
        }
      });
      if (revision != null) {
        _boardFlow.sent(revision);
        _boardShipment = null;
      }
      if (fromInput && _input.text.isEmpty) _dictation.clearDraftNotice();
      final latest = state.messages.lastOrNull;
      if (_voice.autoRead &&
          latest != null &&
          latest.id != previous &&
          latest.speakable) {
        unawaited(_speak(state, latest));
      }
    });
  }

  Future<void> _speak(AppState state, ChatMessage message) async {
    final id = message.id;
    final session = state.remoteSessionId;
    if (_recording || id == null || session == null || !message.speakable)
      return;
    final transport = state.api!.transport;
    final voice = _voice;
    await _playback.play(
        id, () => VoiceApi(transport).reply(session, id, voice),
        cacheKey: (
          transport,
          session,
          id,
          voice.voice,
          voice.rate,
          voice.pitch
        ),
        voice: voice.voice);
  }

  Future<void> _hint(AppState state) => _perform(() async {
        if (state.onlineTeaching) {
          await state.hintRemote();
        } else {
          state.requestHint();
        }
      });

  Future<void> _confirmFinish(AppState state) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('结束本次教学？'),
        content: const Text('结束后可查看本次讲题记录。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('继续讲')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('结束并查看报告')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _perform(() async {
      _focus.unfocus();
      await _playback.stop();
      if (state.onlineTeaching) {
        await state.finishRemote();
      } else {
        state.endSession();
      }
      if (!mounted) return;
      state.selectTab(2);
      Navigator.pushReplacement(
          context, MaterialPageRoute<void>(builder: (_) => const ReportPage()));
    });
  }

  Future<Map> _loadReference(AppState state) {
    final session = state.remoteSessionId;
    return session == null
        ? Future.value({'question': state.point.question})
        : state.api!.reference(session);
  }

  void _showReference(AppState state) {
    final size = MediaQuery.sizeOf(context);
    if (!_boardOpen && size.width >= 850 && size.width > size.height) {
      setState(() {
        _sideReference = !_sideReference;
        if (_sideReference) _reference = _loadReference(state);
      });
      return;
    }
    final future = _loadReference(state);
    showModalBottomSheet<void>(
      context: context,
      requestFocus: false,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SizedBox(
          height: size.height * .62, child: TeachingReference(load: future)),
    );
  }

  void _quizDraft() {
    final prefix = '我来考考你：';
    final current = _input.text;
    final text = current.trim().isEmpty ? prefix : '$current\n$prefix';
    _input.value = TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
    _focus.requestFocus();
  }

  Future<void> _messageMenu(ChatMessage message) async {
    final formula = RichMessage.formulaSource(message.text);
    final code = RichMessage.codeBlocks(message.text);
    await showModalBottomSheet<void>(
      context: context,
      requestFocus: false,
      showDragHandle: true,
      builder: (dialog) => SafeArea(
          child: SingleChildScrollView(
              child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: const Text('复制整条消息'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: message.text));
                Navigator.pop(dialog);
              }),
          if (formula != null)
            ListTile(
                leading: const Icon(Icons.functions),
                title: const Text('复制原始公式'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: formula));
                  Navigator.pop(dialog);
                }),
          for (final (i, snippet) in code.indexed)
            ListTile(
                leading: const Icon(Icons.code),
                title: Text('复制代码块 ${i + 1}'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: snippet));
                  Navigator.pop(dialog);
                }),
          if (message.id != null && _canCompose)
            ListTile(
                leading: const Icon(Icons.reply),
                title: const Text('引用回复'),
                onTap: () {
                  setState(() => _quote = message);
                  Navigator.pop(dialog);
                  _focus.requestFocus();
                }),
        ],
      ))),
    );
  }

  String _summary(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

  Widget _shortcutBar(AppState state) {
    if (!state.onlineTeaching) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextButton.icon(
          onPressed: () => setState(() => _showShortcuts = !_showShortcuts),
          icon: Icon(_showShortcuts ? Icons.expand_less : Icons.expand_more),
          label: const Text('讲题快捷指令')),
      if (_showShortcuts)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            for (final item in _shortcuts.entries)
              Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    label: Text(item.key),
                    onPressed: _canCompose
                        ? () => _send(state, item.value, null, fromInput: false)
                        : null,
                  )),
            ActionChip(
                label: const Text('我来考考你'),
                onPressed: _canCompose ? _quizDraft : null),
            const SizedBox(width: 6),
            ActionChip(
                label: const Text('大老师提示'),
                onPressed: _canCompose ? () => _hint(state) : null),
          ]),
        ),
    ]);
  }

  Widget _recordingPanel() {
    final finishing = _dictation.finalizing;
    final waiting = _dictation.starting || !_dictation.recording;
    final elapsed = _dictation.elapsed.inSeconds;
    final title = finishing
        ? '正在转成文字…'
        : waiting
            ? '正在准备麦克风…'
            : _dictation.full
                ? '录音已满 60 秒'
                : '录音中 · $elapsed 秒';
    final instruction = finishing
        ? '识别完成后，文字会填入下方输入框。'
        : _dictation.usingMac
            ? '讲完后点「完成识别」，由同一局域网的 Mac 转成文字。'
            : '讲完后点「完成识别」，再检查输入框里的文字。';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: AppText.callout),
        Text(instruction, style: AppText.footnote),
        if (_dictation.recording && !_dictation.full)
          LinearProgressIndicator(value: _dictation.level),
        if (_dictation.preview.isNotEmpty && !finishing)
          Text(_dictation.preview,
              maxLines: 2, overflow: TextOverflow.ellipsis),
        Wrap(spacing: 8, children: [
          if (_dictation.recording)
            FilledButton(
                onPressed: _dictation.finish, child: const Text('完成识别')),
          if (_recording)
            TextButton(
                onPressed: _dictation.cancel,
                child: Text(finishing ? '放弃这段' : '取消录音')),
        ]),
      ]),
    );
  }

  void _toggleBoard() {
    if (_boardOpen) _board.finishGesture();
    _focus.unfocus();
    setState(() => _boardOpen = !_boardOpen);
  }

  Future<void> _submitBoard(AppState state) async {
    final board = _boardFlow.current;
    if (board == null || !state.onlineTeaching || !_canCompose) return;
    final text = _input.text.trim();
    final prefix = _voicePrefix;
    final voice = prefix == null
        ? ''
        : prefix.isEmpty
            ? text
            : text.startsWith('$prefix\n')
                ? text.substring(prefix.length + 1)
                : '';
    final previous = _boardShipment;
    final payload = previous != null &&
            identical(previous.$1, board) &&
            previous.$2 == voice
        ? previous.$3
        : _boardFlow.submission(board, voice);
    _boardShipment = (board, voice, payload);
    await _send(state, text, _quote, board: payload, revision: board.revision);
  }

  Future<void> _copyBoard(Map ink) async {
    if (_board.strokes.isNotEmpty) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('用历史板书替换当前草稿？'),
          content: const Text('可以在复制的笔迹上继续编辑。'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('保留当前草稿')),
            FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('复制板书')),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    _board.restore(ink);
    _boardFlow.discardConfirmation();
    _focus.unfocus();
    setState(() => _boardOpen = true);
  }

  Widget _boardActions(BuildContext context, AppState state) =>
      ListenableBuilder(
        listenable: _boardFlow,
        builder: (context, _) {
          final ready = _board.strokes.isNotEmpty && !_boardFlow.busy;
          final api = state.api?.transport;
          final session = state.remoteSessionId;
          return Row(children: [
            if (_boardFlow.current != null)
              TextButton(
                onPressed: ready && _canCompose && session != null
                    ? () => _submitBoard(state)
                    : null,
                child: const Text('发送板书'),
              ),
            TextButton(
              onPressed: ready && api != null && session != null
                  ? () => _boardFlow.openReview(context, api, session)
                  : null,
              child: Text(_boardFlow.busy
                  ? '板书处理中…'
                  : _boardFlow.stale
                      ? '重新识别'
                      : '识别板书'),
            ),
            TextButton(
              onPressed: !ready
                  ? null
                  : () => _boardFlow.openReview(context, api, session,
                      manual: true, edit: _boardFlow.current != null),
              child: Text(_boardFlow.current == null ? '手动转录' : '编辑转录'),
            ),
          ]);
        },
      );

  Widget _composer(AppState state) => ListenableBuilder(
        listenable: _boardFlow,
        builder: (_, __) => _composerContent(state),
      );

  Widget _composerContent(AppState state) {
    final quote = _quote;
    return ColoredBox(
      color: AppColors.card,
      child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _shortcutBar(state),
            if (state.onlineTeaching && _boardFlow.current != null)
              ListTile(
                dense: true,
                leading: const Icon(Icons.draw_outlined),
                title: const Text('当前消息附带已确认板书'),
                trailing: TextButton(
                  onPressed: _thinking ? null : _boardFlow.discardConfirmation,
                  child: const Text('取消附带'),
                ),
              )
            else if (_boardFlow.stale)
              const Text('板书已有变化，请重新识别或手动核对。', style: AppText.footnote),
            if (quote != null)
              ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                leading: const Icon(Icons.reply, size: 18),
                title: Text(_summary(quote.text),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                    tooltip: '取消引用',
                    onPressed: _canCompose
                        ? () => setState(() => _quote = null)
                        : null,
                    icon: const Icon(Icons.close, size: 18)),
              ),
            if (_recording || _openingMic) _recordingPanel(),
            if (_dictation.hasDraft && !_recording)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child:
                    Text('文字已填入下方。可以先修改，确认后点「发送文字」。', style: AppText.footnote),
              ),
            if (_dictation.error != null)
              SelectableText(_dictation.diagnostic, style: AppText.footnote),
            if (_dictation.error case final String error)
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(error, style: AppText.footnote)),
            Padding(
                padding: const EdgeInsets.all(8),
                child:
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (!state.onlineTeaching)
                    IconButton(
                        tooltip: '请大老师提示',
                        onPressed: _canCompose ? () => _hint(state) : null,
                        icon: const Icon(Icons.lightbulb_outline,
                            color: AppColors.orange)),
                  Expanded(
                      child: TextField(
                    key: const Key('teaching-input'),
                    controller: _input,
                    focusNode: _focus,
                    readOnly: !_canCompose,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 4000,
                    textInputAction: TextInputAction.newline,
                    style: AppText.callout,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: AppColors.background,
                      counterText: '',
                      hintText: '给小知讲讲…',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none),
                    ),
                  )),
                  IconButton(
                    tooltip: _boardOpen ? '收起手写输入' : '打开手写板',
                    isSelected: _boardOpen,
                    onPressed: _toggleBoard,
                    icon: const Icon(Icons.draw_outlined),
                    selectedIcon: const Icon(Icons.draw, color: AppColors.blue),
                  ),
                  if (_dictation.isSupported && !_recording && !_openingMic)
                    IconButton(
                        tooltip: '开始录音',
                        onPressed: _canCompose ? () => _record(state) : null,
                        icon: const Icon(Icons.mic_none)),
                  if (!_recording && !_openingMic)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _input,
                        builder: (context, input, child) => FilledButton(
                          key: const Key('teaching-send'),
                          onPressed: !_canCompose
                              ? null
                              : state.onlineTeaching &&
                                      _boardFlow.current != null
                                  ? () => _submitBoard(state)
                                  : input.text.trim().isNotEmpty
                                      ? () => _send(state, input.text, quote)
                                      : null,
                          child: Text(
                              state.onlineTeaching && _boardFlow.current != null
                                  ? '发送板书'
                                  : '发送文字'),
                        ),
                      ),
                    ),
                ])),
          ])),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final name = AiProfileScope.maybeOf(context)?.nickname ?? '小知';
    final messages = state.messages;
    final indexed = {for (final m in messages) m.id: m};
    final failed = _failed;
    final size = MediaQuery.sizeOf(context);
    final showSide = !_boardOpen &&
        _sideReference &&
        size.width >= 850 &&
        size.width > size.height;
    final mood = _recording
        ? TeachingMood.listening
        : _thinking
            ? TeachingMood.thinking
            : _playback.state == PlaybackState.playing
                ? TeachingMood.speaking
                : (_error != null ||
                        _playback.error != null ||
                        _dictation.error != null)
                    ? TeachingMood.failed
                    : TeachingMood.idle;
    return Scaffold(
      appBar: AppBar(
          title: Text(state.remoteTopic ?? '教授 $name',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
                tooltip: '原题与教案',
                onPressed: () => _showReference(state),
                icon: const Icon(Icons.menu_book_outlined)),
            TextButton(
                onPressed: _canCompose ? () => _confirmFinish(state) : null,
                child: const Text('结束')),
          ]),
      body: HandwritingDock(
        document: _board,
        actions: (context) => _boardActions(context, state),
        open: _boardOpen,
        recording: _recording,
        keyboardVisible: MediaQuery.viewInsetsOf(context).bottom > 0,
        onClose: _toggleBoard,
        reference: showSide && _reference != null
            ? TeachingReference(load: _reference!)
            : null,
        chat: Column(children: [
          TeachingMascot(
              mood: mood, nickname: name, reduceMotion: _reduceMotion),
          if (state.onlineTeaching)
            KnowledgePanel(
                load: state.loadKnowledge, messageCount: messages.length),
          Expanded(
              child: Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                        itemCount: messages.length +
                            (failed != null || _thinking ? 1 : 0),
                        itemBuilder: (_, index) {
                          if (index >= messages.length) {
                            if (failed != null && !_thinking)
                              return ListTile(
                                title: Text(
                                    failed.$1.isEmpty ? '手写板书' : failed.$1,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis),
                                subtitle: Text(_error ?? '消息未发送成功，点此重试。'),
                                trailing: const Icon(Icons.refresh),
                                onTap: () => _send(state, failed.$1, failed.$2,
                                    board: failed.$3, revision: failed.$4),
                              );
                            return const Padding(
                                padding: EdgeInsets.all(10),
                                child: Text('小知正在思考…'));
                          }
                          final message = messages[index];
                          return _bubble(
                              state, message, indexed[message.quoteId]);
                        },
                      )))),
          if (_error != null && failed == null)
            Text(_error!, style: AppText.footnote),
          if (_playback.error case final String error)
            Text(error, style: AppText.footnote),
          if (_playback.diagnostic.isNotEmpty)
            SelectableText(_playback.diagnostic, style: AppText.footnote),
          _composer(state),
        ]),
      ),
    );
  }

  Widget _bubble(AppState state, ChatMessage message, ChatMessage? quoted) {
    final user = message.role == Role.user;
    final teacher = message.role == Role.teacher;
    final color = user
        ? AppColors.blue
        : teacher
            ? AppColors.orange.withValues(alpha: .12)
            : AppColors.card;
    final textStyle =
        AppText.callout.copyWith(color: user ? Colors.white : AppColors.label);
    final selected = _playback.selected == message.id;
    final playing = selected && _playback.state == PlaybackState.playing;
    final paused = selected && _playback.state == PlaybackState.paused;
    final loading = selected && _playback.state == PlaybackState.loading;
    return Align(
      key: message.id == null
          ? null
          : ValueKey('teaching-message-${message.id}'),
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
          onLongPress: () => _messageMenu(message),
          child: Container(
            constraints: BoxConstraints(
                maxWidth:
                    MediaQuery.sizeOf(context).width.clamp(0.0, 850.0) * .80),
            margin: const EdgeInsets.symmetric(vertical: 5),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(16)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (teacher) Text('AI 大老师', style: AppText.caption),
                  if (message.quoteId != null)
                    Text(
                        quoted == null
                            ? '引用了先前消息'
                            : '引用 · ${_summary(quoted.text)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyle.copyWith(fontSize: 12)),
                  if (message.hasBoard &&
                      state.api != null &&
                      state.remoteSessionId != null)
                    BoardAttachment(
                      key: ValueKey(message.id),
                      api: state.api!,
                      session: state.remoteSessionId!,
                      message: message.id!,
                      text: message.text,
                      style: textStyle,
                      onCopy: _copyBoard,
                    )
                  else
                    RichMessage(message.text, style: textStyle),
                  if (message.speakable)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: loading
                            ? '正在合成语音'
                            : playing
                                ? '暂停'
                                : paused
                                    ? '继续'
                                    : '播放',
                        onPressed: _recording || loading
                            ? null
                            : playing
                                ? _playback.pause
                                : paused
                                    ? _playback.resume
                                    : () => _speak(state, message),
                        icon: Icon(playing
                            ? Icons.pause_circle_outline
                            : Icons.play_circle_outline),
                      ),
                      if (selected)
                        IconButton(
                            tooltip: '停止',
                            onPressed: _playback.stop,
                            icon: const Icon(Icons.stop_circle_outlined)),
                      if (selected && !loading)
                        IconButton(
                            tooltip: '重新播放',
                            onPressed: _recording
                                ? null
                                : () => _speak(state, message),
                            icon: const Icon(Icons.replay)),
                    ]),
                ]),
          )),
    );
  }
}
