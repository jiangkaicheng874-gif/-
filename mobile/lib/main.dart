import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/teaching_api.dart';
import 'pages/root_shell.dart';
import 'pages/server_connection_page.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 内容绘制到系统栏下方，系统栏本身用透明/白色，不让系统画黑底
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(appOverlayStyle);
  runApp(const BudongApp());
}

class BudongApp extends StatefulWidget {
  const BudongApp({super.key, this.api});

  final TeachingApi? api;

  @override
  State<BudongApp> createState() => _BudongAppState();
}

class _BudongAppState extends State<BudongApp> {
  static const _url = String.fromEnvironment('TEACHING_API_BASE_URL');
  String? _connectedUrl;
  late AppState _state = AppState(
    api: widget.api ?? (_url.isEmpty ? null : TeachingApi(_url)),
  );

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: _state,
      // 用 AnnotatedRegion 锁定系统栏样式，避免被子页面的默认样式覆盖成黑色导航条
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: appOverlayStyle,
        child: MaterialApp(
          title: '不懂同学',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          builder: (context, child) => ColoredBox(
              color: AppColors.background,
              child: child ?? const SizedBox.shrink()),
          home: widget.api == null &&
                  Platform.isAndroid &&
                  kDebugMode &&
                  _url.isEmpty
              ? Builder(
                  builder: (context) => ServerConnectionPage(onConnect: (uri) {
                        final url = uri.toString();
                        if (_connectedUrl != url) {
                          final previous = _state;
                          setState(() {
                            _connectedUrl = url;
                            _state = AppState(api: TeachingApi(url));
                          });
                          WidgetsBinding.instance
                              .addPostFrameCallback((_) => previous.dispose());
                        }
                        Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => const RootShell()));
                      }))
              : const RootShell(),
        ),
      ),
    );
  }
}
