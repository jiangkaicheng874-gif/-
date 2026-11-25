import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  Future<void> _exam(BuildContext context, AppState s) async {
    final score = s.takeExam();
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: AppColors.card,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('虚拟考试成绩', style: AppText.headline),
            const SizedBox(height: 8),
            Text('$score', style: AppText.largeTitle.copyWith(fontSize: 56, color: score >= 60 ? AppColors.green : AppColors.orange)),
            const SizedBox(height: 8),
            Text(score >= 60 ? '小知考得不错，这是你教得好的证明。' : '小知还没完全掌握，再给他讲一次吧。', style: AppText.callout, textAlign: TextAlign.center),
            const SizedBox(height: 4),
            const Text('注：成绩反映 AI 同学的模拟学习状态，不代表你本人的掌握。', style: AppText.footnote, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            PrimaryButton(label: '好的', onPressed: () => Navigator.pop(ctx)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);

    final profileCard = SoftCard(
      padding: const EdgeInsets.all(22),
      child: Column(children: [
        const StudentAvatar(size: 84),
        const SizedBox(height: 12),
        Text('${s.studentName} · Lv.${s.level}', style: AppText.title),
        const SizedBox(height: 4),
        Text(s.studentStatus, style: AppText.footnote),
        const SizedBox(height: 16),
        SoftProgress(value: s.levelProgress),
        const SizedBox(height: 8),
        Text('累计 ${s.exp} EXP · 已教学 ${s.history.length} 次', style: AppText.caption),
      ]),
    );

    final masteryHeader = const SectionHeader('已学知识');
    final masteryCard = SoftCard(
      child: Column(children: [
        for (final c in demoConcepts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(c.name, style: AppText.callout),
                Text('${(s.mastery[c.key]! * 100).round()}%', style: AppText.footnote),
              ]),
              const SizedBox(height: 6),
              SoftProgress(value: s.mastery[c.key]!, color: AppColors.green),
            ]),
          ),
      ]),
    );

    final questionsHeader = const SectionHeader('待解决问题');
    final questions = s.openQuestions.isEmpty
        ? const SoftCard(child: Text('暂时没有疑问啦。', style: AppText.callout))
        : InsetGroup(children: [
            for (final q in s.openQuestions)
              GroupRow(leading: const IconTile(CupertinoIcons.question, color: AppColors.orange), title: q),
          ]);

    return LargeTitleScaffold(
      title: '小知',
      wideLeft: [profileCard, masteryHeader, masteryCard],
      wideRight: [
        questionsHeader,
        questions,
        const SizedBox(height: 24),
        if (s.lastExamScore != null)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Center(child: Text('上次虚拟考试：${s.lastExamScore} 分', style: AppText.footnote))),
        PrimaryButton(label: '让小知参加虚拟考试', icon: CupertinoIcons.pencil_outline, color: AppColors.purple, onPressed: () => _exam(context, s)),
      ],
      children: [
        profileCard,
        masteryHeader,
        masteryCard,
        questionsHeader,
        questions,
        const SizedBox(height: 24),
        if (s.lastExamScore != null)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Center(child: Text('上次虚拟考试：${s.lastExamScore} 分', style: AppText.footnote))),
        PrimaryButton(label: '让小知参加虚拟考试', icon: CupertinoIcons.pencil_outline, color: AppColors.purple, onPressed: () => _exam(context, s)),
      ],
    );
  }
}
