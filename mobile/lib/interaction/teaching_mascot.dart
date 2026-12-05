import 'dart:io';

import 'package:flutter/material.dart';

import '../widgets/xiaozhi.dart';

enum TeachingMood { idle, listening, thinking, speaking, failed }

class TeachingMascot extends StatefulWidget {
  const TeachingMascot(
      {super.key,
      required this.mood,
      required this.nickname,
      required this.reduceMotion});
  final TeachingMood mood;
  final String nickname;
  final bool reduceMotion;
  @override
  State<TeachingMascot> createState() => _TeachingMascotState();
}

class _TeachingMascotState extends State<TeachingMascot>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1450));

  void _sync() {
    if (!Platform.isAndroid ||
        widget.reduceMotion ||
        MediaQuery.disableAnimationsOf(context) ||
        widget.mood == TeachingMood.failed) {
      _animation.stop();
      return;
    }
    _animation.duration = switch (widget.mood) {
      TeachingMood.speaking => const Duration(milliseconds: 320),
      TeachingMood.listening => const Duration(milliseconds: 580),
      TeachingMood.thinking => const Duration(milliseconds: 820),
      _ => const Duration(milliseconds: 1450),
    };
    _animation.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(TeachingMascot old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood || old.reduceMotion != widget.reduceMotion)
      _sync();
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (caption, indicator) = switch (widget.mood) {
      TeachingMood.listening => ('正在听', Icons.mic_none),
      TeachingMood.thinking => ('正在思考', Icons.more_horiz),
      TeachingMood.speaking => ('正在朗读', Icons.graphic_eq),
      TeachingMood.failed => ('等待重试', Icons.info_outline),
      TeachingMood.idle => ('准备就绪', Icons.circle_outlined),
    };
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      ScaleTransition(
        scale: Tween<double>(
                begin: 1, end: widget.mood == TeachingMood.idle ? 1.06 : 1.12)
            .animate(
                CurvedAnimation(parent: _animation, curve: Curves.easeInOut)),
        child: const XiaozhiAvatar(size: 28),
      ),
      const SizedBox(width: 8),
      Icon(indicator, size: 14),
      const SizedBox(width: 4),
      Flexible(
          child: Text('${widget.nickname} · $caption',
              overflow: TextOverflow.ellipsis)),
    ]);
  }
}
