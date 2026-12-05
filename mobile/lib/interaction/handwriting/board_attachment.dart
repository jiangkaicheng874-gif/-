import 'dart:convert';

import 'package:flutter/material.dart';

import '../../data/teaching_api.dart';
import '../rich_message.dart';
import 'board_review.dart';

class BoardAttachment extends StatefulWidget {
  const BoardAttachment({
    super.key,
    required this.api,
    required this.session,
    required this.message,
    required this.text,
    required this.style,
    this.onCopy,
    this.copyLabel = '复制到当前画布',
  });

  final TeachingApi api;
  final int session;
  final int message;
  final String text;
  final TextStyle style;
  final Future<void> Function(Map ink)? onCopy;
  final String copyLabel;

  @override
  State<BoardAttachment> createState() => _BoardAttachmentState();
}

class _BoardAttachmentState extends State<BoardAttachment> {
  late Future<Map> _preview =
      widget.api.board(widget.session, widget.message, preview: true);

  void _show() {
    final request =
        widget.api.board(widget.session, widget.message, preview: false);
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('历史板书')),
        body: SafeArea(
          child: FutureBuilder<Map>(
            future: request,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(child: Text('无法打开板书 · ${snapshot.error}'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final row = snapshot.requireData;
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  SizedBox(
                    height: 340,
                    child: InteractiveViewer(
                      minScale: 1,
                      maxScale: 5,
                      child: Image.memory(base64Decode(row['png'] as String)),
                    ),
                  ),
                  if (widget.onCopy != null)
                    TextButton.icon(
                      onPressed: () async {
                        try {
                          final copy = widget.onCopy!;
                          Navigator.pop(context);
                          await copy(row['ink'] as Map);
                        } catch (error) {
                          if (mounted) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(content: Text('无法复制板书 · $error')),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.copy_outlined),
                      label: Text(widget.copyLabel),
                    ),
                  _content(row, const TextStyle(fontSize: 16)),
                ],
              );
            },
          ),
        ),
      ),
    ));
  }

  Widget _content(Map data, TextStyle style) {
    final voice = data['voice_text'] as String? ?? '';
    var written = widget.text;
    if (voice.isNotEmpty &&
        (written == voice || written.endsWith('\n$voice'))) {
      written = written.substring(0, written.length - voice.length).trim();
    }
    final blocks = (data['blocks'] as List)
        .map((item) => BoardBlock.fromJson(item as Map))
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (written.isNotEmpty) RichMessage(written, style: style),
      if (voice.isNotEmpty) RichMessage('语音转写 · $voice', style: style),
      Text(data['mode'] == 'teaching' ? '已确认板书 · 讲解' : '已确认板书 · 题设 / 提问',
          style: style.copyWith(fontWeight: FontWeight.w600)),
      for (final block in blocks) RichMessage(block.preview, style: style),
    ]);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map>(
        future: _preview,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.text.isNotEmpty)
                    RichMessage(widget.text, style: widget.style),
                  if (snapshot.hasError)
                    TextButton(
                      onPressed: () => setState(() {
                        _preview = widget.api.board(
                            widget.session, widget.message,
                            preview: true);
                      }),
                      child: Text('板书加载失败，点此重试', style: widget.style),
                    )
                  else
                    Text('正在查看板书…', style: widget.style),
                ]);
          }
          final row = snapshot.requireData;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextButton(
                  onPressed: _show,
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  child: Semantics(
                    label: '点按放大手写板书',
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(maxWidth: 250, maxHeight: 135),
                      child: Image.memory(base64Decode(row['png'] as String),
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => const Text('查看板书')),
                    ),
                  ),
                ),
                _content(row, widget.style),
              ]);
        },
      );
}
