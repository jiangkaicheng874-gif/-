import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'home_page.dart';
import 'lessons_page.dart';
import 'profile_page.dart';
import 'reports_page.dart';

/// 底部标签栏外壳
class RootShell extends StatelessWidget {
  const RootShell({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      extendBody: true,
      body: IndexedStack(
        index: s.tab,
        children: const [HomePage(), LessonsPage(), ReportsPage(), ProfilePage()],
      ),
      bottomNavigationBar: CupertinoTabBar(
        currentIndex: s.tab,
        onTap: s.selectTab,
        activeColor: AppColors.blue,
        inactiveColor: AppColors.secondary,
        // 必须不透明：半透明会启用 BackdropFilter，在 Android（Impeller）屏幕边缘会出现黑边
        backgroundColor: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.separator.withValues(alpha: 0.6), width: 0.5)),
        iconSize: 26,
        items: const [
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.house), activeIcon: Icon(CupertinoIcons.house_fill), label: '首页'),
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.book), activeIcon: Icon(CupertinoIcons.book_fill), label: '授课'),
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.chart_bar), activeIcon: Icon(CupertinoIcons.chart_bar_fill), label: '报告'),
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.person_crop_circle), activeIcon: Icon(CupertinoIcons.person_crop_circle_fill), label: '小知'),
        ],
      ),
    );
  }
}
