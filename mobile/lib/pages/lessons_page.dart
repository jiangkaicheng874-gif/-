import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'prep_page.dart';
import 'teach_page.dart';

/// 进入演示知识点：有进行中的会话则直接继续，否则先备课
void openLesson(BuildContext context) {
  final active = AppScope.of(context).sessionActive;
  Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => active ? const TeachPage() : const PrepPage()));
}

const _upcoming = [
  ('中心极限定理', '概率论'),
  ('条件期望', '概率论'),
  ('极大似然估计', '数理统计'),
  ('假设检验的两类错误', '数理统计'),
];

class LessonsPage extends StatelessWidget {
  const LessonsPage({super.key});

  Future<void> _assignments(BuildContext context, AppState state) async {
    final api = state.api!;
    try {
      if (!api.isSignedIn) {
        final credentials = await teachingCredentials(context);
        if (credentials == null || !context.mounted) return;
        await api.signIn(credentials.$1, credentials.$2);
      }
      final assignments = await api.assignments();
      if (!context.mounted) return;
      final selected = await showDialog<Map>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('教师作业'),
          children: [
            if (assignments.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(16), child: Text('暂未收到教师作业。')),
            for (final assignment in assignments.cast<Map>())
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, assignment),
                child: Text(assignment['title'] as String),
              ),
          ],
        ),
      );
      if (selected == null || !context.mounted) return;
      Navigator.push(
          context,
          MaterialPageRoute<void>(
              builder: (_) => PrepPage(assignment: selected)));
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);

    final flowCard = const SoftCard(
      padding: EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      child: Row(children: [
        Expanded(
            child: _Step(
                icon: CupertinoIcons.doc_text_fill,
                color: AppColors.teal,
                label: '智能备课')),
        Icon(CupertinoIcons.chevron_forward,
            size: 14, color: AppColors.separator),
        Expanded(
            child: _Step(
                icon: CupertinoIcons.mic_fill,
                color: AppColors.blue,
                label: '讲给小知')),
        Icon(CupertinoIcons.chevron_forward,
            size: 14, color: AppColors.separator),
        Expanded(
            child: _Step(
                icon: CupertinoIcons.chart_bar_alt_fill,
                color: AppColors.green,
                label: '学习报告')),
      ]),
    );

    final activeBlock = s.sessionActive
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SectionHeader('进行中'),
            SoftCard(
              onTap: () => openLesson(context),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                              color: AppColors.green, shape: BoxShape.circle)),
                      const SizedBox(width: 8),
                      Text('正在教授 ${s.remoteTopic ?? s.point.title}',
                          style: AppText.headline),
                    ]),
                    if (!s.onlineTeaching) ...[
                      const SizedBox(height: 12),
                      SoftProgress(
                          value: s.covered.length / demoConcepts.length,
                          color: AppColors.green),
                      const SizedBox(height: 8),
                      Text(
                          '已讲清 ${s.covered.length}/${demoConcepts.length} 个要点 · 点按继续',
                          style: AppText.footnote),
                    ],
                  ]),
            ),
          ])
        : const SizedBox.shrink();

    final listHeader = const SectionHeader('概率论与数理统计');
    final listGroup = InsetGroup(children: [
      GroupRow(
        leading:
            const IconTile(CupertinoIcons.function, color: AppColors.purple),
        title: s.point.title,
        subtitle: s.point.question,
        trailing: Pill(s.sessionActive ? '继续' : '可教学',
            color: s.sessionActive ? AppColors.green : AppColors.blue),
        onTap: () => openLesson(context),
      ),
      for (final (title, subject) in _upcoming)
        GroupRow(
          leading: const IconTile(CupertinoIcons.lock_fill,
              color: AppColors.secondary),
          title: title,
          subtitle: '$subject · 即将开放',
          enabled: false,
        ),
    ]);
    const note = Padding(
      padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
      child: Text('原型阶段仅开放一个演示知识点，其余课程将陆续上线。', style: AppText.footnote),
    );

    final teachingOptions = s.onlineTeaching
        ? <Widget>[
            const SectionHeader('我的教学'),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.assignment_outlined),
              label: const Text('教师作业'),
              onPressed: () => _assignments(context, s),
            ),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.add_comment_outlined),
              label: const Text('自由讲题'),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => const PrepPage(free: true))),
            ),
          ]
        : <Widget>[listHeader, listGroup, note];
    return LargeTitleScaffold(
      title: '授课',
      wideLeft: [flowCard, if (s.sessionActive) activeBlock],
      wideRight: teachingOptions,
      children: [
        flowCard,
        if (s.sessionActive) activeBlock,
        ...teachingOptions
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.color, required this.label});

  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      IconTile(icon, color: color, size: 40),
      const SizedBox(height: 8),
      Text(label, style: AppText.caption.copyWith(color: AppColors.label)),
    ]);
  }
}
