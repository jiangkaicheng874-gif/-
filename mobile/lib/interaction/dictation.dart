import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

typedef Transcript = void Function(String);

/// Android recognizers bound the duration of each listen. Keep a user-controlled
/// dictation open across those segments, retaining the best available draft.
class Dictation extends ChangeNotifier {
  Dictation({SpeechToText? speech, bool? supported})
      : _speech = speech ?? SpeechToText(),
        isSupported = supported ?? Platform.isAndroid;

  static Dictation? _owner;
  final SpeechToText _speech;
  final bool isSupported;
  Timer? _ticker;
  Timer? _restart;
  Stopwatch? _elapsed;
  final _chunks = <String>[];
  String _partial = '';
  String? _locale;
  Transcript? _commitDraft;
  bool _closed = false;
  bool _finishing = false;
  int _generation = 0;
  int _emptySegments = 0;
  int _segments = 0;
  int _lastMeterMs = -120;

  bool starting = false;
  bool recording = false;
  bool listening = false;
  bool get finalizing => _finishing;
  double level = 0;
  String? error;

  String get preview =>
      [..._chunks, if (_partial.isNotEmpty) _partial].join(' ');
  Duration get elapsed => _elapsed?.elapsed ?? Duration.zero;

  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<void> begin(Transcript onDraft) async {
    if (!isSupported || starting || recording || _finishing) return;
    if (_owner != null && _owner != this) return;
    _owner = this;
    final generation = ++_generation;
    starting = true;
    _commitDraft = onDraft;
    _chunks.clear();
    _partial = '';
    _segments = _emptySegments = 0;
    _lastMeterMs = -120;
    error = null;
    _notify();
    try {
      final available = await _speech.initialize(
        options: [SpeechToText.androidNoBluetooth],
        onStatus: (status) => _owner?._status(status),
        onError: (failure) => _owner?._speechError(failure.errorMsg),
        finalTimeout: const Duration(milliseconds: 600),
      );
      if (_closed || generation != _generation) return;
      if (!available) {
        error = '麦克风或识别服务不可用。请在系统设置允许麦克风，并确认已安装中文语音识别服务。';
        return;
      }
      _locale ??= await _chineseLocale();
      if (_closed || generation != _generation) return;
      if (_locale == null) {
        error = '系统没有报告可用的中文语音识别语言。请在系统语音设置添加普通话。';
        return;
      }
      recording = true;
      _elapsed = Stopwatch()..start();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (elapsed >= const Duration(minutes: 3)) {
          unawaited(finish());
        } else {
          _notify();
        }
      });
      await _listen(generation);
    } catch (_) {
      if (generation == _generation && !_closed) {
        error = '无法启动语音识别，请检查麦克风权限或切换键盘。';
        await finish();
      }
    } finally {
      if (generation == _generation) {
        starting = false;
        if (!recording && !_finishing && _owner == this) _owner = null;
        _notify();
      }
    }
  }

  Future<String?> _chineseLocale() async {
    final choices = (await _speech.locales()).map((e) => e.localeId).toList();
    for (final value in choices) {
      final tag = value.toLowerCase().replaceAll('_', '-');
      if (tag == 'zh-cn' || tag == 'cmn-hans-cn') return value;
    }
    for (final value in choices) {
      if (value.toLowerCase().startsWith('zh') ||
          value.toLowerCase().startsWith('cmn')) return value;
    }
    // Some recognition services do not expose their locale inventory.
    return choices.isEmpty ? 'zh-CN' : null;
  }

  Future<void> _listen(int generation) async {
    if (_closed || !recording || generation != _generation) return;
    _segments++;
    try {
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: _locale,
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
          pauseFor: const Duration(seconds: 7),
          listenFor: const Duration(seconds: 30),
          contextualPhrases: const [
            '协方差',
            '随机变量',
            '联合分布',
            '贝叶斯',
            '条件概率',
            '循环队列',
            '二叉树',
            '时间复杂度',
            '补码',
            '溢出',
            '寄存器',
            'front',
            'rear',
            'X',
            'Y',
          ],
        ),
        onResult: (result) {
          if (generation == _generation &&
              !_closed &&
              (recording || _finishing)) {
            if (result.recognizedWords.trim().isNotEmpty) {
              _partial = result.recognizedWords.trim();
            }
            _notify();
          }
        },
        onSoundLevelChange: (value) {
          if (!recording || generation != _generation) return;
          final now = elapsed.inMilliseconds;
          if (now - _lastMeterMs < 120) return;
          _lastMeterMs = now;
          // The Android service uses relative dB values, not absolute loudness.
          level = ((value + 5) / 20).clamp(0.0, 1.0);
          _notify();
        },
      );
    } catch (_) {
      if (recording && generation == _generation && !_closed) {
        error = '语音识别已中断，已识别内容可以继续编辑。';
        unawaited(finish());
      }
    }
  }

  void _status(String status) {
    if (_closed || (!recording && !_finishing)) return;
    listening = status == SpeechToText.listeningStatus;
    _notify();
    if (status == SpeechToText.doneStatus && recording && !_finishing)
      _nextSegment();
  }

  void _speechError(String code) {
    if (!recording || _closed) return;
    if (code.contains('no_match') || code.contains('speech_timeout')) {
      _nextSegment();
      return;
    }
    error = code.contains('network')
        ? '系统语音识别网络异常，已识别内容将保留。'
        : code.contains('permission')
            ? '麦克风权限被拒绝，请在系统设置中重新授权。'
            : '语音识别已中断，已识别内容将保留。';
    unawaited(finish());
  }

  void _nextSegment() {
    if (!recording || (_restart?.isActive ?? false)) return;
    if (_partial.isEmpty) {
      _emptySegments++;
    } else {
      _chunks.add(_partial);
      _partial = '';
      _emptySegments = 0;
    }
    if (_emptySegments >= 3 || _segments >= 24 || preview.length >= 3900) {
      unawaited(finish());
      return;
    }
    final generation = _generation;
    _restart = Timer(const Duration(milliseconds: 350),
        () => unawaited(_listen(generation)));
  }

  Future<void> finish() async {
    if (_closed || _finishing || (!starting && !recording)) return;
    final generation = _generation;
    _finishing = true;
    recording = false;
    listening = false;
    _restart?.cancel();
    _ticker?.cancel();
    _elapsed?.stop();
    _notify();
    try {
      await _speech.stop();
      await Future<void>.delayed(const Duration(milliseconds: 600));
    } catch (_) {
      error ??= '语音识别结束时发生错误。';
    }
    if (_closed || generation != _generation) return;
    starting = _finishing = false;
    if (_owner == this) _owner = null;
    final result = preview;
    if (result.trim().isEmpty) {
      error ??= '没有识别到讲话，可以重试或切回键盘。';
    } else {
      _commitDraft?.call(result);
    }
    _commitDraft = null;
    _notify();
  }

  void cancel() {
    _generation++;
    final wasActive = starting || recording || _finishing;
    starting = recording = listening = _finishing = false;
    _restart?.cancel();
    _ticker?.cancel();
    _elapsed?.stop();
    _chunks.clear();
    _partial = '';
    _commitDraft = null;
    error = null;
    if (_owner == this) {
      _owner = null;
      if (wasActive) unawaited(_speech.cancel().catchError((Object _) {}));
    }
    _notify();
  }

  @override
  void dispose() {
    _closed = true;
    cancel();
    super.dispose();
  }
}
