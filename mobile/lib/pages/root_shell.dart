import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/floating_xiaozhi.dart';
import '../widgets/nickname_sheet.dart';
import '../widgets/xiaozhi.dart';
import 'home_page.dart';
import 'lessons_page.dart';
import 'profile_page.dart';
import 'reports_page.dart';

/// 导航外壳：窄屏（手机）用底部标签栏，宽屏（平板）用左侧边栏 + 双栏内容
class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  static const List<(IconData, IconData, String)> _tabMeta = [
    (CupertinoIcons.house, CupertinoIcons.house_fill, '首页'),
    (CupertinoIcons.book, CupertinoIcons.book_fill, '授课'),
    (CupertinoIcons.chart_bar, CupertinoIcons.chart_bar_fill, '报告'),
    (
      CupertinoIcons.person_crop_circle,
      CupertinoIcons.person_crop_circle_fill,
      '小知'
    ),
  ];

  static const List<Widget> _pages = [
    HomePage(),
    LessonsPage(),
    ReportsPage(),
    ProfilePage()
  ];

  @override
  void initState() {
    super.initState();
    // 登录后第一次进主界面，问一次昵称
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAskNickname());
  }

  Future<void> _maybeAskNickname() async {
    if (!mounted || AuthScope.maybeOf(context) == null) return;
    var profile = AiProfileScope.of(context);
    if (!profile.loaded) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      profile = AiProfileScope.of(context);
    }
    if (!profile.needsNaming) return;
    await showNicknameSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final nickname = AiProfileScope.of(context).nickname;
    final tabs = <(IconData, IconData, String)>[
      _tabMeta[0],
      _tabMeta[1],
      _tabMeta[2],
      (_tabMeta[3].$1, _tabMeta[3].$2, nickname),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= kWideBreakpoint;
        if (!isWide) {
          return Scaffold(
            backgroundColor: AppColors.background,
            extendBody: true,
            body: Stack(
              children: [
                IndexedStack(index: s.tab, children: _pages),
                // 悬浮的 AI 同学：跨 tab 常驻
                FloatingXiaozhi(bottom: 88, onTap: () => s.selectTab(3)),
              ],
            ),
            bottomNavigationBar: CupertinoTabBar(
              currentIndex: s.tab,
              onTap: s.selectTab,
              activeColor: AppColors.blue,
              inactiveColor: AppColors.secondary,
              // 必须不透明：半透明会启用 BackdropFilter，在 Android（Impeller）屏幕边缘会出现黑边
              backgroundColor: AppColors.card,
              border: Border(
                  top: BorderSide(
                      color: AppColors.separator.withValues(alpha: 0.6),
                      width: 0.5)),
              iconSize: 26,
              items: [
                for (final (icon, activeIcon, label) in tabs)
                  BottomNavigationBarItem(
                      icon: Icon(icon),
                      activeIcon: Icon(activeIcon),
                      label: label),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: AppColors.background,
          body: Row(
            children: [
              _Sidebar(selected: s.tab, onSelect: s.selectTab, tabs: tabs),
              Expanded(
                child: Stack(
                  children: [
                    IndexedStack(index: s.tab, children: _pages),
                    FloatingXiaozhi(bottom: 20, onTap: () => s.selectTab(3)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 平板侧边栏：类似 iPadOS 的竖向导航
class _Sidebar extends StatelessWidget {
  const _Sidebar(
      {required this.selected, required this.onSelect, required this.tabs});

  final int selected;
  final ValueChanged<int> onSelect;
  final List<(IconData, IconData, String)> tabs;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final profile = AiProfileScope.of(context);
    return Container(
      width: 252,
      decoration: const BoxDecoration(
        color: AppColors.card,
        border:
            Border(right: BorderSide(color: AppColors.separator, width: 0.5)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Text('不懂同学',
                    style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                        color: AppColors.label)),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 0, 8, 18),
                child: Text('AI 主动学习系统', style: AppText.footnote),
              ),
              for (var i = 0; i < tabs.length; i++)
                _SidebarItem(
                  icon: tabs[i].$1,
                  activeIcon: tabs[i].$2,
                  label: tabs[i].$3,
                  selected: selected == i,
                  onTap: () => onSelect(i),
                ),
              const Spacer(),
              SoftCard(
                onTap: () => onSelect(3),
                color: AppColors.background,
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  XiaozhiAvatar(size: 42),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(profile.nickname,
                              style: AppText.headline.copyWith(fontSize: 16)),
                          const SizedBox(height: 2),
                          Text(
                              s.onlineTeaching
                                  ? '可教 AI 同学'
                                  : '等级 Lv.${s.level} · 演示',
                              style: AppText.caption),
                        ]),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              const Padding(
                padding: EdgeInsets.only(left: 8),
                child: Text('V0.3', style: AppText.caption),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem(
      {required this.icon,
      required this.activeIcon,
      required this.label,
      required this.selected,
      required this.onTap});

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.blue.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(children: [
            Icon(selected ? activeIcon : icon,
                size: 21,
                color: selected ? AppColors.blue : AppColors.secondary),
            const SizedBox(width: 12),
            Text(
              label,
              style: AppText.headline.copyWith(
                  fontSize: 16,
                  color: selected ? AppColors.blue : AppColors.label),
            ),
          ]),
        ),
      ),
    );
  }
}
