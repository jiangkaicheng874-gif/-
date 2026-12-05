import 'package:flutter/material.dart';

import 'xiaozhi.dart';

/// 全局悬浮的 AI 同学：跨页面常驻，可在底部区域左右/上下拖动
class FloatingXiaozhi extends StatefulWidget {
  const FloatingXiaozhi({super.key, this.onTap, this.bottom = 96, this.size = 92});

  final VoidCallback? onTap;
  final double bottom;
  final double size;

  @override
  State<FloatingXiaozhi> createState() => _FloatingXiaozhiState();
}

class _FloatingXiaozhiState extends State<FloatingXiaozhi> {
  /// 累计拖动量：x 向右为正、y 向上为正
  Offset _drag = Offset.zero;
  bool _dragging = false;
  double _travel = 0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxRight = (media.size.width - widget.size - 6).clamp(6.0, double.infinity).toDouble();
    final maxBottom = (media.size.height - widget.size - 6).clamp(6.0, double.infinity).toDouble();

    final right = (16 - _drag.dx).clamp(6.0, maxRight).toDouble();
    final bottom = (widget.bottom - _drag.dy).clamp(6.0, maxBottom).toDouble();

    return Positioned(
      right: right,
      bottom: bottom,
      child: GestureDetector(
        onTap: widget.onTap,
        onPanStart: (_) => setState(() {
          _dragging = true;
          _travel = 0;
        }),
        onPanUpdate: (details) => setState(() {
          _travel += details.delta.distance;
          _drag += Offset(details.delta.dx, -details.delta.dy);
        }),
        onPanEnd: (_) => setState(() => _dragging = false),
        child: RepaintBoundary(
          child: AnimatedScale(
            duration: const Duration(milliseconds: 140),
            scale: _dragging ? 1.06 : 1,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.bottomCenter,
              children: [
                Positioned(
                  bottom: 2,
                  child: Container(
                    width: widget.size * 0.5,
                    height: 8,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: _dragging ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                ),
                XiaozhiFloating(height: widget.size, mood: 0.35),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
