import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/api_client.dart';
import 'mac_dictation.dart';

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
  Timer? _waitForService;
  Stopwatch? _elapsed;
  final _chunks = <String>[];
  String _partial = '';
  static const _locale = 'zh-CN';
  static const _platform = MethodChannel('budong/speech_diagnostics');
  String _device = '';
  int _meterEvents = 0;
  String _statusCode = 'idle';
  String? _errorCode;
  int _resultCount = 0;
  Transcript? _commitDraft;
  MacDictation? _mac;
  bool get usingMac => _mac != null;
  bool full = false;
  bool hasDraft = false;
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

  String get diagnostic => usingMac
      ? 'Mac 普通话转写 · $_statusCode'
          '${_errorCode == null ? '' : ' · $_errorCode'}'
      : 'Android STT · $_locale · $_statusCode · 分段 $_segments · 文本 $_resultCount · 音量 $_meterEvents'
          '${_errorCode == null ? '' : ' · $_errorCode'}$_device';

  String get preview =>
      [..._chunks, if (_partial.isNotEmpty) _partial].join(' ');
  Duration get elapsed => _elapsed?.elapsed ?? Duration.zero;

  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<void> begin(Transcript onDraft, {MacDictation? mac}) async {
    if (!isSupported || starting || recording || _finishing) return;
    if (_owner != null && _owner != this) return;
    _owner = this;
    final generation = ++_generation;
    starting = true;
    _commitDraft = onDraft;
    _chunks.clear();
    _partial = '';
    _mac = null;
    _elapsed = null;
    full = hasDraft = false;
    level = 0;
    _segments = _emptySegments = _resultCount = _meterEvents = 0;
    _device = '';
    _statusCode = 'initializing';
    _errorCode = null;
    _lastMeterMs = -120;
    error = null;
    _notify();
    try {
      final macAvailable = mac != null && await mac.available();
      if (_closed || generation != _generation) return;
      if (macAvailable) {
        final backend = mac!;
        _mac = backend;
        await backend.start().timeout(const Duration(seconds: 30));
        if (_closed || generation != _generation) return;
        recording = listening = true;
        _statusCode = 'recording';
        _elapsed = Stopwatch()..start();
        _ticker = Timer.periodic(const Duration(milliseconds: 300), (_) {
          unawaited(_updateMacMeter(backend, generation));
        });
        return;
      }
      final available = await _speech.initialize(
        options: [SpeechToText.androidNoBluetooth],
        onStatus: (status) => _owner?._status(status),
        onError: (failure) => _owner?._speechError(failure.errorMsg),
        finalTimeout: const Duration(milliseconds: 1200),
      ).timeout(const Duration(seconds: 30));
      if (_closed || generation != _generation) return;
      if (Platform.isAndroid) unawaited(_checkDevice(generation));
      if (!available) {
        final permitted = await _speech.hasPermission
            .timeout(
              const Duration(seconds: 3),
              onTimeout: () => false,
            )
            .catchError((Object _) => false);
        if (_closed || generation != _generation) return;
        _statusCode =
            permitted ? 'service_unavailable' : 'permission_unavailable';
        error = permitted
            ? '系统语音识别服务不可用。请检查平板是否启用了中文语音识别服务。'
            : '麦克风不可用。请在平板的应用权限中允许本应用使用麦克风。';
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
    } catch (failure) {
      if (generation == _generation && !_closed) {
        _statusCode = 'initialize_failed';
        _errorCode = _code(failure);
        error = _message(failure, '无法启动语音识别，请检查麦克风权限或切换键盘。');
        if (_mac case final MacDictation backend) {
          unawaited(backend.cancel().catchError((Object _) {}));
        }
      }
    } finally {
      if (generation == _generation) {
        starting = false;
        if (!recording && !_finishing && _owner == this) _owner = null;
        _notify();
      }
    }
  }

  Future<void> _updateMacMeter(MacDictation backend, int generation) async {
    try {
      final status = await backend.status();
      if (!recording || generation != _generation) return;
      level = (status['level'] as num?)?.toDouble() ?? 0;
      full = status['full'] == true;
      if (full) {
        level = 0;
        _elapsed?.stop();
        _ticker?.cancel();
      }
      _notify();
    } catch (_) {
      // The status poll does not control whether a captured clip can be used.
    }
  }

  String _code(Object failure) => switch (failure) {
        ApiException(:final statusCode, :final code) => '$statusCode/$code',
        PlatformException(:final code) => code,
        _ => failure.runtimeType.toString(),
      };

  String _message(Object failure, String fallback) => switch (failure) {
        ApiException(:final message) => message,
        PlatformException(:final message) => message ?? fallback,
        _ => fallback,
      };

  Future<void> _checkDevice(int generation) async {
    try {
      final values = await _platform
          .invokeMapMethod<String, Object>('recognizer')
          .timeout(const Duration(seconds: 2));
      if (_closed || generation != _generation || values == null) return;
      _device = ' · Android SDK ${values['sdk']}'
          ' · 权限 ${values['permission'] == true ? '已授予' : '未授予'}'
          ' · 系统识别 ${values['available'] == true ? '可用' : '不可用'}'
          ' · 服务数 ${values['providers']}';
    } catch (_) {
      if (_closed || generation != _generation) return;
      _device = ' · 无法读取系统识别信息';
    }
    _notify();
  }

  Future<void> _listen(int generation) async {
    if (_closed || !recording || generation != _generation) return;
    _segments++;
    _statusCode = 'requesting_listen';
    _waitForService?.cancel();
    _waitForService = Timer(const Duration(seconds: 7), () {
      if (!recording || generation != _generation) return;
      _errorCode = 'no_listen_callback';
      error = '已请求录音，但系统语音识别服务没有响应。请确认系统提供普通话识别。';
      unawaited(finish());
    });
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
            _waitForService?.cancel();
            _resultCount++;
            _statusCode =
                result.finalResult ? 'final_result' : 'partial_result';
            if (result.recognizedWords.trim().isNotEmpty) {
              _partial = result.recognizedWords.trim();
            }
            _notify();
          }
        },
        onSoundLevelChange: (value) {
          if (!recording || generation != _generation) return;
          _meterEvents++;
          final now = elapsed.inMilliseconds;
          if (now - _lastMeterMs < 120) return;
          _lastMeterMs = now;
          // The Android service uses relative dB values, not absolute loudness.
          level = ((value + 5) / 20).clamp(0.0, 1.0);
          _notify();
        },
      );
    } catch (failure) {
      if (recording && generation == _generation && !_closed) {
        _errorCode = failure.runtimeType.toString();
        error = '语音识别已中断，已识别内容可以继续编辑。';
        unawaited(finish());
      }
    }
  }

  void _status(String status) {
    if (usingMac || _closed || (!recording && !_finishing)) return;
    _waitForService?.cancel();
    _statusCode = status;
    listening = status == SpeechToText.listeningStatus;
    _notify();
    if (status == SpeechToText.doneStatus && recording && !_finishing) {
      _nextSegment();
    }
  }

  void _speechError(String code) {
    if (usingMac || (!recording && !starting) || _closed) return;
    _waitForService?.cancel();
    _errorCode = code;
    if (code.contains('no_match') || code.contains('speech_timeout')) {
      _nextSegment();
      return;
    }
    error = code.contains('network')
        ? '系统语音识别网络异常，已识别内容将保留。'
        : code.contains('permission')
            ? '麦克风权限被拒绝，请在系统设置中重新授权。'
            : code.contains('language')
                ? '系统无法使用普通话识别，请检查中文语言包。'
                : code.contains('audio')
                    ? '系统无法录音，请检查麦克风是否被占用。'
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
      if (_emptySegments >= 3) {
        error = '系统多次未识别到语音。请检查麦克风和系统普通话识别服务。';
      }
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
    _waitForService?.cancel();
    _ticker?.cancel();
    _elapsed?.stop();
    _statusCode = 'transcribing';
    _notify();
    try {
      if (_mac case final MacDictation backend) {
        final transcript = await backend.finish();
        if (_closed || generation != _generation) return;
        _partial = transcript;
      } else {
        await _speech.stop().timeout(const Duration(seconds: 3));
        await Future<void>.delayed(const Duration(milliseconds: 1250));
      }
    } catch (failure) {
      if (_closed || generation != _generation) return;
      _errorCode = _code(failure);
      error ??= _message(failure, '转写未完成，可以重试或改用键盘。');
    }
    if (_closed || generation != _generation) return;
    starting = _finishing = false;
    if (_owner == this) _owner = null;
    final result = preview;
    if (result.trim().isEmpty) {
      _statusCode = 'no_transcript';
      error ??= '没有识别到讲话，可以重试或切回键盘。';
    } else {
      _statusCode = 'draft_ready';
      hasDraft = true;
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
    _waitForService?.cancel();
    _ticker?.cancel();
    _elapsed?.stop();
    _chunks.clear();
    _partial = '';
    _commitDraft = null;
    _statusCode = 'cancelled';
    _errorCode = null;
    error = null;
    if (_owner == this) {
      _owner = null;
      final backend = _mac;
      if (wasActive && backend != null) {
        unawaited(backend.cancel().catchError((Object _) {}));
      } else if (wasActive) {
        unawaited(_speech.cancel().catchError((Object _) {}));
      }
    }
    _notify();
  }

  void clearDraftNotice() {
    if (!hasDraft) return;
    hasDraft = false;
    _notify();
  }

  @override
  void dispose() {
    _closed = true;
    cancel();
    super.dispose();
  }
}
