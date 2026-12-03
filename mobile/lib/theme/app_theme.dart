import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// iOS 风格配色（参考 Apple Human Interface Guidelines 系统色）
class AppColors {
  static const background = Color(0xFFF2F2F7);
  static const card = Color(0xFFFFFFFF);
  static const label = Color(0xFF1C1C1E);
  static const secondary = Color(0xFF8E8E93);
  static const separator = Color(0xFFE5E5EA);
  static const blue = Color(0xFF007AFF);
  static const green = Color(0xFF34C759);
  static const orange = Color(0xFFFF9500);
  static const red = Color(0xFFFF3B30);
  static const purple = Color(0xFFAF52DE);
  static const teal = Color(0xFF30B0C7);
}

/// 字体层级
class AppText {
  static const largeTitle = TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: 0.37, height: 1.15, color: AppColors.label);
  static const title = TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 0.35, height: 1.2, color: AppColors.label);
  static const headline = TextStyle(fontSize: 17, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.label);
  static const body = TextStyle(fontSize: 17, fontWeight: FontWeight.w400, height: 1.45, color: AppColors.label);
  static const callout = TextStyle(fontSize: 15, fontWeight: FontWeight.w400, height: 1.4, color: AppColors.label);
  static const footnote = TextStyle(fontSize: 13, fontWeight: FontWeight.w400, height: 1.35, color: AppColors.secondary);
  static const caption = TextStyle(fontSize: 12, fontWeight: FontWeight.w500, height: 1.3, color: AppColors.secondary);
}

/// 系统栏样式。
/// 导航条给不透明白色而不是透明：部分国产系统（MIUI / HyperOS）手势导航会把透明导航条画成黑色，
/// 直接给白色则无论系统是否忽略该设置，底部都不会出现黑条。
/// 图标用深色，配合白色底才是清晰的手势条颜色。
const SystemUiOverlayStyle appOverlayStyle = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.white,
  systemNavigationBarDividerColor: Colors.white,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

class AppTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.blue,
        brightness: Brightness.light,
      ).copyWith(primary: AppColors.blue, surface: AppColors.card),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: AppText.headline,
        iconTheme: IconThemeData(color: AppColors.blue),
        systemOverlayStyle: appOverlayStyle,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
    );
  }
}
