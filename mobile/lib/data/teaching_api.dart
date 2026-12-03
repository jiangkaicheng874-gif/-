import 'dart:async';
import 'dart:convert';
import 'dart:io';

class TeachingApiError implements Exception {
  const TeachingApiError(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

/// Only talks to Flask. Model keys and Agent credentials never enter the app.
class TeachingApi {
  TeachingApi(String baseUrl, {HttpClient? client})
      : _base = baseUrl.replaceFirst(RegExp(r'/+$'), ''),
        _client = client ?? HttpClient();

  final String _base;
  final HttpClient _client;
  String? _token;
  bool get isSignedIn => _token != null;

  void close() => _client.close(force: true);

  Future<dynamic> _call(String method, String path,
      [Map<String, dynamic>? body]) async {
    try {
      return await _exchange(method, path, body)
          .timeout(const Duration(seconds: 40));
    } on TimeoutException {
      throw const TeachingApiError('timeout', '请求超时，请用原内容重试。');
    } on IOException {
      throw const TeachingApiError('unavailable', '无法连接教学服务，请检查网络后重试。');
    } on FormatException {
      throw const TeachingApiError('invalid_response', '教学服务返回了无法识别的结果。');
    }
  }

  Future<dynamic> _exchange(
      String method, String path, Map<String, dynamic>? body) async {
    final request = await _client.openUrl(method, Uri.parse('$_base$path'));
    request.followRedirects = false;
    final token = _token;
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close();
    final data = jsonDecode(await utf8.decoder.bind(response).join());
    if (data is! Map<String, dynamic>) throw const FormatException();
    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        data.containsKey('data')) {
      return data['data'];
    }
    final error = data['error'];
    if (response.statusCode == 401) _token = null;
    throw TeachingApiError(
      error is Map && error['code'] is String
          ? error['code'] as String
          : 'http_error',
      error is Map && error['message'] is String
          ? error['message'] as String
          : '教学服务暂不可用。',
    );
  }

  Future<void> signIn(String username, String password) async {
    final result = await _call(
        'POST', '/auth/login', {'username': username, 'password': password});
    if (result['user']['role'] != 'student') {
      throw const TeachingApiError('wrong_role', '请使用学生账号。');
    }
    _token = result['access_token'] as String;
  }

  Future<List> assignments() async =>
      await _call('GET', '/assignments') as List;

  Future<int> startPractice(
      String topic, String requirements, String basis, String requestId) async {
    final result = await _call('POST', '/practice/sessions', {
      'topic': topic,
      'requirements': requirements,
      'basis': basis,
      'request_id': requestId,
    });
    return result['id'] as int;
  }

  Future<Map?> knowledge(int session, {bool initialize = false}) async =>
      await _call(initialize ? 'POST' : 'GET', '/sessions/$session/knowledge')
          as Map?;

  Future<int> assignmentFor(String point) async {
    final result = await _call('GET', '/assignments') as List;
    for (final assignment in result) {
      if (assignment['knowledge_point_id'] == point) {
        return assignment['id'] as int;
      }
    }
    throw const TeachingApiError('missing_assignment', '没有找到老师发布的对应作业。');
  }

  Future<void> savePlan(int assignment, String content) async {
    await _call(
        'PUT', '/assignments/$assignment/lesson-plan', {'content': content});
  }

  Future<int> start(int assignment, String basis) async {
    final result = await _call(
        'POST', '/assignments/$assignment/sessions', {'basis': basis});
    return result['id'] as int;
  }

  Future<List> history(int session) async =>
      await _call('GET', '/sessions/$session/messages') as List;

  Future<List> send(int session, String id, String text) async => await _call(
      'POST',
      '/sessions/$session/messages',
      {'request_id': id, 'text': text}) as List;

  Future<Map> hint(int session, String id) async =>
      await _call('POST', '/sessions/$session/hints', {'request_id': id})
          as Map;

  Future<void> finish(int session) async =>
      await _call('POST', '/sessions/$session/finish');

  Future<String> evaluation(int session) async {
    final result = await _call('POST', '/sessions/$session/evaluation');
    return result['text'] as String;
  }
}
