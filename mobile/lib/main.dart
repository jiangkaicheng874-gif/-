import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pages/login_page.dart';
import 'pages/root_shell.dart';
import 'pages/teacher_home_page.dart';
import 'state/ai_profile_state.dart';
import 'state/app_state.dart';
import 'state/auth_state.dart';
import 'theme/app_theme.dart';
import 'widgets/xiaozhi.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 内容绘制到系统栏下方，系统栏本身用透明/白色，不让系统画黑底
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(appOverlayStyle);
  runApp(const BudongApp());
}

class BudongApp extends StatefulWidget {
  const BudongApp({super.key});

  @override
  State<BudongApp> createState() => _BudongAppState();
}

class _BudongAppState extends State<BudongApp> {
  final AppState _appState = AppState();
  final AiProfileState _aiProfile = AiProfileState()..load();
  late final AuthState _authState = AuthState()..restore();

  @override
  void dispose() {
    _appState.dispose();
    _aiProfile.dispose();
    _authState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AiProfileScope(
      state: _aiProfile,
      child: AuthScope(
        state: _authState,
        child: AppScope(
          state: _appState,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: appOverlayStyle,
            child: MaterialApp(
              title: '不懂同学',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              builder: (context, child) =>
                  ColoredBox(color: AppColors.background, child: child ?? const SizedBox.shrink()),
              home: const _AuthGate(),
            ),
          ),
        ),
      ),
    );
  }
}

/// 按登录态与角色决定首屏：恢复中 → 启动页；未登录 → 登录页；教师 → 教师端；学生 → 四 Tab
class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final Widget page;
    if (auth.restoring) {
      page = const _SplashPage();
    } else if (!auth.isLoggedIn) {
      page = const LoginPage(key: ValueKey('login'));
    } else if (auth.isTeacher) {
      page = const TeacherHomePage(key: ValueKey('teacher'));
    } else {
      page = const RootShell(key: ValueKey('student'));
    }
    return AnimatedSwitcher(duration: const Duration(milliseconds: 280), child: page);
  }
}

class _SplashPage extends StatelessWidget {
  const _SplashPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            XiaozhiImage(height: 116),
            SizedBox(height: 20),
            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
          ],
        ),
      ),
    );
  }
}
