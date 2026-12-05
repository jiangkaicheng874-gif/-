import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/teaching_api.dart';
import 'pages/login_page.dart';
import 'pages/root_shell.dart';
import 'pages/server_connection_page.dart';
import 'pages/teacher_home_page.dart';
import 'state/ai_profile_state.dart';
import 'state/app_state.dart';
import 'state/auth_state.dart';
import 'theme/app_theme.dart';
import 'widgets/xiaozhi.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
  final _profile = AiProfileState()..load();
  final _offline = AppState();
  GlobalKey<NavigatorState> _navigator = GlobalKey<NavigatorState>();
  TeachingApi? _api;
  AuthState? _auth;
  AppState? _student;
  int? _userId;

  @override
  void initState() {
    super.initState();
    _attach(widget.api ?? (_url.isEmpty ? null : TeachingApi(_url)));
  }

  void _attach(TeachingApi? api) {
    _api = api;
    if (api == null) return;
    _student = AppState(api: api, ownsApi: false);
    _auth = AuthState(api: api.transport, onServerSettings: _chooseServer)
      ..addListener(_accountChanged)
      ..restore();
  }

  void _chooseServer() => _switchTo(null);

  void _switchTo(TeachingApi? api) {
    final previousStudent = _student;
    final previousAuth = _auth;
    final previousApi = _api;
    previousAuth?.removeListener(_accountChanged);
    setState(() {
      _student = null;
      _auth = null;
      _userId = null;
      _navigator = GlobalKey<NavigatorState>();
      _attach(api);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      previousAuth?.dispose();
      previousStudent?.dispose();
      previousApi?.close();
    });
  }

  void _accountChanged() {
    final next = _auth?.user?.id;
    if (next == _userId || !mounted) return;
    final previous = _student;
    setState(() {
      _userId = next;
      _student = AppState(api: _api, ownsApi: false);
    });
    if (next == null)
      _navigator.currentState?.popUntil((route) => route.isFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) => previous?.dispose());
  }

  @override
  void dispose() {
    _auth?.removeListener(_accountChanged);
    _auth?.dispose();
    _student?.dispose();
    _api?.close();
    _profile.dispose();
    _offline.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = _auth;
    final Widget home;
    if (auth != null) {
      home = const _AuthGate();
    } else if (Platform.isAndroid && kDebugMode) {
      home = ServerConnectionPage(
          onConnect: (uri) => _switchTo(TeachingApi(uri.toString())));
    } else {
      home = const RootShell();
    }
    final material = MaterialApp(
      navigatorKey: _navigator,
      title: '不懂同学',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      builder: (context, child) => ColoredBox(
          color: AppColors.background, child: child ?? const SizedBox.shrink()),
      home: home,
    );
    return AiProfileScope(
      state: _profile,
      child: AppScope(
        state: _student ?? _offline,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: appOverlayStyle,
          child:
              auth == null ? material : AuthScope(state: auth, child: material),
        ),
      ),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    if (auth.restoring) {
      return const Scaffold(body: Center(child: XiaozhiImage(height: 116)));
    }
    if (!auth.isLoggedIn) return const LoginPage();
    return auth.isTeacher ? const TeacherHomePage() : const RootShell();
  }
}
