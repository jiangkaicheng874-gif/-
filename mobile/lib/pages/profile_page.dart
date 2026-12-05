import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../interaction/voice.dart';
import '../interaction/voice_settings_page.dart';
import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';
import '../widgets/xiaozhi.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/nickname_sheet.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  Future<void> _exam(BuildContext context, AppState s) async {
    final nickname = AiProfileScope.of(context).nickname;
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
            const Text('演示测验分数', style: AppText.headline),
            const SizedBox(height: 8),
            Text('$score',
                style: AppText.largeTitle.copyWith(
                    fontSize: 56,
                    color: score >= 60 ? AppColors.green : AppColors.orange)),
            const SizedBox(height: 8),
            Text(
                score >= 60
                    ? '$nickname考得不错，这是本地模拟结果。'
                    : '$nickname还没完全掌握，再给他讲一次吧。',
                style: AppText.callout,
                textAlign: TextAlign.center),
            const SizedBox(height: 4),
            const Text('注：成绩反映 AI 同学的模拟学习状态，不代表你本人的掌握。',
                style: AppText.footnote, textAlign: TextAlign.center),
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
    final nickname = AiProfileScope.of(context).nickname;
    if (s.onlineTeaching) {
      final auth = AuthScope.maybeOf(context);
      return LargeTitleScaffold(
        title: '个人中心',
        maxContentWidth: 1200,
        wideSingleColumn: true,
        children: [
          SoftCard(
            padding: const EdgeInsets.all(24),
            child: Row(children: [
              const XiaozhiAvatar(size: 64),
              const SizedBox(width: 16),
              Expanded(child: Text(nickname, style: AppText.title)),
              TextButton(
                  onPressed: () => showNicknameSheet(context),
                  child: const Text('修改昵称')),
            ]),
          ),
          if (auth != null) ...[
            if (auth.user case final user?)
              ListTile(
                leading: const Icon(Icons.record_voice_over_outlined),
                title: const Text('声音设置'),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => VoiceSettingsPage(
                          api: VoiceApi(auth.api),
                          preferences:
                              VoicePreferences(auth.api.baseUrl, user.id)),
                    )),
              ),
            const SectionHeader('我的账号'),
            SoftCard(child: Text('${auth.user?.displayName ?? ''} · 学生')),
            TextButton(
                onPressed: auth.onServerSettings, child: const Text('连接设置')),
            TextButton(onPressed: auth.logout, child: const Text('退出登录')),
          ],
          const Text('小知的知识状态可在讲题页面查看。', style: AppText.footnote),
        ],
      );
    }
    final toNextLevel = 100 - (s.exp % 100);

    // ① 档案卡：横向铺满，左边形象，右边信息
    final heroCard = SoftCard(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 26),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(nickname,
                        style: AppText.largeTitle.copyWith(fontSize: 28)),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => showNicknameSheet(context),
                      child: const Icon(CupertinoIcons.pencil,
                          size: 17, color: AppColors.secondary),
                    ),
                    const SizedBox(width: 12),
                    Pill('Lv.${s.level}', color: AppColors.blue),
                  ],
                ),
                const SizedBox(height: 6),
                Text(s.studentStatus,
                    style: AppText.footnote.copyWith(fontSize: 14)),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Text('成长进度', style: AppText.caption),
                    const Spacer(),
                    Text('${s.exp % 100} / 100 EXP', style: AppText.caption),
                  ],
                ),
                const SizedBox(height: 8),
                SoftProgress(value: s.levelProgress, color: AppColors.blue),
                const SizedBox(height: 8),
                Text('再获得 $toNextLevel EXP 升到 Lv.${s.level + 1}',
                    style: AppText.caption),
                const SizedBox(height: 20),
                Row(
                  children: [
                    _MiniStat(value: '${s.history.length}', label: '已教学'),
                    const SizedBox(width: 28),
                    _MiniStat(
                        value: '${(s.averageMastery * 100).round()}%',
                        label: '平均掌握'),
                    const SizedBox(width: 28),
                    _MiniStat(value: '${s.openQuestions.length}', label: '待解决'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    // ② 知识点掌握
    final masteryHeader = SectionHeader('知识点掌握',
        trailing: Text('共 ${demoConcepts.length} 个', style: AppText.caption));
    final masteryCard = SoftCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          for (final c in demoConcepts)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(c.name, style: AppText.callout)),
                      Text(_masteryLabel(s.mastery[c.key]!),
                          style: AppText.caption.copyWith(
                              color: _masteryColor(s.mastery[c.key]!))),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 42,
                        child: Text(
                          '${(s.mastery[c.key]! * 100).round()}%',
                          textAlign: TextAlign.right,
                          style:
                              AppText.footnote.copyWith(color: AppColors.label),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SoftProgress(
                      value: s.mastery[c.key]!,
                      color: _masteryColor(s.mastery[c.key]!)),
                ],
              ),
            ),
        ],
      ),
    );

    // ③ 待解决问题
    final questionsHeader = SectionHeader('待解决问题',
        trailing: Text('${s.openQuestions.length} 个', style: AppText.caption));
    final questionsCard = s.openQuestions.isEmpty
        ? const SoftCard(
            padding: EdgeInsets.all(24),
            child: Row(children: [
              IconTile(CupertinoIcons.checkmark_seal_fill,
                  color: AppColors.green, size: 40),
              SizedBox(width: 14),
              Expanded(child: Text('暂时没有疑问啦，讲得很清楚。', style: AppText.callout)),
            ]),
          )
        : SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Column(
              children: [
                for (var i = 0; i < s.openQuestions.length; i++) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        const IconTile(CupertinoIcons.question_circle_fill,
                            color: AppColors.orange, size: 36),
                        const SizedBox(width: 14),
                        Expanded(
                            child: Text(s.openQuestions[i],
                                style: AppText.callout)),
                        SizedBox(
                          width: 92,
                          child: SoftCard(
                            onTap: () => s.selectTab(1),
                            color: AppColors.blue.withValues(alpha: 0.1),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Center(
                              child: Text('去讲清',
                                  style: AppText.caption.copyWith(
                                      color: AppColors.blue,
                                      fontWeight: FontWeight.w600)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (i < s.openQuestions.length - 1)
                    const Divider(
                        height: 1, thickness: 0.5, color: AppColors.separator),
                ],
              ],
            ),
          );

    // ④ 成就
    final badgeHeader = SectionHeader('成就',
        trailing: Text('${_unlockedCount(s)}/3 已解锁', style: AppText.caption));
    final badgeCard = SoftCard(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Row(
        children: [
          Expanded(
              child: _Badge(
                  icon: CupertinoIcons.mic_fill,
                  color: AppColors.blue,
                  label: '初次讲题',
                  unlocked: s.history.isNotEmpty)),
          const _VDivider(),
          Expanded(
              child: _Badge(
                  icon: CupertinoIcons.checkmark_alt,
                  color: AppColors.green,
                  label: '讲清全部要点',
                  unlocked: s.allCovered)),
          const _VDivider(),
          Expanded(
              child: _Badge(
                  icon: CupertinoIcons.checkmark_seal_fill,
                  color: AppColors.purple,
                  label: '完成独立测验',
                  unlocked: s.userTestScore != null)),
        ],
      ),
    );

    // ⑤ 虚拟考试
    final examRow = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('虚拟考试', style: AppText.headline.copyWith(fontSize: 16)),
              const SizedBox(height: 4),
              Text(
                s.lastExamScore == null
                    ? '让$nickname考一次，检验你教得怎么样'
                    : '上次得分 ${s.lastExamScore} 分',
                style: AppText.footnote,
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        SizedBox(
          width: 180,
          child: PrimaryButton(
            label: '开始考试',
            icon: CupertinoIcons.pencil_outline,
            color: AppColors.purple,
            onPressed: () => _exam(context, s),
          ),
        ),
      ],
    );

    return LargeTitleScaffold(
      title: '小知 · 演示',
      maxContentWidth: 1200,
      wideSingleColumn: true,
      children: [
        heroCard,
        const SizedBox(height: 12),
        masteryHeader,
        const SizedBox(height: 12),
        masteryCard,
        questionsHeader,
        const SizedBox(height: 12),
        questionsCard,
        badgeHeader,
        const SizedBox(height: 12),
        badgeCard,
        const SizedBox(height: 32),
        examRow,
      ],
    );
  }

  static int _unlockedCount(AppState s) {
    var n = 0;
    if (s.history.isNotEmpty) n++;
    if (s.allCovered) n++;
    if (s.userTestScore != null) n++;
    return n;
  }

  static String _masteryLabel(double v) {
    if (v >= 0.85) return '熟练';
    if (v >= 0.6) return '掌握';
    if (v >= 0.3) return '入门';
    return '未掌握';
  }

  static Color _masteryColor(double v) {
    if (v >= 0.85) return AppColors.green;
    if (v >= 0.6) return AppColors.teal;
    if (v >= 0.3) return AppColors.blue;
    return AppColors.orange;
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: AppText.title.copyWith(fontSize: 20)),
        const SizedBox(height: 2),
        Text(label, style: AppText.caption),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(
      {required this.icon,
      required this.color,
      required this.label,
      required this.unlocked});

  final IconData icon;
  final Color color;
  final String label;
  final bool unlocked;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: unlocked ? 1 : 0.45,
      child: Column(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: unlocked
                  ? color.withValues(alpha: 0.12)
                  : AppColors.background,
              border: Border.all(
                  color: unlocked
                      ? color.withValues(alpha: 0.35)
                      : AppColors.separator),
            ),
            child: Icon(icon,
                size: 24, color: unlocked ? color : AppColors.secondary),
          ),
          const SizedBox(height: 10),
          Text(label,
              style: AppText.caption.copyWith(color: AppColors.label),
              textAlign: TextAlign.center),
          const SizedBox(height: 2),
          Text(unlocked ? '已解锁' : '未解锁', style: AppText.caption),
        ],
      ),
    );
  }
}

class _VDivider extends StatelessWidget {
  const _VDivider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 0.5, height: 60, color: AppColors.separator);
  }
}
