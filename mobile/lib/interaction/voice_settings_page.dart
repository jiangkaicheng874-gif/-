import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api_client.dart';
import 'voice.dart';

class VoiceSettingsPage extends StatefulWidget {
  const VoiceSettingsPage(
      {super.key, required this.api, required this.preferences});
  final VoiceApi api;
  final VoicePreferences preferences;
  @override
  State<VoiceSettingsPage> createState() => _VoiceSettingsPageState();
}

class _VoiceSettingsPageState extends State<VoiceSettingsPage> {
  final _playback = VoicePlayback();
  VoiceSettings _voice = const VoiceSettings();
  List<Map<String, dynamic>>? _catalog;
  String _locale = 'zh-CN';
  String _gender = '全部';
  String? _catalogError;
  bool _saving = false;
  bool _ready = false;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _playback.addListener(_changed);
    _load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final saved = await widget.preferences.load();
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _voice = saved;
        _reduced = prefs.getBool('teaching.reduceMotion') ?? false;
        _ready = true;
      });
    } catch (_) {
      if (mounted) setState(() => _ready = true);
    }
    await _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    setState(() => _catalogError = null);
    try {
      final items = await widget.api.voices();
      if (mounted) setState(() => _catalog = items);
    } catch (e) {
      if (mounted)
        setState(() => _catalogError = e is ApiException
            ? '${e.message}（${e.statusCode}/${e.code}）'
            : '无法读取音色列表。');
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.preferences.save(_voice);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('teaching.reduceMotion', _reduced);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('设置未保存，请重试。')));
      }
    }
  }

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog ?? [];
    final locales = {'zh-CN', ...catalog.map((e) => e['locale'] as String)}
        .toList()
      ..sort();
    final options = catalog
        .where((v) =>
            v['locale'] == _locale &&
            (_gender == '全部' || v['gender'] == _gender))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('声音设置'), actions: [
        TextButton(
            onPressed: !_ready || _saving ? null : _save,
            child: const Text('保存')),
      ]),
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text(
              '小知音色 · ${catalog.where((item) => item['id'] == _voice.voice).firstOrNull?['name'] ?? _voice.voice}'),
          if (_catalogError != null)
            Row(children: [
              Expanded(child: Text(_catalogError!)),
              TextButton(onPressed: _loadCatalog, child: const Text('重试')),
            ])
          else if (_catalog == null)
            const LinearProgressIndicator(),
          Row(children: [
            Expanded(
                child: DropdownButton<String>(
                    value: _locale,
                    isExpanded: true,
                    items: [
                      for (final item in locales)
                        DropdownMenuItem(value: item, child: Text(item))
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _locale = value);
                    })),
            const SizedBox(width: 12),
            DropdownButton<String>(
                value: _gender,
                items: const [
                  DropdownMenuItem(value: '全部', child: Text('全部声音')),
                  DropdownMenuItem(value: 'Female', child: Text('女声')),
                  DropdownMenuItem(value: 'Male', child: Text('男声')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _gender = value);
                }),
          ]),
          if (options.isNotEmpty)
            DropdownButton<String>(
              value: options.any((v) => v['id'] == _voice.voice)
                  ? _voice.voice
                  : null,
              isExpanded: true,
              hint: const Text('选择该语言的音色'),
              items: [
                for (final v in options)
                  DropdownMenuItem(
                      value: v['id'] as String,
                      child: Text(v['name'] as String,
                          overflow: TextOverflow.ellipsis))
              ],
              onChanged: (value) {
                if (value != null)
                  setState(() => _voice = _voice.copyWith(voice: value));
              },
            ),
          Text('语速 ${_voice.rate}%'),
          Slider(
              value: _voice.rate.toDouble(),
              min: -35,
              max: 35,
              divisions: 14,
              onChanged: (value) => setState(
                  () => _voice = _voice.copyWith(rate: value.round()))),
          Text('音调 ${_voice.pitch} Hz'),
          Slider(
              value: _voice.pitch.toDouble(),
              min: -40,
              max: 40,
              divisions: 16,
              onChanged: (value) => setState(
                  () => _voice = _voice.copyWith(pitch: value.round()))),
          Wrap(spacing: 12, children: [
            OutlinedButton.icon(
                icon: const Icon(Icons.volume_up_outlined),
                label: const Text('试听微软音色'),
                onPressed: _playback.state == PlaybackState.loading
                    ? null
                    : () {
                        final voice = _voice;
                        _playback.play(
                            'preview', () => widget.api.preview(voice),
                            voice: voice.voice,
                            cacheKey: (voice.voice, voice.rate, voice.pitch));
                      }),
            OutlinedButton.icon(
                icon: const Icon(Icons.speaker_outlined),
                label: const Text('播放本机测试音'),
                onPressed: _playback.testOutput),
            if (_playback.selected != null)
              TextButton(onPressed: _playback.stop, child: const Text('停止试听')),
          ]),
          if (_playback.error case final String error) Text(error),
          if (_playback.diagnostic.isNotEmpty)
            SelectableText(_playback.diagnostic),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('自动朗读新回复'),
              value: _voice.autoRead,
              onChanged: (value) =>
                  setState(() => _voice = _voice.copyWith(autoRead: value))),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('减少小知动画'),
              value: _reduced,
              onChanged: (value) => setState(() => _reduced = value)),
          TextButton(
              onPressed: () => setState(() {
                    _voice = const VoiceSettings();
                    _reduced = false;
                  }),
              child: const Text('恢复默认设置')),
        ]),
      ))),
    );
  }
}
