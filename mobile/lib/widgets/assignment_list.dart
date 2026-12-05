import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/api_models.dart';
import '../data/repository.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../pages/assignment_detail_page.dart';
import '../pages/teacher_progress_page.dart';

/// 老师发布的作业列表：数据来自 GET /assignments
class AssignmentList extends StatefulWidget {
  const AssignmentList({super.key});

  @override
  State<AssignmentList> createState() => _AssignmentListState();
}

class _AssignmentListState extends State<AssignmentList> {
  Future<List<ApiAssignment>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<List<ApiAssignment>> _load() {
    final auth = AuthScope.of(context);
    return Repository(auth.api).assignments();
  }

  void _retry() {
    final next = _load();
    setState(() {
      _future = next;
    });
  }

  String _dueText(ApiAssignment a) {
    final due = a.dueAt;
    if (due == null) return '无截止时间';
    final now = DateTime.now();
    final diff = due.difference(now);
    if (diff.isNegative) return '已截止';
    if (diff.inDays >= 1) return '还有 ${diff.inDays} 天截止';
    if (diff.inHours >= 1) return '还有 ${diff.inHours} 小时截止';
    return '还有 ${diff.inMinutes} 分钟截止';
  }

  void _open(BuildContext context, ApiAssignment a) {
    final auth = AuthScope.of(context);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => auth.isTeacher
            ? TeacherProgressPage(assignmentId: a.id, title: a.title)
            : AssignmentDetailPage(assignmentId: a.id, initial: a),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ApiAssignment>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _Skeleton();
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          final message =
              error is ApiException ? error.message : '加载失败，请检查后端是否启动。';
          return SoftCard(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                const Icon(Icons.cloud_off_outlined, color: AppColors.orange),
                const SizedBox(width: 12),
                Expanded(child: Text(message, style: AppText.footnote)),
                TextButton(onPressed: _retry, child: const Text('重试')),
              ],
            ),
          );
        }

        final list = snapshot.data ?? const <ApiAssignment>[];
        if (list.isEmpty) {
          return SoftCard(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                const IconTile(CupertinoIcons.tray,
                    color: AppColors.secondary, size: 40),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('还没有收到作业', style: AppText.headline),
                      SizedBox(height: 3),
                      Text('老师在教师端发布后，这里会出现。', style: AppText.footnote),
                    ],
                  ),
                ),
                TextButton(onPressed: _retry, child: const Text('刷新')),
              ],
            ),
          );
        }

        return InsetGroup(
          children: [
            for (final a in list)
              GroupRow(
                leading: const IconTile(CupertinoIcons.doc_text_fill,
                    color: AppColors.blue),
                title: a.title,
                subtitle: '${a.question} · ${_dueText(a)}',
                onTap: () => _open(context, a),
              ),
          ],
        );
      },
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == 2 ? 0 : 16),
              child: Row(
                children: [
                  Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                          color: AppColors.separator,
                          borderRadius: BorderRadius.circular(9))),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                            height: 12,
                            width: 160,
                            decoration: BoxDecoration(
                                color: AppColors.separator,
                                borderRadius: BorderRadius.circular(4))),
                        const SizedBox(height: 8),
                        Container(
                            height: 10,
                            width: double.infinity,
                            decoration: BoxDecoration(
                                color:
                                    AppColors.separator.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(4))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
