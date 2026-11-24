import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pages/root_shell.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 全面屏边缘到边缘：内容一直绘制到系统导航条下方，避免系统自己画出一条黑边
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
  final AppState _state = AppState();

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: _state,
      child: MaterialApp(
        title: '不懂同学',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        builder: (context, child) => ColoredBox(color: AppColors.background, child: child ?? const SizedBox.shrink()),
        home: const RootShell(),
      ),
    );
  }
}
