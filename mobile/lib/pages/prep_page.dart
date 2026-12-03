import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'teach_page.dart';

class PrepPage extends StatefulWidget {
  const PrepPage({super.key});

  @override
  State<PrepPage> createState() => _PrepPageState();
}

class _PrepPageState extends State<PrepPage> {
  final TextEditingController _outline = TextEditingController();
  bool _starting = false;

  Future<(String, String)?> _credentials() {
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
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, (username, password)),
            child: const Text('登录'),
          ),
        ],
      ),
    );
  }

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
          final credentials = await _credentials();
          if (credentials == null || !mounted) return;
          await api.signIn(credentials.$1, credentials.$2);
        }
        if (!mounted) return;
        await state.startRemoteSession(_outline.text.trim());
      }
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => const TeachPage()));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _outline.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _outline.dispose();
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
                  child: Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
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
    final ready = _outline.text.trim().length >= 10;
    return Scaffold(
      appBar: AppBar(title: const Text('智能备课')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                children: [
                  Text(s.point.title, style: AppText.largeTitle.copyWith(fontSize: 28)),
                  const SizedBox(height: 6),
                  Text(s.point.question, style: AppText.callout.copyWith(color: AppColors.secondary)),
                  const SectionHeader('你的基础如何？'),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoSlidingSegmentedControl<Basis>(
                      groupValue: s.basis,
                      children: {for (final b in Basis.values) b: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(b.label, style: AppText.callout))},
                      onValueChanged: (b) {
                        if (b != null) s.setBasis(b);
                      },
                    ),
                  ),
                  const SectionHeader('备课资料'),
                  SoftCard(child: SizedBox(width: double.infinity, child: _bullets(s.point.materials[s.basis]!))),
                  const SectionHeader('前置概念'),
                  SoftCard(child: SizedBox(width: double.infinity, child: _bullets(s.point.prerequisites[s.basis]!, dot: AppColors.teal))),
                  const SectionHeader('常见误区'),
                  SoftCard(child: SizedBox(width: double.infinity, child: _bullets(s.point.misconceptions, dot: AppColors.orange))),
                  const SectionHeader('讲解提示'),
                  SoftCard(child: SizedBox(width: double.infinity, child: _bullets(s.point.tips, dot: AppColors.green))),
                  const SectionHeader('我的讲解提纲'),
                  const Text('用自己的话写下你打算怎么讲，不要照抄上面的资料。', style: AppText.footnote),
                  const SizedBox(height: 10),
                  SoftCard(
                    child: TextField(
                      controller: _outline,
                      minLines: 4,
                      maxLines: 8,
                      style: AppText.body,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: '例如：先讲协方差的定义，再讲独立，最后举反例……',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: PrimaryButton(
                label: _starting ? '正在连接…' : (ready ? '开始教学' : '先写下提纲（至少 10 个字）'),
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
