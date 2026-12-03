import 'dart:math' as math;

import 'package:flutter/material.dart';

const String kXiaozhiAsset = 'assets/images/xiaozhi.png';

/// 不懂同学形象（透明底 PNG，按高度等比缩放）
class XiaozhiImage extends StatelessWidget {
  const XiaozhiImage({super.key, this.height = 140, this.width});

  final double height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      kXiaozhiAsset,
      height: height,
      width: width,
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => Icon(Icons.image_not_supported_outlined, size: height * 0.5, color: const Color(0xFFC7C7CC)),
    );
  }
}

/// 圆形头像：裁到头部区域
class XiaozhiAvatar extends StatelessWidget {
  const XiaozhiAvatar({super.key, this.size = 44, this.background = const Color(0xFFE9F0FF)});

  final double size;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: ColoredBox(
          color: background,
          child: Image.asset(
            kXiaozhiAsset,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -0.55),
            filterQuality: FilterQuality.medium,
          ),
        ),
      ),
    );
  }
}

/// 像小火苗一样持续飘动的 AI 同学：
/// 四层运动叠加，周期互相错开，所以看不出循环
/// - 上下浮动（主节奏）
/// - 左右轻摇（旋转）
/// - 横向漂移（更慢，打破规律）
/// - 挤压拉伸（上升时略微变高变窄，像被托起来）
class XiaozhiFloating extends StatefulWidget {
  const XiaozhiFloating({
    super.key,
    this.height = 150,
    this.amplitude = 10,
    this.mood = 0.5,
    this.onTap,
  });

  final double height;
  final double amplitude;

  /// 0 = 还没学会（动得更欢），1 = 熟练（更沉稳）
  final double mood;

  final VoidCallback? onTap;

  @override
  State<XiaozhiFloating> createState() => _XiaozhiFloatingState();
}

class _XiaozhiFloatingState extends State<XiaozhiFloating> with TickerProviderStateMixin {
  late final AnimationController _float;
  late final AnimationController _sway;
  late final AnimationController _drift;
  late final AnimationController _tap;

  @override
  void initState() {
    super.initState();
    final calm = widget.mood.clamp(0.0, 1.0);
    _float = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (2600 + 700 * calm).round()),
    )..repeat(reverse: true);
    _sway = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (3600 + 900 * calm).round()),
    )..repeat(reverse: true);
    _drift = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (5400 + 1200 * calm).round()),
    )..repeat(reverse: true);
    _tap = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  }

  @override
  void dispose() {
    _float.dispose();
    _sway.dispose();
    _drift.dispose();
    _tap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        _tap.forward(from: 0);
        widget.onTap?.call();
      },
      behavior: HitTestBehavior.opaque,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: Listenable.merge([_float, _sway, _drift, _tap]),
          builder: (context, child) {
            final up = Curves.easeInOut.transform(_float.value) * 2 - 1; // -1..1
            final dy = -widget.amplitude * up;
            final dx = 5.0 * (Curves.easeInOut.transform(_drift.value) * 2 - 1);
            final angle = (0.050 - 0.020 * widget.mood) * (_sway.value * 2 - 1);

            final stretch = 1 + 0.055 * up;
            final squeeze = 1 - 0.038 * up;
            final bounce = 1 + 0.06 * math.sin(math.pi * _tap.value);

            return Transform.translate(
              offset: Offset(dx, dy),
              child: Transform.rotate(
                angle: angle,
                alignment: Alignment.bottomCenter,
                child: Transform(
                  alignment: Alignment.bottomCenter,
                  transform: Matrix4.diagonal3Values(squeeze * bounce, stretch * bounce, 1),
                  child: child,
                ),
              ),
            );
          },
          child: XiaozhiImage(height: widget.height),
        ),
      ),
    );
  }
}
