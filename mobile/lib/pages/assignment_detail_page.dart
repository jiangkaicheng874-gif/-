import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/api_models.dart';
import '../data/repository.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'prep_page.dart';

/// 作业详情 + 教案编辑（GET/PUT /assignments/{id}/lesson-plan）
class AssignmentDetailPage extends StatefulWidget {
  const AssignmentDetailPage(
      {super.key, required this.assignmentId, this.initial});

  final int assignmentId;
  final ApiAssignment? initial;

  @override
  State<AssignmentDetailPage> createState() => _AssignmentDetailPageState();
}

class _AssignmentDetailPageState extends State<AssignmentDetailPage> {
  final TextEditingController _controller = TextEditingController();

  bool _ready = false;
  bool _loadingPlan = true;
  bool _saving = false;
  String? _planError;
  ApiLessonPlan? _plan;
  ApiAssignment? _assignment;

  @override
  void initState() {
    super.initState();
    _assignment = widget.initial;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_ready) {
      _ready = true;
      _bootstrap();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Repository get _repo => Repository(AuthScope.of(context).api);

  Future<void> _bootstrap() async {
    final repo = _repo;

    // 作业详情（列表可能只给了部分字段）
    {
      try {
        final a = await repo.assignment(widget.assignmentId);
        if (mounted) setState(() => _assignment = a);
      } on ApiException catch (e) {
        if (mounted) setState(() => _planError = e.message);
      }
    }
    try {
      final plan = await repo.lessonPlan(widget.assignmentId);
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _controller.text = plan?.content ?? '';
        _loadingPlan = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingPlan = false;
        _planError = e.message;
      });
    }
  }

  Future<bool> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final plan =
          await _repo.saveLessonPlan(widget.assignmentId, _controller.text);
      if (!mounted) return false;
      setState(() {
        _plan = plan;
        _saving = false;
        _planError = null;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('教案已保存')));
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
      return false;
    }
  }

  String _dueText(ApiAssignment? a) {
    final due = a?.dueAt;
    if (due == null) return '无截止时间';
    final diff = due.difference(DateTime.now());
    if (diff.isNegative) return '已截止';
    if (diff.inDays >= 1) return '还有 ${diff.inDays} 天截止';
    if (diff.inHours >= 1) return '还有 ${diff.inHours} 小时截止';
    return '还有 ${diff.inMinutes} 分钟截止';
  }

  @override
  Widget build(BuildContext context) {
    final a = _assignment;
    final words = _controller.text.trim().length;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('作业详情')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            SoftCard(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text(a?.title ?? '加载中…',
                              style: AppText.title.copyWith(fontSize: 21))),
                      Pill(_dueText(a),
                          color: (a?.isOverdue ?? false)
                              ? AppColors.red
                              : AppColors.blue),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(a?.question ?? '',
                      style: AppText.body.copyWith(height: 1.6)),
                  if ((a?.requirements ?? '').isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.orange.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(CupertinoIcons.flag_fill,
                              size: 16, color: AppColors.orange),
                          const SizedBox(width: 9),
                          Expanded(
                              child: Text('要求：${a!.requirements}',
                                  style: AppText.footnote.copyWith(
                                      color: AppColors.label, height: 1.5))),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            SectionHeader('我的教案',
                trailing: Text(_plan == null ? '未保存' : '已保存',
                    style: AppText.caption)),
            SoftCard(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: _loadingPlan
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                          child: SizedBox(
                              width: 20,
                              height: 20,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2.2))),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _controller,
                          minLines: 6,
                          maxLines: 14,
                          style: AppText.body.copyWith(height: 1.6),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            hintText: '写下你打算怎么讲：先讲什么、举什么例子、哪里容易讲错……',
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text('$words 字', style: AppText.caption),
                            const Spacer(),
                            Text(
                                _plan?.updatedAt == null
                                    ? ''
                                    : '上次保存 ${_fmt(_plan!.updatedAt!)}',
                                style: AppText.caption),
                          ],
                        ),
                      ],
                    ),
            ),
            if (_planError != null) ...[
              const SizedBox(height: 10),
              Text(_planError!,
                  style: AppText.footnote.copyWith(color: AppColors.red)),
            ],
            const SizedBox(height: 16),
            PrimaryButton(
              label: _saving ? '保存中…' : '保存教案',
              icon: CupertinoIcons.tray_arrow_down,
              onPressed: _saving || _loadingPlan || words == 0 ? null : _save,
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: _saving || _loadingPlan || a == null || words < 10
                    ? null
                    : () async {
                        final saved = await _save();
                        if (!mounted || !saved) return;
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => PrepPage(
                                  assignment: a, savedOutline: _plan!.content)),
                        );
                      },
                icon: const Icon(CupertinoIcons.mic, size: 20),
                label: const Text('保存并去讲题'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.blue,
                  side: const BorderSide(color: AppColors.blue, width: 1.4),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  textStyle: AppText.headline,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '保存后教案存在后端，换设备或重装都还在。',
              textAlign: TextAlign.center,
              style: AppText.caption,
            ),
          ],
        ),
      ),
    );
  }

  static String _fmt(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.month}月${t.day}日 ${two(t.hour)}:${two(t.minute)}';
  }
}
