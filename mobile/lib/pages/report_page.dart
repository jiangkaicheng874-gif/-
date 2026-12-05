import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../interaction/handwriting/board_attachment.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'quiz_page.dart';
import 'teach_page.dart';

class ReportPage extends StatelessWidget {
  const ReportPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.onlineTeaching) {
      return Scaffold(
        appBar: AppBar(title: const Text('在线讲题记录')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                  '已提交 ${s.messages.where((message) => message.role == Role.user).length} 轮讲解 · 使用提示 ${s.hintsUsed} 次'),
              const SizedBox(height: 12),
              const Text('讲题记录供复盘，不能代替独立测验。'),
              if (s.remoteTopic != null)
                Text(s.remoteTopic!, style: AppText.headline),
              const SizedBox(height: 12),
              if (s.evaluationText != null)
                SoftCard(child: Text(s.evaluationText!)),
              if (s.remoteSessionId case final int session)
                if (s.messages.any((message) => message.hasBoard)) ...[
                  const SectionHeader('本次教学板书'),
                  for (final message in s.messages.where((m) => m.hasBoard))
                    SoftCard(
                      child: BoardAttachment(
                        key: ValueKey(message.id),
                        api: s.api!,
                        session: session,
                        message: message.id!,
                        text: message.text,
                        style: AppText.callout,
                        copyLabel: '复制到新讲题',
                        onCopy: (ink) async {
                          final topic = s.remoteTopic ?? '板书练习';
                          await s.startPractice(topic, '根据复制的历史板书继续讲解。');
                          if (context.mounted) {
                            await Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => TeachPage(initialBoard: ink),
                                ));
                          }
                        },
                      ),
                    ),
                ],
              if (s.evaluationText == null)
                FilledButton(
                  onPressed: () async {
                    try {
                      await s.fetchRemoteEvaluation();
                    } catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('$error')));
                      }
                    }
                  },
                  child: const Text('查看本次讲题评价'),
                ),
            ],
          ),
        ),
      );
    }
    final ratio = s.covered.length / demoConcepts.length;
    final feedback = ratio == 1
        ? (s.hintsUsed <= 2
            ? '讲解完整、逻辑清晰，几乎没有依赖提示，非常棒。'
            : '要点全部覆盖，但较依赖提示，建议不看资料再讲一遍。')
        : '讲解覆盖了部分要点，建议重点补充下方的理解漏洞。';
    return Scaffold(
      appBar: AppBar(title: const Text('学习报告 · 演示')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            SoftCard(
              padding: const EdgeInsets.all(20),
              child: Row(children: [
                SizedBox(
                  width: 72,
                  height: 72,
                  child: Stack(alignment: Alignment.center, children: [
                    CircularProgressIndicator(
                        value: ratio,
                        strokeWidth: 7,
                        backgroundColor: AppColors.separator,
                        valueColor:
                            const AlwaysStoppedAnimation(AppColors.green),
                        strokeCap: StrokeCap.round),
                    Text('${(ratio * 100).round()}%', style: AppText.headline),
                  ]),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.point.title, style: AppText.headline),
                        const SizedBox(height: 4),
                        Text(
                            '讲清 ${s.covered.length}/${demoConcepts.length} 个要点 · 使用提示 ${s.hintsUsed} 次',
                            style: AppText.footnote),
                      ]),
                ),
              ]),
            ),
            const SectionHeader('已覆盖知识点'),
            SoftCard(
              child: Column(children: [
                for (final c in demoConcepts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Icon(
                        s.covered.contains(c.key)
                            ? Icons.check_circle
                            : Icons.cancel_outlined,
                        color: s.covered.contains(c.key)
                            ? AppColors.green
                            : AppColors.red),
                    title: Text(c.name, style: AppText.callout),
                  ),
              ]),
            ),
            if (s.gaps.isNotEmpty || s.flaggedMisconceptions.isNotEmpty) ...[
              const SectionHeader('理解漏洞'),
              SoftCard(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final m in s.flaggedMisconceptions)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child:
                                Text('⚠️ 讲解中出现误区：$m', style: AppText.callout)),
                      for (final g in s.gaps)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text('• 未讲清「${g.name}」：${g.followUp}',
                                style: AppText.callout)),
                    ]),
              ),
            ],
            const SectionHeader('AI 大老师反馈'),
            SoftCard(child: Text(feedback, style: AppText.callout)),
            const SectionHeader('后续建议'),
            SoftCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('1. 完成下方独立测试，检验你自己的真实掌握。',
                        style: AppText.callout),
                    const SizedBox(height: 6),
                    Text(
                        s.gaps.isEmpty
                            ? '2. 尝试讲解延伸问题：不相关与独立在联合正态下为何等价。'
                            : '2. 针对未讲清的要点重新备课再教一次。',
                        style: AppText.callout),
                  ]),
            ),
            const SizedBox(height: 24),
            SoftCard(
              color: AppColors.blue.withValues(alpha: 0.08),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('小知学会了，不代表你学会了', style: AppText.headline),
                    const SizedBox(height: 4),
                    Text(
                      s.userTestScore == null
                          ? '独立测试只考你本人，不提供任何提示。'
                          : '你的独立测试得分：${s.userTestScore} 分',
                      style: AppText.footnote,
                    ),
                  ]),
            ),
            const SizedBox(height: 12),
            PrimaryButton(
              label: s.userTestScore == null ? '开始演示测试' : '重新测试',
              icon: Icons.quiz_outlined,
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute<void>(builder: (_) => const QuizPage())),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () {
                s.selectTab(3);
                Navigator.popUntil(context, (r) => r.isFirst);
              },
              child: const Text('查看小知的档案'),
            ),
          ],
        ),
      ),
    );
  }
}
