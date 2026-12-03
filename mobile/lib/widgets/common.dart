import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// 按压时轻微缩放的反馈
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap != null && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedOpacity(opacity: _down ? 0.85 : 1, duration: const Duration(milliseconds: 120), child: widget.child),
      ),
    );
  }
}

/// 圆角白色卡片（带柔和阴影）
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color = AppColors.card, this.gradient});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color color;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: gradient == null ? color : null,
          gradient: gradient,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 16, offset: Offset(0, 4))],
        ),
        child: child,
      ),
    );
  }
}

/// 宽屏断点：平板 / 横向大屏使用双栏布局
const double kWideBreakpoint = 760;

/// iOS 风格页面骨架：窄屏单列大标题，宽屏（平板）自动排成双栏
class LargeTitleScaffold extends StatelessWidget {
  const LargeTitleScaffold({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.wideLeft,
    this.wideRight,
    this.maxContentWidth,
    this.wideSingleColumn = false,
  });

  final String title;
  final List<Widget> children;
  final Widget? trailing;

  /// 窄屏（单列）时内容的最大宽度；为空则铺满
  final double? maxContentWidth;

  /// 宽屏也用单列（但标题与内容对齐到同一条边），适合内容块较少的页面
  final bool wideSingleColumn;

  /// 平板双栏布局的左栏 / 右栏内容
  final List<Widget>? wideLeft;
  final List<Widget>? wideRight;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final isWideScreen = MediaQuery.sizeOf(context).width >= kWideBreakpoint;
    final wide = isWideScreen && wideLeft != null && wideRight != null;

    final navBar = CupertinoSliverNavigationBar(
      largeTitle: Text(title),
      trailing: trailing,
      transitionBetweenRoutes: false,
      backgroundColor: AppColors.background.withValues(alpha: 0.85),
      border: null,
    );

    if (isWideScreen && wideSingleColumn) {
      // 宽屏单列：标题与内容共用同一条内容线，避免标题贴左、内容缩中间
      final maxWidth = maxContentWidth ?? 1080;
      return Scaffold(
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 18, 24, 8),
                    child: Row(
                      children: [
                        Expanded(child: Text(title, style: AppText.largeTitle.copyWith(fontSize: 32))),
                        if (trailing != null) trailing!,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 8, 24, bottom + 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < children.length; i++) FadeSlideIn(index: i, child: children[i]),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (!wide) {
      return Scaffold(
        body: CustomScrollView(
          slivers: [
            navBar,
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxContentWidth ?? double.infinity),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 4, 20, bottom + 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < children.length; i++) FadeSlideIn(index: i, child: children[i]),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget column(List<Widget> items, int offset) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) FadeSlideIn(index: i + offset, child: items[i]),
          ],
        );

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // 平板直接用固定大标题栏，避免折叠导航栏在宽屏下塌成小标题
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 16, 24, 6),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: AppText.largeTitle.copyWith(fontSize: 32))),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, 8, 24, bottom + 24),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: column(wideLeft!, 0)),
                      const SizedBox(width: 22),
                      Expanded(flex: 4, child: column(wideRight!, 8)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 列表进场动画：依次淡入上移
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delay = (index * 0.06).clamp(0.0, 0.5);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + (delay * 1000).round()),
      curve: Interval(delay / (0.42 + delay), 1, curve: Curves.easeOutCubic),
      builder: (_, t, c) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: c)),
      child: child,
    );
  }
}

/// 分组标题
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: AppText.title.copyWith(fontSize: 20)),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// iOS 设置页风格的彩色圆角图标
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.color = AppColors.blue, this.size = 32});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [Color.lerp(color, Colors.white, 0.18)!, color], begin: Alignment.topCenter, end: Alignment.bottomCenter),
        borderRadius: BorderRadius.circular(size * 0.26),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: Colors.white, size: size * 0.58),
    );
  }
}

/// 小知的头像
class StudentAvatar extends StatelessWidget {
  const StudentAvatar({super.key, this.size = 56, this.onDark = false});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: onDark ? Colors.white.withValues(alpha: 0.22) : null,
        border: onDark ? Border.all(color: Colors.white.withValues(alpha: 0.5), width: 1.5) : null,
        gradient: onDark ? null : const LinearGradient(colors: [Color(0xFF64D2FF), AppColors.blue], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      alignment: Alignment.center,
      child: Text('知', style: TextStyle(color: Colors.white, fontSize: size * 0.46, fontWeight: FontWeight.w700)),
    );
  }
}

/// iOS inset grouped 列表
class InsetGroup extends StatelessWidget {
  const InsetGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          children[i],
          if (i < children.length - 1) const Padding(padding: EdgeInsets.only(left: 60), child: Divider(height: 0.5, thickness: 0.5, color: AppColors.separator)),
        ],
      ]),
    );
  }
}

class GroupRow extends StatelessWidget {
  const GroupRow({super.key, required this.leading, required this.title, this.subtitle, this.trailing, this.onTap, this.enabled = true});

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            leading,
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: AppText.headline.copyWith(fontSize: 16)),
                if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle!, style: AppText.footnote)],
              ]),
            ),
            if (trailing != null) trailing!,
            if (onTap != null && enabled) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(CupertinoIcons.chevron_forward, size: 16, color: Color(0xFFC4C4C7))),
          ]),
        ),
      ),
    );
  }
}

/// 小标签
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = AppColors.blue});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Text(text, style: AppText.caption.copyWith(color: color, fontWeight: FontWeight.w600)),
    );
  }
}

/// 主按钮（iOS 风格大圆角实心按钮）
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.color = AppColors.blue, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: AppText.headline,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
            Text(label),
          ],
        ),
      ),
    );
  }
}

/// 进度条
class SoftProgress extends StatelessWidget {
  const SoftProgress({super.key, required this.value, this.color = AppColors.blue, this.track = AppColors.separator});

  final double value;
  final Color color;
  final Color track;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(100),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, v, child) => LinearProgressIndicator(
          value: v,
          minHeight: 8,
          backgroundColor: track,
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ),
    );
  }
}
