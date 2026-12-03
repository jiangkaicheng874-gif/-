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
                label: ready ? '开始教学' : '先写下提纲（至少 10 个字）',
                icon: Icons.record_voice_over_outlined,
                onPressed: ready
                    ? () {
                        FocusScope.of(context).unfocus();
                        s.startSession();
                        Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => const TeachPage()));
                      }
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
