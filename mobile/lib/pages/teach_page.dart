import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../models/models.dart';
import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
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

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
      }
    });
  }

  Future<void> _send(AppState s) async {
    final text = _input.text.trim();
    if (text.isEmpty || _thinking) return;
    _input.clear();
    setState(() => _thinking = true);
    _scrollToEnd();
    // 模拟 AI 同学思考时间；未来替换为后端请求
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    s.send(text);
    setState(() => _thinking = false);
    _scrollToEnd();
  }

  void _hint(AppState s) {
    s.requestHint();
    _scrollToEnd();
  }

  void _finish(AppState s) {
    FocusScope.of(context).unfocus();
    s.endSession();
    s.selectTab(2);
    Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => const ReportPage()));
  }

  Future<void> _confirmFinish(AppState s) async {
    final nickname = AiProfileScope.of(context).nickname;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('结束本次教学？'),
        content: Text(s.allCovered ? '$nickname已经学会了全部要点。' : '还有 ${s.gaps.length} 个要点没讲到，会记入待解决问题。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('继续讲')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('结束并查看报告')),
        ],
      ),
    );
    if (ok == true) _finish(s);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final nickname = AiProfileScope.of(context).nickname;
    final pending = <ChatMessage>[...s.messages];
    return Scaffold(
      appBar: AppBar(
        title: Column(
          children: [
            Text('教授 $nickname'),
            Text('已讲清 ${s.covered.length}/${demoConcepts.length} 个要点', style: AppText.caption),
          ],
        ),
        actions: [TextButton(onPressed: () => _confirmFinish(s), child: const Text('结束', style: TextStyle(fontWeight: FontWeight.w600)))],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                for (final c in demoConcepts)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: s.covered.contains(c.key) ? AppColors.green.withValues(alpha: 0.14) : AppColors.card,
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Row(children: [
                        Icon(s.covered.contains(c.key) ? Icons.check_circle : Icons.radio_button_unchecked, size: 14, color: s.covered.contains(c.key) ? AppColors.green : AppColors.secondary),
                        const SizedBox(width: 4),
                        Text(c.name, style: AppText.caption.copyWith(color: s.covered.contains(c.key) ? AppColors.green : AppColors.secondary)),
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
                      if (i >= pending.length) return _Bubble(role: Role.student, text: '$nickname正在思考…', faded: true);
                      return _Bubble(role: pending[i].role, text: pending[i].text);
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
                  style: FilledButton.styleFrom(backgroundColor: AppColors.green, minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: () => _finish(s),
                  icon: const Icon(Icons.insights),
                  label: const Text('教学完成，查看学习报告'),
                ),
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
                      onPressed: s.allCovered ? null : () => _hint(s),
                      icon: const Icon(Icons.lightbulb_outline, color: AppColors.orange),
                    ),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(20)),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: TextField(
                          controller: _input,
                          minLines: 1,
                          maxLines: 5,
                          style: AppText.callout,
                          textInputAction: TextInputAction.newline,
                          decoration: InputDecoration(border: InputBorder.none, hintText: '给$nickname讲讲…'),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '发送',
                      onPressed: _thinking ? null : () => _send(s),
                      icon: const Icon(Icons.arrow_upward_rounded),
                      style: IconButton.styleFrom(backgroundColor: AppColors.blue, foregroundColor: Colors.white),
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
  const _Bubble({required this.role, required this.text, this.faded = false});

  final Role role;
  final String text;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    if (role == Role.teacher) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.orange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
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
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width.clamp(0.0, 640.0) * 0.78),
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
        child: Text(text, style: AppText.callout.copyWith(color: isUser ? Colors.white : (faded ? AppColors.secondary : AppColors.label))),
      ),
    );
  }
}
