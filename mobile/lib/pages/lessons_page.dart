import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/course_catalog.dart';
import '../data/mock_data.dart';
import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/assignment_list.dart';
import '../widgets/common.dart';
import '../widgets/course_grid.dart';
import 'prep_page.dart';
import 'teach_page.dart';

/// 进入当前知识点：有进行中的会话则直接继续，否则先备课
void openLesson(BuildContext context) {
  final active = AppScope.of(context).sessionActive;
  Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => active ? const TeachPage() : const PrepPage()));
}

class LessonsPage extends StatelessWidget {
  const LessonsPage({super.key});

  void _startFree(BuildContext context) => Navigator.push(context,
      MaterialPageRoute<void>(builder: (_) => const PrepPage(free: true)));

  Future<void> _resume(BuildContext context, AppState state) async {
    try {
      final records = await state.api!.sessions('active');
      if (!context.mounted) return;
      final record = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: const Text('继续先前讲题'),
          children: [
            if (records.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(20), child: Text('没有进行中的讲题。')),
            for (final item in records)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, item),
                child: Text(item['title'] as String),
              ),
          ],
        ),
      );
      if (record == null || !context.mounted) return;
      await state.openSavedSession(record);
      if (context.mounted) openLesson(context);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  void _addCourse(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('添加课程'),
        content: const Text(
          '课程由老师在教师端发布，学生端暂不支持自行添加。\n\n教师端正在建设中，敬请期待。',
          style: AppText.callout,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('知道了')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final nickname = AiProfileScope.of(context).nickname;

    final flowCard = SoftCard(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 8),
      child: Row(children: [
        const Expanded(
            child: _Step(
                icon: CupertinoIcons.doc_text_fill,
                color: AppColors.teal,
                label: '智能备课')),
        const Icon(CupertinoIcons.chevron_forward,
            size: 14, color: AppColors.separator),
        Expanded(
            child: _Step(
                icon: CupertinoIcons.mic_fill,
                color: AppColors.blue,
                label: '讲给$nickname')),
        const Icon(CupertinoIcons.chevron_forward,
            size: 14, color: AppColors.separator),
        const Expanded(
            child: _Step(
                icon: CupertinoIcons.chart_bar_alt_fill,
                color: AppColors.green,
                label: '学习报告')),
      ]),
    );

    final online = s.onlineTeaching;
    final courseGrid = CourseGrid(
      entries: courseCatalog,
      onPick: (_) => online ? _startFree(context) : openLesson(context),
      onAdd: () => _addCourse(context),
    );

    final tipCard = SoftCard(
      padding: const EdgeInsets.all(22),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const IconTile(CupertinoIcons.lightbulb_fill,
              color: AppColors.orange, size: 44),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('怎么讲效果最好', style: AppText.headline.copyWith(fontSize: 16)),
                const SizedBox(height: 8),
                Text(
                  '先写讲解提纲（至少 10 个字），讲的时候多举例；讲完再做独立测验，才算真的学会。',
                  style: AppText.footnote.copyWith(height: 1.55),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return LargeTitleScaffold(
      title: '授课',
      maxContentWidth: 1200,
      wideSingleColumn: true,
      children: [
        flowCard,

        // 老师发布的作业（真接口）
        const SizedBox(height: 18),
        const SectionHeader('我的作业'),
        const SizedBox(height: 12),
        if (AuthScope.maybeOf(context) != null) const AssignmentList(),
        if (online) ...[
          const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: () => _startFree(context),
                icon: const Icon(Icons.add_comment_outlined),
                label: const Text('自由讲题')),
            OutlinedButton(
                onPressed: () => _resume(context, s),
                child: const Text('继续先前讲题')),
          ]),
        ],

        // 进行中的讲题
        if (s.sessionActive) ...[
          const SizedBox(height: 18),
          const SectionHeader('进行中'),
          const SizedBox(height: 12),
          SoftCard(
            onTap: () => openLesson(context),
            padding: const EdgeInsets.all(22),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                    width: 9,
                    height: 9,
                    decoration: const BoxDecoration(
                        color: AppColors.green, shape: BoxShape.circle)),
                const SizedBox(width: 9),
                Expanded(
                    child: Text('正在教授 ${s.remoteTopic ?? s.point.title}',
                        style: AppText.headline.copyWith(fontSize: 16))),
                const Pill('继续', color: AppColors.green),
              ]),
              if (!online) ...[
                const SizedBox(height: 18),
                SoftProgress(
                    value: s.covered.length / demoConcepts.length,
                    color: AppColors.green),
                const SizedBox(height: 10),
                Text('已讲清 ${s.covered.length}/${demoConcepts.length} 个要点',
                    style: AppText.footnote),
              ],
            ]),
          ),
        ],

        const SizedBox(height: 20),
        const SectionHeader('课程库 · 演示'),
        const SizedBox(height: 14),
        courseGrid,
        const SizedBox(height: 16),
        const Text('课程卡片为展示内容。真实任务请从上面的作业列表进入。', style: AppText.footnote),

        const SizedBox(height: 24),
        tipCard,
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
      IconTile(icon, color: color, size: 42),
      const SizedBox(height: 9),
      Text(label, style: AppText.caption.copyWith(color: AppColors.label)),
    ]);
  }
}
