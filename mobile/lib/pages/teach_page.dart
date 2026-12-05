import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../state/ai_profile_state.dart';
import '../theme/app_theme.dart';
import 'knowledge_panel.dart';
import 'report_page.dart';

class TeachPage extends StatefulWidget {
  const TeachPage({super.key});

  @override
  State<TeachPage> createState() => _TeachPageState();
}

class _TeachPageState extends State<TeachPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _thinking = false;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic);
      }
    });
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_thinking) return;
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

  Future<void> _send(AppState s) async {
    final text = _input.text.trim();
    if (text.isEmpty || _thinking) return;
    await _perform(() async {
      if (s.onlineTeaching) {
        await s.sendRemote(text);
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        if (mounted) s.send(text);
      }
      if (mounted && _input.text.trim() == text) _input.clear();
    });
  }

  Future<void> _hint(AppState s) => _perform(() async {
        if (s.onlineTeaching) {
          await s.hintRemote();
        } else {
          s.requestHint();
        }
      });

  Future<void> _finish(AppState s) => _perform(() async {
        FocusScope.of(context).unfocus();
        if (s.onlineTeaching) {
          await s.finishRemote();
        } else {
          s.endSession();
        }
        if (!mounted) return;
        s.selectTab(2);
        Navigator.pushReplacement(context,
            MaterialPageRoute<void>(builder: (_) => const ReportPage()));
      });

  Future<void> _confirmFinish(AppState s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('结束本次教学？'),
        content: Text(s.onlineTeaching
            ? '讲解会保存在服务器，可查看本次讲题记录。'
            : s.allCovered
                ? '小知已经学会了全部要点。'
                : '还有 ${s.gaps.length} 个要点没讲到，会记入待解决问题。'),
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
    if (ok == true) _finish(s);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final nickname = AiProfileScope.maybeOf(context)?.nickname ?? '小知';
    final pending = <ChatMessage>[...s.messages];
    return Scaffold(
      appBar: AppBar(
        title: Column(
          children: [
            Text(s.remoteTopic ?? '教授 $nickname',
                maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              s.onlineTeaching
                  ? '在线讲题 · 已提交 ${s.messages.where((message) => message.role == Role.user).length} 轮'
                  : '已讲清 ${s.covered.length}/${demoConcepts.length} 个要点',
              style: AppText.caption,
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: _thinking ? null : () => _confirmFinish(s),
              child: const Text('结束',
                  style: TextStyle(fontWeight: FontWeight.w600)))
        ],
        bottom: s.onlineTeaching
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(44),
                child: SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    children: [
                      for (final c in demoConcepts)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: s.covered.contains(c.key)
                                  ? AppColors.green.withValues(alpha: 0.14)
                                  : AppColors.card,
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Row(children: [
                              Icon(
                                  s.covered.contains(c.key)
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  size: 14,
                                  color: s.covered.contains(c.key)
                                      ? AppColors.green
                                      : AppColors.secondary),
                              const SizedBox(width: 4),
                              Text(c.name,
                                  style: AppText.caption.copyWith(
                                      color: s.covered.contains(c.key)
                                          ? AppColors.green
                                          : AppColors.secondary)),
                            ]),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
      ),
      body: Column(
        children: [
          if (s.onlineTeaching)
            KnowledgePanel(load: s.loadKnowledge, messageCount: pending.length),
          Expanded(
            child: GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    itemCount: pending.length + (_thinking ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (i >= pending.length)
                        return const _Bubble(
                            role: Role.student, text: '小知正在思考…', faded: true);
                      final message = pending[i];
                      return _Bubble(
                        key: message.id == null
                            ? null
                            : ValueKey('teaching-message-${message.id}'),
                        role: message.role,
                        text: message.text,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          if (s.allCovered)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.green,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14))),
                  onPressed: () => _finish(s),
                  icon: const Icon(Icons.insights),
                  label: const Text('教学完成，查看学习报告'),
                ),
              ),
            ),
          if (_error case final String error)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(error,
                    style: AppText.callout.copyWith(color: AppColors.red)),
              ),
            ),
          Container(
            color: AppColors.card,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: '请大老师提示',
                      onPressed:
                          _thinking || s.allCovered ? null : () => _hint(s),
                      icon: const Icon(Icons.lightbulb_outline,
                          color: AppColors.orange),
                    ),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(20)),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: TextField(
                          key: const Key('teaching-input'),
                          controller: _input,
                          readOnly: _thinking,
                          minLines: 1,
                          maxLines: 5,
                          style: AppText.callout,
                          textInputAction: TextInputAction.newline,
                          decoration: const InputDecoration(
                              border: InputBorder.none, hintText: '给小知讲讲…'),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('teaching-send'),
                      tooltip: '发送',
                      onPressed: _thinking ? null : () => _send(s),
                      icon: const Icon(Icons.arrow_upward_rounded),
                      style: IconButton.styleFrom(
                          backgroundColor: AppColors.blue,
                          foregroundColor: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(
      {super.key, required this.role, required this.text, this.faded = false});

  final Role role;
  final String text;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    if (role == Role.teacher) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: AppColors.orange.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.lightbulb, color: AppColors.orange, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text('AI 大老师  $text', style: AppText.callout)),
        ]),
      );
    }
    final isUser = role == Role.user;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
            maxWidth:
                MediaQuery.sizeOf(context).width.clamp(0.0, 640.0) * 0.78),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isUser ? AppColors.blue : AppColors.card,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isUser ? 18 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 18),
          ),
        ),
        child: Text(text,
            style: AppText.callout.copyWith(
                color: isUser
                    ? Colors.white
                    : (faded ? AppColors.secondary : AppColors.label))),
      ),
    );
  }
}
