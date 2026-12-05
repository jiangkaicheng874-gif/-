import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.code, this.message);
  final int statusCode;
  final String code;
  final String message;
  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({required String baseUrl, HttpClient? client})
      : baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), ''),
        _client = client ?? HttpClient();

  final String baseUrl;
  final HttpClient _client;
  String? token;
  void Function()? onUnauthorized;

  void close() => _client.close(force: true);

  Future<dynamic> get(String path, {Map<String, String>? query}) =>
      request('GET', path, query: query);
  Future<dynamic> post(String path, {Object? body}) =>
      request('POST', path, body: body);
  Future<dynamic> put(String path, {Object? body}) =>
      request('PUT', path, body: body);

  Future<dynamic> request(String method, String path,
      {Object? body, Map<String, String>? query}) async {
    try {
      return await _exchange(method, path, body, query)
          .timeout(const Duration(seconds: 40));
    } on TimeoutException {
      throw const ApiException(0, 'timeout', '请求超时，请用原内容重试。');
    } on IOException {
      throw const ApiException(0, 'unavailable', '无法连接教学服务，请检查网络后重试。');
    } on FormatException {
      throw const ApiException(0, 'invalid_response', '教学服务返回了无法识别的结果。');
    }
  }

  Future<dynamic> _exchange(String method, String path, Object? body,
      Map<String, String>? query) async {
    final sentToken = token;
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final request = await _client.openUrl(method, uri);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (sentToken != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $sentToken');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close();
    final status = response.statusCode;
    if (status == 401 && sentToken != null && token == sentToken) {
      token = null;
      onUnauthorized?.call();
    }
    if (status == 204) return null;
    final decoded = jsonDecode(await utf8.decoder.bind(response).join());
    if (decoded is! Map<String, dynamic>) throw const FormatException();
    if (status >= 200 && status < 300 && decoded.containsKey('data')) {
      return decoded['data'];
    }
    final raw = decoded['error'];
    final error = raw is Map ? raw : const {};
    throw ApiException(status, (error['code'] ?? 'http_error').toString(),
        (error['message'] ?? '教学服务暂不可用。').toString());
  }
}
