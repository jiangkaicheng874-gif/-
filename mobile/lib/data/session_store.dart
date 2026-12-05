import 'package:shared_preferences/shared_preferences.dart';

class StoredSession {
  const StoredSession({required this.token, required this.baseUrl});
  final String token;
  final String baseUrl;
}

/// This storage is endpoint scoped. Switching servers never forwards the old token.
class SessionStore {
  String _key(String endpoint) => 'auth.token.$endpoint';

  Future<void> save({required String token, required String baseUrl}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(baseUrl), token);
  }

  Future<StoredSession?> load(String baseUrl) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_key(baseUrl));
    return token == null ? null : StoredSession(token: token, baseUrl: baseUrl);
  }

  Future<void> clear(String baseUrl) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(baseUrl));
  }
}
