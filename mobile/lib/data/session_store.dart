import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class StoredSession {
  const StoredSession({required this.token, required this.user, this.baseUrl});

  final String token;
  final Map<String, dynamic> user;
  final String? baseUrl;
}

/// 本地会话存储：令牌、用户信息、服务器地址。
class SessionStore {
  static const String _tokenKey = 'auth.token';
  static const String _userKey = 'auth.user';
  static const String _baseUrlKey = 'api.baseUrl';

  Future<void> save({required String token, required Map<String, dynamic> user, String? baseUrl}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
    await prefs.setString(_userKey, jsonEncode(user));
    if (baseUrl != null && baseUrl.isNotEmpty) {
      await prefs.setString(_baseUrlKey, baseUrl);
    }
  }

  Future<StoredSession?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenKey);
    if (token == null || token.isEmpty) return null;

    var user = <String, dynamic>{};
    final rawUser = prefs.getString(_userKey);
    if (rawUser != null && rawUser.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawUser);
        if (decoded is Map<String, dynamic>) user = decoded;
      } catch (_) {
        // 缓存损坏就当没有，交给 /auth/me 重新拉
      }
    }
    return StoredSession(token: token, user: user, baseUrl: prefs.getString(_baseUrlKey));
  }

  Future<String?> loadBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_baseUrlKey);
  }

  Future<void> saveBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_baseUrlKey, url);
  }

  /// 只清登录态，保留服务器地址，方便切账号调试
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_userKey);
  }
}
