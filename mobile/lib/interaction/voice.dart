import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api_client.dart';

class VoiceSettings {
  const VoiceSettings(
      {this.voice = 'zh-CN-XiaoxiaoNeural',
      this.rate = 0,
      this.pitch = 0,
      this.autoRead = false});
  final String voice;
  final int rate;
  final int pitch;
  final bool autoRead;

  Map<String, dynamic> get request =>
      {'voice': voice, 'rate': rate, 'pitch': pitch};

  VoiceSettings copyWith(
          {String? voice, int? rate, int? pitch, bool? autoRead}) =>
      VoiceSettings(
          voice: voice ?? this.voice,
          rate: rate ?? this.rate,
          pitch: pitch ?? this.pitch,
          autoRead: autoRead ?? this.autoRead);
}

/// Local device settings use distinct endpoint, account, and speaker namespaces.
class VoicePreferences {
  VoicePreferences(String endpoint, int account, {String speaker = 'student'})
      : _prefix = 'voice.$endpoint.$account.$speaker.';
  final String _prefix;

  Future<VoiceSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    const defaults = VoiceSettings();
    return VoiceSettings(
      voice: prefs.getString('${_prefix}voice') ?? defaults.voice,
      rate: (prefs.getInt('${_prefix}rate') ?? 0).clamp(-35, 35),
      pitch: (prefs.getInt('${_prefix}pitch') ?? 0).clamp(-40, 40),
      autoRead: prefs.getBool('${_prefix}autoRead') ?? false,
    );
  }

  Future<void> save(VoiceSettings value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('${_prefix}voice', value.voice);
    await prefs.setInt('${_prefix}rate', value.rate);
    await prefs.setInt('${_prefix}pitch', value.pitch);
    await prefs.setBool('${_prefix}autoRead', value.autoRead);
  }
}

class VoiceApi {
  const VoiceApi(this.client);
  final ApiClient client;
  Future<List<Map<String, dynamic>>> voices() async =>
      ((await client.get('/speech/voices')) as List)
          .cast<Map<String, dynamic>>();
  Future<SpeechAudio> preview(VoiceSettings voice) =>
      client.audio('/speech/preview', voice.request);
  Future<SpeechAudio> reply(int session, int message, VoiceSettings voice) =>
      client.audio(
          '/sessions/$session/messages/$message/speech', voice.request);
}

enum PlaybackState { idle, loading, playing, paused, complete, failed }

class VoicePlayback extends ChangeNotifier {
  VoicePlayback({AudioPlayer Function()? createPlayer, this.writeAndroidFile})
      : _createPlayer = createPlayer ?? AudioPlayer.new;
  final AudioPlayer Function() _createPlayer;
  final bool? writeAndroidFile;
  AudioPlayer? _audio;
  Directory? _work;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  Timer? _progressDeadline;
  int _generation = 0;
  bool _disposed = false;
  (Object, SpeechAudio)? _cached;
  Object? selected;
  String? error;
  String diagnostic = '';
  PlaybackState state = PlaybackState.idle;

  void _set(PlaybackState value, [String? detail]) {
    if (_disposed) return;
    if (detail != null) diagnostic = detail;
    state = value;
    notifyListeners();
  }

  // A generated test tone exercises the same native decoder/output path without
  // making a request or sending a user's message to any service.
  Future<void> testOutput() => play('speaker-test', () async {
        const rate = 16000;
        const samples = rate ~/ 2;
        final data = ByteData(44 + samples * 2);
        void label(int offset, String value) {
          for (var i = 0; i < value.length; i++) {
            data.setUint8(offset + i, value.codeUnitAt(i));
          }
        }

        label(0, 'RIFF');
        data.setUint32(4, data.lengthInBytes - 8, Endian.little);
        label(8, 'WAVEfmt ');
        data.setUint32(16, 16, Endian.little);
        data.setUint16(20, 1, Endian.little);
        data.setUint16(22, 1, Endian.little);
        data.setUint32(24, rate, Endian.little);
        data.setUint32(28, rate * 2, Endian.little);
        data.setUint16(32, 2, Endian.little);
        data.setUint16(34, 16, Endian.little);
        label(36, 'data');
        data.setUint32(40, samples * 2, Endian.little);
        for (var i = 0; i < samples; i++) {
          final envelope = math.min(1.0, math.min(i, samples - i) / 150);
          data.setInt16(
              44 + i * 2,
              (6500 * envelope * math.sin(2 * math.pi * 523 * i / rate))
                  .round(),
              Endian.little);
        }
        return SpeechAudio(data.buffer.asUint8List(), mime: 'audio/wav');
      });

