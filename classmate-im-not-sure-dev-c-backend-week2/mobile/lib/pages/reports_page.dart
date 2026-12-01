import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'report_page.dart';

class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final hasLatest = !s.sessionActive && s.messages.isNotEmpty;
    final ratio = s.covered.length / demoConcepts.length;
    final latestCard = hasLatest
        ? SoftCard(
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ReportPage())),
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              SizedBox(
                width: 68,
                height: 68,
                child: Stack(alignment: Alignment.center, children: [
                  CircularProgressIndicator(value: ratio, strokeWidth: 7, backgroundColor: AppColors.separator, valueColor: const AlwaysStoppedAnimation(AppColors.green), strokeCap: StrokeCap.round),
                  Text('${(ratio * 100).round()}%', style: AppText.headline),
                ]),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('最新报告', style: AppText.caption.copyWith(color: AppColors.blue, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(s.point.title, style: AppText.headline),
                  const SizedBox(height: 2),
                  Text(s.userTestScore == null ? '独立测试未完成' : '独立测试 ${s.userTestScore} 分', style: AppText.footnote),
                ]),
              ),
              const Icon(CupertinoIcons.chevron_forward, size: 16, color: Color(0xFFC4C4C7)),
            ]),
          )
        : SoftCard(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
            child: Column(children: [
              const IconTile(CupertinoIcons.chart_bar_alt_fill, color: AppColors.green, size: 56),
              const SizedBox(height: 14),
              const Text('还没有新的学习报告', style: AppText.headline),
              const SizedBox(height: 4),
              const Text('完成一次教学后，这里会生成你的学习报告。', style: AppText.footnote, textAlign: TextAlign.center),
              const SizedBox(height: 18),
              PrimaryButton(label: '去授课', icon: CupertinoIcons.book_fill, onPressed: () => s.selectTab(1)),
            ]),
          );

    final historyHeader = const SectionHeader('历史记录');
    final historyGroup = InsetGroup(children: [
      for (final r in s.history)
        GroupRow(
          leading: IconTile(CupertinoIcons.doc_chart_fill, color: r.covered == r.total ? AppColors.green : AppColors.orange),
          title: r.title,
          subtitle: '${r.date} · 提示 ${r.hintsUsed} 次',
          trailing: Text('${r.covered}/${r.total}', style: AppText.callout.copyWith(color: AppColors.secondary)),
        ),
    ]);

    return LargeTitleScaffold(
      title: '报告',
      wideLeft: [latestCard],
      wideRight: [historyHeader, historyGroup],
      children: [latestCard, historyHeader, historyGroup],
    );
  }
}
