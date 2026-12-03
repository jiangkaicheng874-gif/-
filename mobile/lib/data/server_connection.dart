import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

Uri teachingEndpoint(String ip, String portText) {
  final octets = ip.trim().split('.');
  if (octets.length != 4 ||
      octets.any((s) =>
          !RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(s) ||
          int.parse(s) > 255)) {
    throw const FormatException('请填写 Mac 的 IPv4 地址，例如 192.168.43.12。');
  }
  final port = int.tryParse(portText.trim());
  if (!RegExp(r'^[0-9]{1,5}$').hasMatch(portText.trim()) ||
      port == null ||
      port < 1 ||
      port > 65535) {
    throw const FormatException('端口应为 1 到 65535 之间的整数。');
  }
  return Uri(
      scheme: 'http', host: octets.join('.'), port: port, path: '/api/v1');
}

class ServerConnection {
  const ServerConnection();
  static const _channel = MethodChannel('budong/teaching_network');

  Uri? _parse(String? authority) {
    final parts = authority?.split(':');
    if (parts == null || parts.length != 2) return null;
    try {
      return teachingEndpoint(parts.first, parts.last);
    } on FormatException {
      return null;
    }
  }

  Future<Uri?> saved() async =>
      _parse(await _channel.invokeMethod<String>('saved'));
  Future<void> save(Uri uri) =>
      _channel.invokeMethod<void>('save', '${uri.host}:${uri.port}');
  Future<List<Uri>> discover() async {
    final hosts = await _channel.invokeListMethod<String>('discover');
    return (hosts ?? []).map(_parse).whereType<Uri>().toSet().toList();
  }

  // The health probe uses no login token and never calls the language model.
  Future<String> test(Uri base) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      return await _probe(client, base).timeout(const Duration(seconds: 4));
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _probe(HttpClient client, Uri base) async {
    final req = await client.getUrl(base.replace(path: '/api/v1/health'));
    req.followRedirects = false;
    final res = await req.close();
    if (res.statusCode != 200) throw const FormatException('该地址没有返回可用的教学服务。');
    final bytes = <int>[];
    await for (final chunk in res) {
      if (bytes.length + chunk.length > 8192) {
        throw const FormatException('健康检查响应过大。');
      }
      bytes.addAll(chunk);
    }
    final json = jsonDecode(utf8.decode(bytes));
    final data = json is Map ? json['data'] : null;
    if (data is! Map ||
        data['status'] != 'ok' ||
        !['agent', 'mock', 'model'].contains(data['ai_mode'])) {
      throw const FormatException('服务响应与教学后端协议不符。');
    }
    return data['ai_mode'] as String;
  }
}
