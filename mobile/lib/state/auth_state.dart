import 'package:flutter/widgets.dart';

import '../data/api_client.dart';
import '../data/api_models.dart';
import '../data/session_store.dart';

/// 登录态：令牌、当前用户、角色分流。
class AuthState extends ChangeNotifier {
  AuthState({required this.api, this.onServerSettings, SessionStore? store})
      : _store = store ?? SessionStore() {
    api.onUnauthorized = _handleExpired;
  }

  final ApiClient api;
  final VoidCallback? onServerSettings;
  final SessionStore _store;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    api.onUnauthorized = null;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  ApiUser? user;
  bool restoring = true;
  bool busy = false;
  String? errorMessage;

  /// 非输入类提示，例如“登录已过期”
  String? noticeMessage;

  bool get isLoggedIn => user != null;
  bool get isTeacher => user?.isTeacher ?? false;

  /// 启动时恢复登录态；令牌失效则静默清除
  Future<void> restore() async {
    try {
      final saved = await _store.load(api.baseUrl);
      if (saved != null && saved.baseUrl == api.baseUrl && !_disposed) {
        api.token = saved.token;
        try {
          final data = await api.get('/auth/me');
          user = ApiUser.fromJson(data as Map<String, dynamic>);
        } on ApiException {
          api.token = null;
          if (!_disposed) await _store.clear(api.baseUrl);
        }
      }
    } catch (_) {
      // 恢复失败不阻塞启动，当作未登录
    } finally {
      restoring = false;
      notifyListeners();
    }
  }

  Future<bool> login(String username, String password) async {
    if (busy) return false;
    busy = true;
    errorMessage = null;
    noticeMessage = null;
    notifyListeners();
    try {
      final data = await api.post('/auth/login', body: {
        'username': username.trim(),
        'password': password,
      });
      if (_disposed) return false;
      final map = data as Map<String, dynamic>;
      final token = parseString(map['access_token']);
      final parsed = ApiUser.fromJson(map['user'] as Map<String, dynamic>);
      if (token.isEmpty) {
        errorMessage = '服务器未返回令牌。';
        return false;
      }
      api.token = token;
      user = parsed;
      await _store.save(token: token, baseUrl: api.baseUrl);
      return true;
    } on ApiException catch (e) {
      errorMessage = switch (e.code) {
        'invalid_credentials' => '用户名或密码错误。',
        'invalid_request' => '请填写用户名和密码。',
        _ => e.message,
      };
      return false;
    } catch (_) {
      errorMessage = '登录失败，请稍后重试。';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    try {
      await api.post('/auth/logout');
    } catch (_) {
      // 令牌已失效也照样清本地
    }
    api.token = null;
    user = null;
    errorMessage = null;
    await _store.clear(api.baseUrl);
    notifyListeners();
  }

  void clearError() {
    if (errorMessage == null) return;
    errorMessage = null;
    notifyListeners();
  }

  void _handleExpired() {
    if (user == null) return;
    user = null;
    api.token = null;
    noticeMessage = '登录已过期，请重新登录。';
    _store.clear(api.baseUrl);
    notifyListeners();
  }
}

class AuthScope extends InheritedNotifier<AuthState> {
  const AuthScope({super.key, required AuthState state, required super.child})
      : super(notifier: state);

  static AuthState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthScope>()?.notifier;

  static AuthState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AuthScope>();
    assert(scope != null, 'AuthScope 未挂载在组件树上');
    return scope!.notifier!;
  }
}
