import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/count_up.dart';
import 'online_reports.dart';
import 'report_page.dart';

class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.onlineTeaching) return const OnlineReports();
    final nickname = AiProfileScope.of(context).nickname;
    final hasLatest = !s.sessionActive && s.messages.isNotEmpty;
    final ratio = s.covered.length / demoConcepts.length;

    // ① 四个数字：让页面顶部先立住
    final statStrip = SoftCard(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Row(
        children: [
          Expanded(
              child: _Stat(
                  number:
                      s.lastSessionMinutes > 0 ? s.lastSessionMinutes : null,
                  text: '—',
                  unit: '分钟',
                  label: '最近一次时长')),
          const _Divider(),
          Expanded(
              child: _Stat(number: s.history.length, unit: '次', label: '累计讲题')),
          Expanded(
              child: _Stat(
                  text: '${s.covered.length}/${demoConcepts.length}',
                  unit: '',
                  label: '已讲清要点')),
          const _Divider(),
          Expanded(
              child: _Stat(
                  number: s.userTestScore,
                  text: '—',
                  unit: '分',
                  label: '独立测验')),
        ],
      ),
    );

    // ② 最新报告 / 空状态
    final latestCard = hasLatest
        ? SoftCard(
            onTap: () => Navigator.push(context,
                MaterialPageRoute<void>(builder: (_) => const ReportPage())),
            padding: const EdgeInsets.all(24),
            child: Row(children: [
              SizedBox(
                width: 76,
                height: 76,
                child: Stack(alignment: Alignment.center, children: [
                  CircularProgressIndicator(
                      value: ratio,
                      strokeWidth: 8,
                      backgroundColor: AppColors.separator,
                      valueColor: const AlwaysStoppedAnimation(AppColors.green),
                      strokeCap: StrokeCap.round),
                  Text('${(ratio * 100).round()}%', style: AppText.headline),
                ]),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('最新报告',
                          style: AppText.caption.copyWith(
                              color: AppColors.blue,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text(s.point.title,
                          style: AppText.headline.copyWith(fontSize: 17)),
                      const SizedBox(height: 3),
                      Text(
                          s.userTestScore == null
                              ? '独立测试未完成'
                              : '独立测试 ${s.userTestScore} 分',
                          style: AppText.footnote),
                    ]),
              ),
              const Icon(CupertinoIcons.chevron_forward,
                  size: 16, color: Color(0xFFC4C4C7)),
            ]),
          )
        : SoftCard(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            child: Row(
              children: [
                const IconTile(CupertinoIcons.chart_bar_alt_fill,
                    color: AppColors.green, size: 56),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('还没有新的学习报告',
                            style: AppText.headline.copyWith(fontSize: 17)),
                        const SizedBox(height: 5),
                        const Text('完成一次教学后，这里会生成你的学习报告。',
                            style: AppText.footnote),
                      ]),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 120,
                  child: PrimaryButton(
                      label: '去授课', onPressed: () => s.selectTab(1)),
                ),
              ],
            ),
          );

    // Offline showcase uses local demo values.
    final masteryHeader = SectionHeader('知识点掌握度',
        trailing: Text('$nickname的平均 ${(s.averageMastery * 100).round()}%',
            style: AppText.caption));
    final masteryCard = SoftCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          for (final c in demoConcepts)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(child: Text(c.name, style: AppText.callout)),
                        Text('${(s.mastery[c.key]! * 100).round()}%',
                            style: AppText.footnote
                                .copyWith(color: AppColors.label)),
                      ]),
                  const SizedBox(height: 8),
                  SoftProgress(
                      value: s.mastery[c.key]!,
                      color: s.mastery[c.key]! >= 0.6
                          ? AppColors.green
                          : AppColors.blue),
                ],
              ),
            ),
        ],
      ),
    );

    // ④ 历史记录
    final historyHeader = SectionHeader('历史记录',
        trailing: Text('共 ${s.history.length} 次', style: AppText.caption));
    final historyGroup = s.history.isEmpty
        ? const SoftCard(
            padding: EdgeInsets.all(24),
            child: Text('还没有讲题记录，去授课页试试。', style: AppText.callout))
        : InsetGroup(children: [
            for (final r in s.history)
              GroupRow(
                leading: IconTile(CupertinoIcons.doc_chart_fill,
                    color: r.covered == r.total
                        ? AppColors.green
                        : AppColors.orange),
                title: r.title,
                subtitle: '${r.date} · 提示 ${r.hintsUsed} 次',
                trailing: Text('${r.covered}/${r.total}',
                    style:
                        AppText.callout.copyWith(color: AppColors.secondary)),
              ),
          ]);

    return LargeTitleScaffold(
      title: '报告 · 演示',
      maxContentWidth: 1200,
      wideSingleColumn: true,
      children: [
        statStrip,
        const SizedBox(height: 32),
        latestCard,
        masteryHeader,
        const SizedBox(height: 12),
        masteryCard,
        historyHeader,
        const SizedBox(height: 12),
        historyGroup,
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(
      {this.number, this.text, required this.unit, required this.label});

  final num? number;
  final String? text;
  final String unit;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (number != null)
          CountUp(
              value: number!,
              suffix: unit,
              style: AppText.title.copyWith(fontSize: 24))
        else
          RichText(
            textAlign: TextAlign.center,
            text: TextSpan(
              children: [
                TextSpan(
                    text: text ?? '—',
                    style: AppText.title.copyWith(fontSize: 24)),
                if (unit.isNotEmpty)
                  TextSpan(
                      text: ' $unit',
                      style:
                          AppText.caption.copyWith(color: AppColors.secondary)),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Text(label, style: AppText.caption, textAlign: TextAlign.center),
      ],
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 0.5, height: 34, color: AppColors.separator);
  }
}
