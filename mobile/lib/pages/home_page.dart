import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'lessons_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final now = DateTime.now();

    final dateLine = Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
      child: Text('${now.month}月${now.day}日 星期${_weekdays[now.weekday - 1]} · 今天也来当一次老师吧',
          style: AppText.footnote.copyWith(fontWeight: FontWeight.w500)),
    );

    final hero = SoftCard(
      onTap: () => s.selectTab(3),
      padding: const EdgeInsets.all(20),
      gradient: const LinearGradient(colors: [Color(0xFF4FACFE), AppColors.blue, Color(0xFF5856D6)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const StudentAvatar(size: 54, onDark: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.studentName, style: AppText.title.copyWith(color: Colors.white)),
              const SizedBox(height: 2),
              Text(s.studentStatus, style: AppText.callout.copyWith(color: Colors.white.withValues(alpha: 0.85))),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(100)),
            child: Text('Lv.${s.level}', style: AppText.caption.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('成长进度', style: AppText.footnote.copyWith(color: Colors.white.withValues(alpha: 0.85))),
          Text('${s.exp % 100} / 100 EXP', style: AppText.footnote.copyWith(color: Colors.white.withValues(alpha: 0.85))),
        ]),
        const SizedBox(height: 6),
        SoftProgress(value: s.levelProgress, color: Colors.white, track: Colors.white.withValues(alpha: 0.25)),
      ]),
    );

    final stats = Row(children: [
      Expanded(child: _Stat(icon: CupertinoIcons.book_fill, color: AppColors.blue, value: '${s.history.length}', label: '已教学次数')),
      const SizedBox(width: 10),
      Expanded(child: _Stat(icon: CupertinoIcons.chart_pie_fill, color: AppColors.green, value: '${(s.averageMastery * 100).round()}%', label: '小知掌握度')),
      const SizedBox(width: 10),
      Expanded(child: _Stat(icon: CupertinoIcons.question_circle_fill, color: AppColors.orange, value: '${s.openQuestions.length}', label: '待解决问题')),
    ]);

    final todayHeader = const SectionHeader('今日推荐');
    final todayCard = SoftCard(
      onTap: () => s.sessionActive ? openLesson(context) : s.selectTab(1),
      child: Row(children: [
        const IconTile(CupertinoIcons.sparkles, color: AppColors.purple, size: 44),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.point.title, style: AppText.headline),
            const SizedBox(height: 2),
            Text(s.sessionActive ? '教学进行中 · 点按继续' : '${s.point.subject} · 去授课页开始', style: AppText.footnote),
          ]),
        ),
        const Icon(CupertinoIcons.chevron_forward, size: 16, color: Color(0xFFC4C4C7)),
      ]),
    );

    final recentHeader = SectionHeader('最近教学', trailing: GestureDetector(
      onTap: () => s.selectTab(2),
      child: Text('全部', style: AppText.callout.copyWith(color: AppColors.blue)),
    ));
    final recentGroup = InsetGroup(children: [
      for (final r in s.history.take(3))
        GroupRow(
          leading: const IconTile(CupertinoIcons.text_bubble_fill, color: AppColors.teal),
          title: r.title,
          subtitle: '${r.date} · 讲清 ${r.covered}/${r.total} 个要点',
        ),
    ]);

    return LargeTitleScaffold(
      title: '不懂同学',
      trailing: GestureDetector(
        onTap: () => s.selectTab(3),
        child: const StudentAvatar(size: 32),
      ),
      wideLeft: [dateLine, hero, const SizedBox(height: 12), stats],
      wideRight: [todayHeader, todayCard, recentHeader, recentGroup],
      children: [dateLine, hero, const SizedBox(height: 12), stats, todayHeader, todayCard, recentHeader, recentGroup],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.color, required this.value, required this.label});

  final IconData icon;
  final Color color;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(height: 10),
        Text(value, style: AppText.title.copyWith(fontSize: 22)),
        Text(label, style: AppText.caption),
      ]),
    );
  }
}
