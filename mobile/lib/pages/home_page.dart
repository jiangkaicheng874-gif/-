import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/course_catalog.dart';
import '../data/mock_data.dart';
import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/xiaozhi.dart';

/// 首页只回答一个问题：「我现在该干什么」。
/// 所以只保留 4 块：形象/主行动、今日推荐、今日教学、本周目标。
/// 课程库在「授课」，历史在「报告」。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const List<String> _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  static const List<String> _tips = [
    '以教促学：讲给别人听，才知道自己哪里没懂。',
    '能用自己的话讲清楚，才算真的学会。',
    '讲题时多举一个反例，理解会深一层。',
    '卡住的地方，往往就是没掌握的知识点。',
    '先讲结论，再讲依据，最后举例子。',
    '教的时候放慢一点，思路会自己浮出来。',
    '今天讲清一个要点，比看完一章更有用。',
    '讲不通的地方记下来，回头专门补。',
  ];

  static const String _topicKey = 'home.topicIndex';

  int _topicIndex = 0;

  @override
  void initState() {
    super.initState();
    _restoreTopic();
  }

  Future<void> _restoreTopic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_topicKey);
      if (!mounted || saved == null) return;
      if (saved >= 0 && saved < courseCatalog.length) {
        setState(() => _topicIndex = saved);
      }
    } catch (_) {}
  }

  Future<void> _pickTopic(int index) async {
    setState(() => _topicIndex = index);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_topicKey, index);
    } catch (_) {}
  }

  Future<void> _showTopicPicker() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('今天想讲哪一课？',
                  style: AppText.title, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              for (var i = 0; i < courseCatalog.length; i++)
                GroupRow(
                  leading: IconTile(
                    CupertinoIcons.book_fill,
                    color: courseCatalog[i].available
                        ? AppColors.blue
                        : AppColors.secondary,
                  ),
                  title: courseCatalog[i].title,
                  subtitle: courseCatalog[i].available
                      ? '${courseCatalog[i].subject} · ${courseCatalog[i].note ?? ''}'
                      : '${courseCatalog[i].subject} · 未开发',
                  enabled: courseCatalog[i].available,
                  onTap: () => Navigator.pop(sheetContext, i),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) await _pickTopic(picked);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final nickname = AiProfileScope.of(context).nickname;
    final now = DateTime.now();
    final dayOfYear = now.difference(DateTime(now.year, 1, 1)).inDays;
    final tip = _tips[dayOfYear % _tips.length];
    final topic = courseCatalog[_topicIndex.clamp(0, courseCatalog.length - 1)];

    final online = s.onlineTeaching;
    final total = demoConcepts.length;
    final covered = s.covered.length;
    final ratio = total == 0 ? 0.0 : covered / total;
    final minutes =
        s.sessionActive ? s.sessionElapsedMinutes : s.lastSessionMinutes;

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${now.month}月${now.day}日 星期${_weekdays[now.weekday - 1]}',
          style: AppText.footnote.copyWith(fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 6),
        Text('今天也来当一次老师吧', style: AppText.title.copyWith(fontSize: 22)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.orange.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(CupertinoIcons.lightbulb,
                  size: 16, color: AppColors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(tip,
                    style: AppText.footnote
                        .copyWith(color: AppColors.label, height: 1.45)),
              ),
            ],
          ),
        ),
      ],
    );

    // ① 形象 + 主行动
    final hero = SoftCard(
      padding: const EdgeInsets.fromLTRB(30, 32, 12, 30),
      gradient: const LinearGradient(
        colors: [Color(0xFF4FACFE), AppColors.blue, Color(0xFF5856D6)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 装饰光斑：填补右侧空白，不出现人物
          Positioned(
            right: -54,
            top: -58,
            child: Container(
              width: 210,
              height: 210,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.09)),
            ),
          ),
          Positioned(
            right: 40,
            bottom: -78,
            child: Container(
              width: 130,
              height: 130,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.06)),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$nickname 今天想学点什么？',
                        style: AppText.headline
                            .copyWith(color: Colors.white, fontSize: 20)),
                    const SizedBox(height: 10),
                    Text(
                      topic.available
                          ? '${topic.subject} · ${topic.note ?? ''}'
                          : '${topic.subject} · 未开发',
                      style: AppText.callout.copyWith(
                          color: Colors.white.withValues(alpha: 0.92)),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      height: 50,
                      child: FilledButton(
                        onPressed: () => s.selectTab(1),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15)),
                        ),
                        child: Text(
                          topic.available ? '开始讲课' : '去看看',
                          style: AppText.headline
                              .copyWith(color: AppColors.blue, fontSize: 16),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );

    // ② 今日推荐
    final todayHeader = SectionHeader(
      '今日推荐 · 演示',
      trailing: TextButton(
        onPressed: _showTopicPicker,
        child:
            Text('换一个', style: AppText.callout.copyWith(color: AppColors.blue)),
      ),
    );
    final todayCard = SoftCard(
      onTap: topic.available ? () => s.selectTab(1) : null,
      padding: const EdgeInsets.all(22),
      child: Row(
        children: [
          const IconTile(CupertinoIcons.sparkles,
              color: AppColors.purple, size: 52),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(topic.title,
                    style: AppText.headline.copyWith(fontSize: 17)),
                const SizedBox(height: 4),
                Text(
                  topic.available
                      ? '${topic.subject} · ${topic.note ?? ''}'
                      : '${topic.subject} · 未开发',
                  style: AppText.footnote,
                ),
              ],
            ),
          ),
          if (topic.available) const Pill('示例'),
          const SizedBox(width: 4),
          const Icon(CupertinoIcons.chevron_forward,
              size: 16, color: Color(0xFFC4C4C7)),
        ],
      ),
    );

    // ③ 今日教学
    final statsHeader = SectionHeader('今日教学 · 演示');
    final statsCard = SoftCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                  child: _Metric(
                      label: '时长', value: minutes > 0 ? '$minutes 分钟' : '—')),
              const _MetricDivider(),
              Expanded(
                  child: _Metric(label: '讲清要点', value: '$covered / $total')),
              const _MetricDivider(),
              Expanded(
                  child: _Metric(
                      label: '掌握度',
                      value: '${(s.averageMastery * 100).round()}%')),
            ],
          ),
          const SizedBox(height: 18),
          SoftProgress(value: ratio, color: AppColors.green),
          const SizedBox(height: 10),
          Text(
            s.sessionActive ? '讲题进行中，点「开始讲课」继续' : '今天还没开始讲题',
            style: AppText.caption,
          ),
        ],
      ),
    );

    // ④ 本周目标（一行）
    final goalCard = SoftCard(
      padding: const EdgeInsets.all(22),
      child: Row(
        children: [
          const IconTile(CupertinoIcons.flag_fill,
              color: AppColors.orange, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('本周目标 · 演示',
                    style: AppText.headline.copyWith(fontSize: 16)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      Expanded(
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color:
                                i < 1 ? AppColors.green : AppColors.separator,
                            borderRadius: BorderRadius.circular(100),
                          ),
                        ),
                      ),
                      if (i < 2) const SizedBox(width: 6),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text('已达成 1/3', style: AppText.caption),
              ],
            ),
          ),
        ],
      ),
    );

    return LargeTitleScaffold(
      title: '不懂同学',
      trailing: GestureDetector(
        onTap: () => s.selectTab(3),
        child: const XiaozhiAvatar(size: 34),
      ),
      // 单列但用满宽度：卡片左右对齐同一条边，标题也与内容对齐
      maxContentWidth: 1200,
      wideSingleColumn: true,
      children: [
        header,
        const SizedBox(height: 32),
        hero,
        const SizedBox(height: 6),
        todayHeader,
        todayCard,
        const SizedBox(height: 10),
        if (online)
          SoftCard(
              child: Text(s.sessionActive
                  ? '继续讲题 · ${s.remoteTopic}'
                  : '到「授课」查看教师作业，也可自选主题。'))
        else ...[statsHeader, statsCard],
        const SizedBox(height: 32),
        if (!online) goalCard,
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value, style: AppText.title.copyWith(fontSize: 20)),
        const SizedBox(height: 2),
        Text(label, style: AppText.caption),
      ],
    );
  }
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 0.5, height: 32, color: AppColors.separator);
  }
}
