import 'package:flutter/services.dart';

import '../data/api_client.dart';

class MacDictation {
  const MacDictation(this.client, this.sessionId);
  final ApiClient client;
  final int sessionId;
  static const _recorder = MethodChannel('budong/teaching_recording');

  String get _path => '/sessions/$sessionId/dictation';

  Future<bool> available() async {
    try {
      final result =
          await client.get(_path).timeout(const Duration(seconds: 3));
      return result is Map && result['available'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> start() => _recorder.invokeMethod<void>('start');

  Future<Map<String, Object?>> status() async =>
      await _recorder.invokeMapMethod<String, Object>('status') ?? const {};

  Future<void> cancel() => _recorder.invokeMethod<void>('cancel');

  Future<String> finish() async {
    final wav = await _recorder.invokeMethod<Uint8List>('finish');
    if (wav == null || wav.isEmpty) {
      throw PlatformException(
          code: 'recording_missing', message: '没有录到音频，请重试。');
    }
    final body = await client.post(_path, body: wav);
    final text = body is Map ? body['text'] : null;
    if (text is! String || text.trim().isEmpty) {
      throw const ApiException(422, 'dictation_no_words', '没有识别出文字，请重试。');
    }
    return text.trim();
  }
}
