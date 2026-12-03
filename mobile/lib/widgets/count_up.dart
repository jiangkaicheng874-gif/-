import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 数字从 0 爬到目标值，用于报告页的数据展示
class CountUp extends StatelessWidget {
  const CountUp({
    super.key,
    required this.value,
    required this.style,
    this.suffix = '',
    this.suffixStyle,
    this.duration = const Duration(milliseconds: 900),
  });

  final num value;
  final TextStyle style;
  final String suffix;
  final TextStyle? suffixStyle;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => RichText(
        textAlign: TextAlign.center,
        text: TextSpan(
          children: [
            TextSpan(text: v.round().toString(), style: style),
            if (suffix.isNotEmpty)
              TextSpan(
                text: ' $suffix',
                style: suffixStyle ?? AppText.caption.copyWith(color: AppColors.secondary),
              ),
          ],
        ),
      ),
    );
  }
}
