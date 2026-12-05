import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/api_models.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'teach_page.dart';

Future<(String, String)?> teachingCredentials(BuildContext context) {
  var username = '';
  var password = '';
  return showDialog<(String, String)>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('登录教学服务'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          key: const Key('teaching-username'),
          decoration: const InputDecoration(labelText: '学生账号'),
          onChanged: (value) => username = value.trim(),
        ),
        TextField(
          key: const Key('teaching-password'),
          decoration: const InputDecoration(labelText: '密码'),
          obscureText: true,
          onChanged: (value) => password = value,
        ),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(context, (username, password)),
          child: const Text('登录'),
        ),
      ],
    ),
  );
}

class PrepPage extends StatefulWidget {
  const PrepPage(
      {super.key, this.free = false, this.assignment, this.savedOutline});
  final bool free;
  final ApiAssignment? assignment;
  final String? savedOutline;

  @override
  State<PrepPage> createState() => _PrepPageState();
}

class _PrepPageState extends State<PrepPage> {
  final TextEditingController _outline = TextEditingController();
  final _topic = TextEditingController();
  final _practicePlan = TextEditingController();
  bool _starting = false;

  Future<void> _start(AppState state) async {
    FocusScope.of(context).unfocus();
    if (_starting) return;
    setState(() => _starting = true);
    try {
      final api = state.api;
      if (api == null) {
        state.startSession();
      } else {
        if (!api.isSignedIn) {
          final credentials = await teachingCredentials(context);
          if (credentials == null || !mounted) return;
          await api.signIn(credentials.$1, credentials.$2);
        }
        if (!mounted) return;
        if (widget.free) {
          await state.startPractice(_topic.text.trim(), _outline.text.trim(),
              outline: _practicePlan.text.trim());
        } else {
          await state.startRemoteSession(_outline.text.trim(),
              assignmentId: widget.assignment?.id,
              topic: widget.assignment?.title,
              saveOutline: widget.savedOutline == null);
        }
      }
      if (!mounted) return;
      Navigator.pushReplacement(
          context, MaterialPageRoute<void>(builder: (_) => const TeachPage()));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _outline.text = widget.savedOutline ?? '';
    _outline.addListener(() => setState(() {}));
    _topic.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _outline.dispose();
    _topic.dispose();
    _practicePlan.dispose();
    super.dispose();
  }

  Widget _bullets(List<String> items, {Color dot = AppColors.blue}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final t in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 10),
                  child: Container(
                      width: 6,
                      height: 6,
                      decoration:
                          BoxDecoration(color: dot, shape: BoxShape.circle)),
                ),
                Expanded(child: Text(t, style: AppText.callout)),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final free = widget.free;
    final assignment = widget.assignment;
    final ready = free
        ? _topic.text.trim().isNotEmpty
        : _outline.text.trim().length >= 10;
    return Scaffold(
      appBar: AppBar(title: Text(free ? '自由讲题' : '智能备课')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                children: [
                  if (free)
                    TextField(
                        controller: _topic,
                        enabled: !_starting,
                        maxLength: 500,
                        decoration: const InputDecoration(labelText: '教学主题或题目'))
                  else ...[
                    Text(assignment?.title ?? s.point.title,
                        style: AppText.largeTitle.copyWith(fontSize: 28)),
                    const SizedBox(height: 6),
                    Text(assignment?.question ?? s.point.question,
                        style: AppText.callout
                            .copyWith(color: AppColors.secondary)),
                    if (assignment != null &&
                        assignment.requirements.isNotEmpty)
                      Text(assignment.requirements),
                  ],
                  const SectionHeader('你的基础如何？'),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoSlidingSegmentedControl<Basis>(
                      groupValue: s.basis,
                      children: {
                        for (final b in Basis.values)
                          b: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(b.label, style: AppText.callout))
                      },
                      onValueChanged: (b) {
                        if (b != null) s.setBasis(b);
                      },
                    ),
                  ),
                  if (!free && assignment == null) ...[
                    const SectionHeader('备课资料'),
                    SoftCard(
                        child: SizedBox(
                            width: double.infinity,
                            child: _bullets(s.point.materials[s.basis]!))),
                    const SectionHeader('前置概念'),
                    SoftCard(
                        child: SizedBox(
                            width: double.infinity,
                            child: _bullets(s.point.prerequisites[s.basis]!,
                                dot: AppColors.teal))),
                    const SectionHeader('常见误区'),
                    SoftCard(
                        child: SizedBox(
                            width: double.infinity,
                            child: _bullets(s.point.misconceptions,
                                dot: AppColors.orange))),
                    const SectionHeader('讲解提示'),
                    SoftCard(
                        child: SizedBox(
                            width: double.infinity,
                            child:
                                _bullets(s.point.tips, dot: AppColors.green))),
                  ],
                  if (free) ...[
                    const SectionHeader('我的教案（可选）'),
                    TextField(
                      controller: _practicePlan,
                      enabled: !_starting,
                      maxLength: 4000,
                      minLines: 2,
                      maxLines: 5,
                      decoration:
                          const InputDecoration(hintText: '写下教学步骤，讲题中可以随时查看。'),
                    ),
                  ],
                  SectionHeader(free ? '教学要求（可选）' : '我的讲解提纲'),
                  const SizedBox(height: 10),
                  SoftCard(
                    child: TextField(
                      controller: _outline,
                      enabled: !_starting,
                      readOnly: widget.savedOutline != null,
                      maxLength: free ? 1200 : null,
                      minLines: 3,
                      maxLines: 8,
                      style: AppText.body,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: free ? '例如：希望小知能推导并举例' : '先写下要讲的概念、推导和例题。',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: PrimaryButton(
                label: _starting
                    ? '正在连接…'
                    : (ready ? '开始教学' : (free ? '先输入主题' : '先写下提纲（至少 10 个字）')),
                icon: Icons.record_voice_over_outlined,
                onPressed: ready && !_starting ? () => _start(s) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
