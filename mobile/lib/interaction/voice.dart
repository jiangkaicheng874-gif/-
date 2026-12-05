import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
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
  Future<Uint8List> preview(VoiceSettings voice) =>
      client.audio('/speech/preview', voice.request);
  Future<Uint8List> reply(int session, int message, VoiceSettings voice) =>
      client.audio(
          '/sessions/$session/messages/$message/speech', voice.request);
}

enum PlaybackState { idle, loading, playing, paused, complete, failed }

class VoicePlayback extends ChangeNotifier {
  VoicePlayback({AudioPlayer Function()? createPlayer})
      : _createPlayer = createPlayer ?? AudioPlayer.new;
  final AudioPlayer Function() _createPlayer;
  AudioPlayer? _audio;
  StreamSubscription<PlayerState>? _events;
  int _generation = 0;
  bool _disposed = false;
  Object? selected;
  String? error;
  PlaybackState state = PlaybackState.idle;

  AudioPlayer _player() {
    if (_audio case final AudioPlayer player) return player;
    final player = _createPlayer();
    _audio = player;
    _events = player.onPlayerStateChanged.listen((value) {
      if (selected == null || state == PlaybackState.loading) return;
      switch (value) {
        case PlayerState.playing:
          _set(PlaybackState.playing);
        case PlayerState.paused:
          _set(PlaybackState.paused);
        case PlayerState.completed:
          _set(PlaybackState.complete);
        default:
          break;
      }
    });
    return player;
  }

  void _set(PlaybackState value) {
    if (_disposed) return;
    state = value;
    notifyListeners();
  }

  Future<void> play(Object id, Future<Uint8List> Function() fetch) async {
    final generation = ++_generation;
    selected = id;
    error = null;
    _set(PlaybackState.loading);
    try {
      await _audio?.stop();
      final bytes = await fetch();
      if (generation != _generation || _disposed) return;
      final player = _player();
      await player.play(BytesSource(bytes, mimeType: 'audio/mpeg'));
      if (generation == _generation) _set(PlaybackState.playing);
    } catch (e) {
      if (generation != _generation || _disposed) return;
      error = e is ApiException ? e.message : '无法播放这段音频，可重新试听。';
      _set(PlaybackState.failed);
    }
  }

  Future<void> pause() => _control((player) => player.pause());
  Future<void> resume() => _control((player) => player.resume());

  Future<void> _control(Future<void> Function(AudioPlayer) operate) async {
    final player = _audio;
    if (player == null) return;
    try {
      await operate(player);
    } catch (_) {
      error = '播放状态无法切换，请重新播放。';
      _set(PlaybackState.failed);
    }
  }

  Future<void> stop() async {
    _generation++;
    selected = null;
    error = null;
    _set(PlaybackState.idle);
    try {
      await _audio?.stop();
    } catch (_) {
      final player = _audio;
      _audio = null;
      await _events?.cancel();
      _events = null;
      await player?.dispose();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    unawaited(_events?.cancel());
    unawaited(_audio?.dispose());
    super.dispose();
  }
}
