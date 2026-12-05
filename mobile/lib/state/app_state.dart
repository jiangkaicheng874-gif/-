import 'dart:math';

import 'package:flutter/widgets.dart';

import '../data/mock_data.dart';
import '../data/teaching_api.dart';
import '../models/models.dart';

/// 全局状态：AI 同学的连续知识状态 + 当前教学会话。
/// 未来可将规则引擎替换为后端 / 大模型接口。
class AppState extends ChangeNotifier {
  AppState({this.api, this.ownsApi = true});

  final bool ownsApi;

  final TeachingApi? api;
  bool get onlineTeaching => api != null;
  String? evaluationText;
  bool _disposed = false;
  int? _remoteSession;
  int? get remoteSessionId => _remoteSession;
  String? remoteTopic;
  DateTime? _localStarted;
  int lastSessionMinutes = 0;
  int get sessionElapsedMinutes => _localStarted == null
      ? 0
      : DateTime.now().difference(_localStarted!).inMinutes;
  (String, String, String, String, String)? _pendingPractice;
  (String, int?, Map<String, Object?>?, String)? _pendingTurn;
  String? _pendingHint;

  String _requestId() {
    final random = Random.secure();
    return List.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  void _mergeRemote(List rows, {bool replace = false}) {
    final incoming = rows
        .map((row) => ChatMessage(
              Role.values.byName(row['role'] as String),
              row['text'] as String,
              id: row['id'] as int,
              quoteId: row['quote_message_id'] as int?,
              speakable: row['speakable'] == 1,
              hasBoard: row['has_board'] == 1,
            ))
        .toList();
    if (replace) messages.clear();
    final existing = {for (final message in messages) message.id};
    messages.addAll(incoming.where((message) => existing.add(message.id)));
    hintsUsed =
        messages.where((message) => message.role == Role.teacher).length;
    if (!_disposed) notifyListeners();
  }

  Future<void> startRemoteSession(String outline,
      {int? assignmentId, String? topic, bool saveOutline = true}) async {
    final service = api!;
    final assignment = assignmentId ?? await service.assignmentFor(point.id);
    if (saveOutline) await service.savePlan(assignment, outline);
    final session = await service.start(assignment, basis.name);
    await _resumeRemote(session, topic ?? point.title);
  }

  Future<void> startPractice(String topic, String requirements,
      {String outline = ''}) async {
    final selected = basis.name;
    if (_pendingPractice
        case (
          final String oldTopic,
          final String oldRequirements,
          final String oldBasis,
          final String oldOutline,
          _
        )
        when (oldTopic, oldRequirements, oldBasis, oldOutline) !=
            (topic, requirements, selected, outline)) {
      _pendingPractice = null;
    }
    _pendingPractice ??= (topic, requirements, selected, outline, _requestId());
    final session = await api!.startPractice(
        topic, requirements, selected, _pendingPractice!.$5,
        outline: outline);
    await _resumeRemote(session, topic);
    _pendingPractice = null;
  }

  Future<Map?> loadKnowledge({bool initialize = false}) =>
      api!.knowledge(_remoteSession!, initialize: initialize);

  Future<void> openSavedSession(Map<String, dynamic> session) async =>
      _resumeRemote(session['id'] as int, session['title'] as String,
          completed: session['status'] == 'completed');

  Future<void> _resumeRemote(int session, String topic,
      {bool completed = false}) async {
    final history = await api!.history(session);
    remoteTopic = topic;
    if (_remoteSession != session) {
      _pendingTurn = null;
      _pendingHint = null;
    }
    _remoteSession = session;
    evaluationText = null;
    sessionActive = !completed;
    _mergeRemote(history, replace: true);
  }

  Future<void> sendRemote(String text,
      {int? quoteId, Map<String, Object?>? board}) async {
    final service = api!;
    final session = _remoteSession!;
    if (_pendingTurn?.$1 != text ||
        _pendingTurn?.$2 != quoteId ||
        _pendingTurn?.$3 != board) {
      _pendingTurn = (text, quoteId, board, _requestId());
    }
    try {
      final id = _pendingTurn!.$4;
      final results = board != null
          ? await service.sendBoard(session, id, text, quoteId, board)
          : quoteId == null
              ? await service.send(session, id, text)
              : await service.sendQuoted(session, id, text, quoteId);
      if (_remoteSession != session || _disposed) return;
      _mergeRemote(results);
      _pendingTurn = null;
    } on TeachingApiError catch (error) {
      if (error.code == 'session_changed') {
        _mergeRemote(await service.history(session), replace: true);
      }
      rethrow;
    }
  }

  Future<void> hintRemote() async {
    _pendingHint ??= _requestId();
    _mergeRemote([await api!.hint(_remoteSession!, _pendingHint!)]);
    _pendingHint = null;
  }

  Future<void> finishRemote() async {
    await api!.finish(_remoteSession!);
    sessionActive = false;
    if (!_disposed) notifyListeners();
  }

  Future<void> fetchRemoteEvaluation() async {
    evaluationText = await api!.evaluation(_remoteSession!);
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (ownsApi) api?.close();
    super.dispose();
  }

  final KnowledgePoint point = demoPoint;
  final String studentName = '小知';

  Basis basis = Basis.normal;

  /// 底部标签栏当前选中项：0 首页 / 1 授课 / 2 报告 / 3 小知
  int tab = 0;

  void selectTab(int i) {
    tab = i;
    notifyListeners();
  }

  // ---- AI 同学：跨会话保留 ----
  int exp = 35;
  final Map<String, double> mastery = {
    for (final c in demoConcepts) c.key: 0.1
  };
  final List<String> openQuestions = ['为什么要除以 n−1 求样本方差？'];
  final List<TeachingRecord> history = [
    const TeachingRecord(
        title: '期望与方差', date: '11月20日', covered: 3, total: 4, hintsUsed: 1),
  ];
  int? lastExamScore;

  // ---- 当前会话 ----
  final List<ChatMessage> messages = [];
  final Set<String> covered = {};
  int hintLevel = 0;
  int hintsUsed = 0;
  bool sessionActive = false;
  bool studentTyping = false;
  int? userTestScore;
  final List<String> flaggedMisconceptions = [];

  int get level => exp ~/ 100 + 1;
  double get levelProgress => (exp % 100) / 100;
  double get averageMastery =>
      mastery.values.fold(0.0, (a, b) => a + b) / mastery.length;
  bool get allCovered => covered.length == demoConcepts.length;

  String get studentStatus {
    final m = averageMastery;
    if (m < 0.3) return '刚入门，满脑子问号';
    if (m < 0.6) return '开始有点头绪了';
    if (m < 0.85) return '已经能举一反三';
    return '融会贯通';
  }

  Concept? get nextConcept {
    for (final c in demoConcepts) {
      if (!covered.contains(c.key)) return c;
    }
    return null;
  }

  void setBasis(Basis b) {
    basis = b;
    notifyListeners();
  }

  void startSession() {
    _localStarted = DateTime.now();
    messages.clear();
    covered.clear();
    flaggedMisconceptions.clear();
    hintLevel = 0;
    hintsUsed = 0;
    userTestScore = null;
    sessionActive = true;
    messages.add(ChatMessage(
        Role.student, '老师好！今天想听你讲：${point.question} 我先听你讲，不懂的我会问你哦。'));
    notifyListeners();
  }

  /// Mock 规则引擎：根据用户真实输入判断覆盖的概念、误区与表达质量
  void send(String raw) {
    final text = raw.trim();
    if (text.isEmpty || !sessionActive) return;
    messages.add(ChatMessage(Role.user, text));
    hintLevel = 0;
    final lower = text.toLowerCase();

    final misconception = lower.contains('为零就') &&
        lower.contains('独立') &&
        !RegExp('不一定|不代表|不能|不等于|不是').hasMatch(lower);
    if (misconception) {
      if (!flaggedMisconceptions.contains(point.misconceptions.first)) {
        flaggedMisconceptions.add(point.misconceptions.first);
      }
      messages.add(ChatMessage(
          Role.student, '咦？可是题目问的是“不一定独立”呀，你这样说我有点糊涂了……能解释一下为什么吗？'));
      notifyListeners();
      return;
    }

    if (text.length < 12) {
      messages.add(ChatMessage(Role.student, '我没太听懂，能再展开讲讲吗？最好举个例子。'));
      notifyListeners();
      return;
    }

    final found = demoConcepts
        .where(
            (c) => !covered.contains(c.key) && c.keywords.any(lower.contains))
        .toList();
    for (final c in found) {
      covered.add(c.key);
      mastery[c.key] = (mastery[c.key]! + 0.25).clamp(0.0, 1.0);
      exp += 8;
    }

    if (allCovered) {
      messages.add(ChatMessage(
          Role.student, '我好像全明白了！协方差为零只说明没有线性相关，独立要求整个分布可分解。你可以结束教学查看报告了。'));
    } else if (found.isNotEmpty) {
      messages.add(ChatMessage(
          Role.student, '${found.first.ack} ${nextConcept!.followUp}'));
    } else {
      messages.add(ChatMessage(
          Role.student, '你讲的我记下了，不过我还是有点困惑：${nextConcept!.followUp}'));
    }
    notifyListeners();
  }

  /// 大老师分层提示：1 方向 → 2 关键点 → 3 参考讲法
  void requestHint() {
    final c = nextConcept;
    if (c == null || !sessionActive) return;
    if (hintLevel < 3) hintLevel++;
    hintsUsed++;
    final tag = ['方向提示', '关键提示', '参考讲法'][hintLevel - 1];
    messages.add(ChatMessage(Role.teacher, '【$tag】${c.hints[hintLevel - 1]}'));
    notifyListeners();
  }

  void endSession() {
    lastSessionMinutes = sessionElapsedMinutes;
    if (!sessionActive) return;
    sessionActive = false;
    for (final c in demoConcepts) {
      if (!covered.contains(c.key)) {
        final q = c.followUp;
        if (!openQuestions.contains(q)) openQuestions.add(q);
      } else {
        openQuestions.remove(c.followUp);
      }
    }
    history.insert(
      0,
      TeachingRecord(
        title: point.title,
        date: '今天',
        covered: covered.length,
        total: demoConcepts.length,
        hintsUsed: hintsUsed,
      ),
    );
    notifyListeners();
  }

  List<Concept> get gaps =>
      demoConcepts.where((c) => !covered.contains(c.key)).toList();

  void submitUserTest(int score) {
    userTestScore = score;
    notifyListeners();
  }

  /// 虚拟考试：成绩由 AI 同学当前的模拟知识状态决定
  int takeExam() {
    final score = (averageMastery * 100).round().clamp(0, 100);
    lastExamScore = score;
    notifyListeners();
    return score;
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  }
}
