import 'dart:io';

import 'api_client.dart';

class TeachingApiError implements Exception {
  const TeachingApiError(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

/// Teaching operations and the classwork repository share one API client and token.
class TeachingApi {
  TeachingApi(String baseUrl, {HttpClient? client})
      : transport = ApiClient(baseUrl: baseUrl, client: client);

  final ApiClient transport;
  bool get isSignedIn => transport.token != null;

  void close() => transport.close();

  Future<dynamic> _call(String method, String path,
      [Map<String, dynamic>? body]) async {
    try {
      return await transport.request(method, path, body: body);
    } on ApiException catch (error) {
      throw TeachingApiError(error.code, error.message);
    }
  }

  Future<void> signIn(String username, String password) async {
    final result = await _call(
        'POST', '/auth/login', {'username': username, 'password': password});
    if (result['user']['role'] != 'student') {
      throw const TeachingApiError('wrong_role', '请使用学生账号。');
    }
    transport.token = result['access_token'] as String;
  }

  Future<List> assignments() async =>
      await _call('GET', '/assignments') as List;

  Future<int> startPractice(
      String topic, String requirements, String basis, String requestId,
      {String outline = ''}) async {
    final result = await _call('POST', '/practice/sessions', {
      'topic': topic,
      'requirements': requirements,
      if (outline.isNotEmpty) 'lesson_plan': outline,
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

  Future<List<Map<String, dynamic>>> sessions(String status) async {
    try {
      final data =
          await transport.get('/sessions', query: {'status': status}) as List;
      return data.cast<Map<String, dynamic>>();
    } on ApiException catch (error) {
      throw TeachingApiError(error.code, error.message);
    }
  }

  Future<List> history(int session) async =>
      await _call('GET', '/sessions/$session/messages') as List;

  Future<List> send(int session, String id, String text) =>
      sendQuoted(session, id, text, null);

  Future<List> sendQuoted(int session, String id, String text, int? quoteId) =>
      _send(session, id, text, quoteId);

  Future<List> sendBoard(int session, String id, String text, int? quoteId,
          Map<String, Object?> board) async =>
      await _call('POST', '/sessions/$session/messages', {
        'request_id': id,
        'text': text,
        if (quoteId != null) 'quote_message_id': quoteId,
        'board': board,
      }) as List;

  Future<Map> board(int session, int message, {required bool preview}) async =>
      await transport.get('/sessions/$session/messages/$message/board',
          query: preview ? const {'preview': '1'} : null) as Map;

  Future<List> _send(int session, String id, String text, int? quoteId) async =>
      await _call('POST', '/sessions/$session/messages', {
        'request_id': id,
        'text': text,
        if (quoteId != null) 'quote_message_id': quoteId,
      }) as List;

  Future<Map> reference(int session) async =>
      await _call('GET', '/sessions/$session/reference') as Map;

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