  Future<void> play(Object id, Future<SpeechAudio> Function() fetch,
      {Object? cacheKey, String? voice}) async {
    final generation = ++_generation;
    bool current() => !_disposed && generation == _generation;
    selected = id;
    error = null;
    final watch = Stopwatch()..start();
    final prefix = voice == null ? '' : '$voice · ';
    _set(PlaybackState.loading, '${prefix}等待音频');
    var stage = '下载';
    try {
      await _release();
      if (!current()) return;
      final cached = _cached;
      final local = cached != null && cached.$1 == (cacheKey ?? id);
      final audio = local ? cached.$2 : await fetch();
      if (!current()) return;
      final bytes = audio.bytes;
      final mp3 = audio.mime == 'audio/mpeg';
      if (bytes.length < 44 ||
          (mp3
              ? !((bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) ||
                  (bytes[0] == 0xff && (bytes[1] & 0xe0) == 0xe0))
              : audio.mime != 'audio/wav' ||
                  String.fromCharCodes(bytes.take(4)) != 'RIFF')) {
        throw const FormatException('invalid_audio');
      }
      _cached = (cacheKey ?? id, audio);
      final elapsed = watch.elapsedMilliseconds;
      final info = '${prefix}${local ? '平板缓存' : '取音频 ${elapsed}ms'}'
          '${audio.serverMs == null || local ? '' : ' · 服务端 ${audio.serverMs}ms'}'
          '${audio.cache == null || local ? '' : ' · 服务端缓存 ${audio.cache}'}'
          ' · ${bytes.length}B';
      stage = '准备播放器';
      _set(PlaybackState.loading, '$info · 正在准备播放器');
      Source source = BytesSource(bytes, mimeType: audio.mime);
      if (writeAndroidFile ?? Platform.isAndroid) {
        final root = await getTemporaryDirectory();
        final work = await root.createTemp('budong-play-');
        if (!current()) {
          await work.delete(recursive: true);
          return;
        }
        _work = work;
        final file = File('${work.path}/speech.${mp3 ? 'mp3' : 'wav'}');
        await file.writeAsBytes(bytes, flush: true);
        if (!current()) return;
        source = DeviceFileSource(file.path, mimeType: audio.mime);
      }
      final player = _audio = _createPlayer();
      void eventError(Object failure) {
        if (!current() || state == PlaybackState.failed) return;
        _progressDeadline?.cancel();
        error = '播放器报告错误，可先测试本机扬声器。';
        _set(PlaybackState.failed, '$info · 播放器错误 ${_code(failure)}');
        unawaited(_release());
      }

      _subscriptions
          .add(player.eventStream.listen((_) {}, onError: eventError));
      _subscriptions.add(player.onPositionChanged.listen((position) {
        if (!current() ||
            state != PlaybackState.loading ||
            position == Duration.zero) {
          return;
        }
        _progressDeadline?.cancel();
        _set(PlaybackState.playing,
            '$info · 播放器已推进 ${watch.elapsedMilliseconds - elapsed}ms');
      }, onError: eventError));
      _subscriptions.add(player.onPlayerStateChanged.listen((value) {
        if (!current() || state == PlaybackState.failed) return;
        if (value == PlayerState.completed) {
          _progressDeadline?.cancel();
          _set(PlaybackState.complete, '$info · 播放结束');
        } else if (value == PlayerState.paused) {
          _set(PlaybackState.paused);
        } else if (value == PlayerState.playing &&
            state == PlaybackState.paused) {
          _set(PlaybackState.playing);
        }
      }, onError: eventError));
      stage = '启动播放';
      _progressDeadline = Timer(const Duration(seconds: 8), () {
        if (current() && state == PlaybackState.loading) {
          error = '音频已到达，但播放器没有开始播放。请检查媒体音量或蓝牙输出。';
          _set(PlaybackState.failed, '$info · 播放进度超时');
          unawaited(_release());
        }
      });
      await player
          .play(source,
              volume: 1,
              ctx: AudioContext(
                android: const AudioContextAndroid(
                  contentType: AndroidContentType.speech,
                  usageType: AndroidUsageType.media,
                  audioFocus: AndroidAudioFocus.gainTransient,
                ),
              ))
          .timeout(const Duration(seconds: 8));
    } catch (failure) {
      if (!current() || state == PlaybackState.failed) return;
      _progressDeadline?.cancel();
      error = failure is ApiException
          ? failure.message
          : '${stage}失败，可重试或在声音设置测试扬声器。';
      _set(PlaybackState.failed,
          '${prefix}$stage · ${_code(failure)} · ${watch.elapsedMilliseconds}ms');
      await _release();
    }
  }

  static String _code(Object failure) => switch (failure) {
        ApiException(:final statusCode, :final code) => '$statusCode/$code',
        PlatformException(:final code) => code,
        _ => failure.runtimeType.toString(),
      };

  Future<void> pause() => _control((player) => player.pause());
  Future<void> resume() => _control((player) => player.resume());

  Future<void> _control(Future<void> Function(AudioPlayer) operate) async {
    final player = _audio;
    if (player == null) return;
    try {
      await operate(player).timeout(const Duration(seconds: 3));
    } catch (failure) {
      if (_audio != player) return;
      error = '播放状态无法切换，请重新播放。';
      _set(PlaybackState.failed, '播放器控制 · ${_code(failure)}');
      await _release();
    }
  }

  Future<void> _release() async {
    _progressDeadline?.cancel();
    final subscriptions = _subscriptions.toList();
    _subscriptions.clear();
    final player = _audio;
    final directory = _work;
    _audio = null;
    _work = null;
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    try {
      await player?.dispose().timeout(const Duration(seconds: 2));
    } catch (_) {
      // A failed native player must not block a subsequent attempt or dictation.
    } finally {
      try {
        await directory?.delete(recursive: true);
      } on FileSystemException {
        // The operating system can clean up remaining temporary audio.
      }
    }
  }

  Future<void> stop() async {
    _generation++;
    selected = null;
    error = null;
    _set(PlaybackState.idle, '');
    await _release();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _cached = null;
    unawaited(_release());
    super.dispose();
  }
}
