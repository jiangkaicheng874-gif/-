import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// 后端统一错误结构：{"error": {"code": "...", "message": "..."}}
class ApiException implements Exception {
  ApiException(this.statusCode, this.code, this.message);

  /// HTTP 状态码；0 表示根本没连上（超时 / 拒绝 / DNS）
  final int statusCode;
  final String code;
  final String message;

  bool get isUnauthorized => statusCode == 401;
  bool get isNetwork => statusCode == 0;

  @override
  String toString() => 'ApiException($statusCode, $code, $message)';
}

/// 后端接口客户端。
///
/// 约定：
/// - 所有成功响应的业务数据都包在 `{"data": ...}` 里，这里直接返回 `data`
/// - 所有失败响应都是 `{"error": {"code", "message"}}`，这里抛 [ApiException]
/// - 204 无响应体时返回 `null`
class ApiClient {
  ApiClient({String? baseUrl}) : baseUrl = baseUrl ?? defaultBaseUrl;

  /// Android 模拟器里 127.0.0.1 指模拟器自己，必须用 10.0.2.2 访问宿主机。
  /// Web（浏览器预览）直接用 127.0.0.1。
  static const String emulatorBaseUrl = 'http://10.0.2.2:8000/api/v1';
  static const String localBaseUrl = 'http://127.0.0.1:8000/api/v1';

  static String get defaultBaseUrl =>
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ? emulatorBaseUrl : localBaseUrl;

  String baseUrl;
  String? token;

  /// 令牌失效时回调（由 AuthState 注册，用来踢回登录页）
  void Function()? onUnauthorized;

  final http.Client _client = http.Client();

  Future<dynamic> get(String path, {Map<String, String>? query}) => _send('GET', path, query: query);

  Future<dynamic> post(String path, {Object? body}) => _send('POST', path, body: body);

  Future<dynamic> put(String path, {Object? body}) => _send('PUT', path, body: body);

  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(String method, String path, {Object? body, Map<String, String>? query}) async {
    final uri = Uri.parse('$baseUrl$path').replace(
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );
    final headers = <String, String>{'Accept': 'application/json'};
    final payload = body == null ? null : jsonEncode(body);
    if (payload != null) headers['Content-Type'] = 'application/json; charset=utf-8';
    if (token != null && token!.isNotEmpty) headers['Authorization'] = 'Bearer $token';

    http.Response res;
    try {
      final Future<http.Response> call = switch (method) {
        'GET' => _client.get(uri, headers: headers),
        'POST' => _client.post(uri, headers: headers, body: payload),
        'PUT' => _client.put(uri, headers: headers, body: payload),
        'DELETE' => _client.delete(uri, headers: headers),
        _ => throw ArgumentError('不支持的请求方法：$method'),
      };
      res = await call.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw ApiException(0, 'timeout', '请求超时。请确认后端已启动，且手机与电脑在同一网络。');
    } on http.ClientException {
      throw ApiException(0, 'network_error', '连不上服务器（$baseUrl）。请确认后端已启动。');
    }

    if (res.statusCode == 204) return null;

    final text = utf8.decode(res.bodyBytes);
    dynamic decoded;
    if (text.isNotEmpty) {
      try {
        decoded = jsonDecode(text);
      } catch (_) {
        decoded = null;
      }
    }

    if (res.statusCode >= 400) {
      final err = (decoded is Map && decoded['error'] is Map) ? decoded['error'] as Map : const {};
      final exception = ApiException(
        res.statusCode,
        (err['code'] ?? 'http_${res.statusCode}').toString(),
        (err['message'] ?? '请求失败（HTTP ${res.statusCode}）').toString(),
      );
      if (exception.isUnauthorized) onUnauthorized?.call();
      throw exception;
    }

    if (decoded is Map && decoded.containsKey('data')) return decoded['data'];
    return decoded;
  }
}
