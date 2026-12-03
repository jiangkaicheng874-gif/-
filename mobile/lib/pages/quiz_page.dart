import 'package:flutter/material.dart';

import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class _Q {
  const _Q(this.question, this.options, this.answer, this.explain);
  final String question;
  final List<String> options;
  final int answer;
  final String explain;
}

const _questions = [
  _Q('Cov(X,Y)=0 意味着什么？', ['X 与 Y 独立', 'E(XY)=E(X)E(Y)', 'X 与 Y 没有任何关系'], 1, '协方差为零只是关于期望的等式。'),
  _Q('X 在 {−1,0,1} 上均匀分布，Y=X²，则：', ['Cov=0 且独立', 'Cov≠0', 'Cov=0 但不独立'], 2, 'E(XY)=E(X³)=0=E(X)E(Y)，但 Y 由 X 决定。'),
  _Q('以下哪种情形下，不相关等价于独立？', ['X、Y 各自服从正态分布', '(X,Y) 服从联合正态分布', '任何连续分布'], 1, '必须是联合正态，仅边缘正态不够。'),
];

/// 用户独立测试：只评估用户本人的掌握，不提供提示
class QuizPage extends StatefulWidget {
  const QuizPage({super.key});

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  final Map<int, int> _picked = {};
  bool _submitted = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final nickname = AiProfileScope.of(context).nickname;
    final correct = _picked.entries.where((e) => _questions[e.key].answer == e.value).length;
    return Scaffold(
      appBar: AppBar(title: const Text('独立测试')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            Text('本测试只评估你自己，结果不会影响$nickname。', style: AppText.footnote),
            for (var i = 0; i < _questions.length; i++) ...[
              SectionHeader('第 ${i + 1} 题'),
              SoftCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_questions[i].question, style: AppText.headline),
                  const SizedBox(height: 8),
                  for (var j = 0; j < _questions[i].options.length; j++)
                    _Option(
                      text: _questions[i].options[j],
                      selected: _picked[i] == j,
                      state: !_submitted ? null : (j == _questions[i].answer ? true : (_picked[i] == j ? false : null)),
                      onTap: _submitted ? null : () => setState(() => _picked[i] = j),
                    ),
                  if (_submitted) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_questions[i].explain, style: AppText.footnote)),
                ]),
              ),
            ],
            const SizedBox(height: 24),
            if (_submitted)
              SoftCard(
                color: AppColors.green.withValues(alpha: 0.1),
                child: Text('得分 ${(correct / _questions.length * 100).round()} 分（答对 $correct/${_questions.length}）', style: AppText.headline),
              ),
            const SizedBox(height: 12),
            PrimaryButton(
              label: _submitted ? '返回报告' : '提交答案',
              onPressed: _picked.length < _questions.length && !_submitted
                  ? null
                  : () {
                      if (_submitted) {
                        Navigator.pop(context);
                      } else {
                        setState(() => _submitted = true);
                        s.submitUserTest((correct / _questions.length * 100).round());
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.text, required this.selected, required this.state, required this.onTap});

  final String text;
  final bool selected;
  final bool? state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = state == true ? AppColors.green : (state == false ? AppColors.red : (selected ? AppColors.blue : AppColors.separator));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: color, width: selected || state != null ? 2 : 1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(text, style: AppText.callout),
        ),
      ),
    );
  }
}
