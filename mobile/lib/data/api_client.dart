import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

  Future<Uint8List> audio(String path, Map<String, dynamic> options) async {
    try {
      return await _audio(path, options).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const ApiException(0, 'speech_timeout', '语音请求超时，可以重新播放。');
    } on IOException {
      throw const ApiException(0, 'speech_network', '无法连接语音服务。');
    } on FormatException {
      throw const ApiException(0, 'speech_response', '语音服务返回的数据不可读。');
    }
  }

  Future<Uint8List> _audio(String path, Map<String, dynamic> options) async {
    final sentToken = token;
    final req = await _client.postUrl(Uri.parse('$baseUrl$path'));
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    if (sentToken != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $sentToken');
    }
    req.add(utf8.encode(jsonEncode(options)));
    final res = await req.close();
    if (res.statusCode == 401 && sentToken != null && token == sentToken) {
      token = null;
      onUnauthorized?.call();
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res) {
      if (bytes.length + chunk.length > 2 * 1024 * 1024) {
        throw const FormatException('Audio size limit');
      }
      bytes.add(chunk);
    }
    if (res.statusCode == 200 &&
        res.headers.contentType?.mimeType == 'audio/mpeg') {
      return bytes.takeBytes();
    }
    final json = jsonDecode(utf8.decode(bytes.takeBytes()));
    final error =
        json is Map && json['error'] is Map ? json['error'] as Map : {};
    throw ApiException(res.statusCode, 'speech_failed',
        error['message']?.toString() ?? '语音暂不可用，文字消息仍然有效。');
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
