import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/api_models.dart';
import '../data/repository.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 教师查看某次作业的班级完成情况（GET /assignments/{id}/progress）
class TeacherProgressPage extends StatefulWidget {
  const TeacherProgressPage(
      {super.key, required this.assignmentId, required this.title});

  final int assignmentId;
  final String title;

  @override
  State<TeacherProgressPage> createState() => _TeacherProgressPageState();
}

class _TeacherProgressPageState extends State<TeacherProgressPage> {
  Future<List<ApiProgress>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??=
        Repository(AuthScope.of(context).api).progress(widget.assignmentId);
  }

  void _retry() {
    final next =
        Repository(AuthScope.of(context).api).progress(widget.assignmentId);
    setState(() {
      _future = next;
    });
  }

  Color _color(String status) => switch (status) {
        'completed' => AppColors.green,
        'in_progress' => AppColors.blue,
        'plan_saved' => AppColors.orange,
        _ => AppColors.secondary,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('完成情况')),
      body: SafeArea(
        child: FutureBuilder<List<ApiProgress>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                  child: CupertinoActivityIndicator(radius: 12));
            }
            if (snapshot.hasError) {
              final error = snapshot.error;
              final message = error is ApiException ? error.message : '加载失败';
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(message,
                        style: AppText.footnote, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    TextButton(onPressed: _retry, child: const Text('重试')),
                  ],
                ),
              );
            }

            final rows = snapshot.data ?? const <ApiProgress>[];
            final done = rows.where((r) => r.status == 'completed').length;
            final started = rows.where((r) => r.status != 'not_started').length;

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                SoftCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title,
                          style: AppText.headline.copyWith(fontSize: 17)),
                      const SizedBox(height: 6),
                      Text('${rows.length} 名学生 · $started 人已开始 · $done 人已完成',
                          style: AppText.footnote),
                      const SizedBox(height: 16),
                      SoftProgress(
                          value: rows.isEmpty ? 0 : done / rows.length,
                          color: AppColors.green),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                const SectionHeader('学生名单'),
                if (rows.isEmpty)
                  const SoftCard(
                      child: Text('这个班还没有学生。', style: AppText.callout))
                else
                  InsetGroup(
                    children: [
                      for (final r in rows)
                        GroupRow(
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor:
                                _color(r.status).withValues(alpha: 0.14),
                            child: Text(
                              r.displayName.isEmpty
                                  ? '?'
                                  : r.displayName.substring(0, 1),
                              style: AppText.caption.copyWith(
                                  color: _color(r.status),
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
                          title: r.displayName,
                          subtitle: r.planUpdatedAt == null
                              ? null
                              : '${r.planUpdatedAt!.month}月${r.planUpdatedAt!.day}日 改过教案',
                          trailing:
                              Pill(r.statusLabel, color: _color(r.status)),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
