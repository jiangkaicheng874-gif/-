import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'prep_page.dart';
import 'profile_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('今天', style: AppText.footnote.copyWith(fontWeight: FontWeight.w600)),
                    const Text('不懂同学', style: AppText.largeTitle),
                  ],
                ),
                IconButton(
                  tooltip: 'AI 同学档案',
                  onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ProfilePage())),
                  icon: const Icon(Icons.account_circle_outlined, size: 32, color: AppColors.blue),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SoftCard(
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ProfilePage())),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [Color(0xFF64D2FF), AppColors.blue], begin: Alignment.topLeft, end: Alignment.bottomRight),
                        ),
                        alignment: Alignment.center,
                        child: const Text('知', style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.studentName, style: AppText.title),
                            const SizedBox(height: 2),
                            Text(s.studentStatus, style: AppText.callout.copyWith(color: AppColors.secondary)),
                          ],
                        ),
                      ),
                      Pill('Lv.${s.level}'),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('成长进度', style: AppText.footnote),
                      Text('${s.exp % 100} / 100 EXP', style: AppText.footnote),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SoftProgress(value: s.levelProgress),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('知识掌握（模拟）', style: AppText.footnote),
                      Text('${(s.averageMastery * 100).round()}%', style: AppText.footnote),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SoftProgress(value: s.averageMastery, color: AppColors.green),
                ],
              ),
            ),
            const SectionHeader('今日教学'),
            SoftCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Pill(s.point.subject, color: AppColors.purple),
                  const SizedBox(height: 12),
                  Text(s.point.question, style: AppText.headline.copyWith(fontSize: 19)),
                  const SizedBox(height: 6),
                  Text('你来当老师，把它讲给${s.studentName}听。', style: AppText.callout.copyWith(color: AppColors.secondary)),
                  const SizedBox(height: 18),
                  PrimaryButton(
                    label: s.sessionActive ? '继续教学' : '选择并开始备课',
                    icon: Icons.school_outlined,
                    onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PrepPage())),
                  ),
                ],
              ),
            ),
            const SectionHeader('最近教学记录'),
            for (final r in s.history.take(4)) ...[
              SoftCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.title, style: AppText.headline),
                          const SizedBox(height: 4),
                          Text('${r.date} · 覆盖 ${r.covered}/${r.total} 个要点 · 提示 ${r.hintsUsed} 次', style: AppText.footnote),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: AppColors.secondary),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}
