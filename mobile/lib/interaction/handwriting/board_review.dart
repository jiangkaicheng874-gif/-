import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../rich_message.dart';

class BoardBlock {
  const BoardBlock(this.kind, this.content);

  factory BoardBlock.fromJson(Map row) =>
      BoardBlock(row['kind'] as String, row['content'] as String);

  final String kind;
  final String content;

  Map<String, String> toJson() => {'kind': kind, 'content': content};

  String get preview => switch (kind) {
        'latex' => '\$\$\n$content\n\$\$',
        'diagram' => '图形 · $content',
        'uncertain' => '待核对 · $content',
        _ => content,
      };
}

class ReviewedBoard {
  const ReviewedBoard(this.blocks, this.asTeaching);

  final List<BoardBlock> blocks;
  final bool asTeaching;
}

class BoardReview extends StatefulWidget {
  const BoardReview({
    super.key,
    required this.image,
    required this.initial,
    this.asTeaching = false,
  });

  final Uint8List image;
  final List<BoardBlock> initial;
  final bool asTeaching;

  @override
  State<BoardReview> createState() => _BoardReviewState();
}

class _BoardReviewState extends State<BoardReview> {
  static const _labels = {
    'text': '文字',
    'latex': '数学公式',
    'diagram': '图形描述',
    'uncertain': '待核对位置',
  };
  static const _symbols = [
    (r'\frac{}{}', '分数'),
    (r'\sqrt{}', '根号'),
    (r'\sum_{}^{}', '求和'),
    (r'\int_{}^{}', '积分'),
    (r'^{ }', '上标'),
    (r'_{ }', '下标'),
  ];
  late final _fields = [
    for (final block in widget.initial)
      (block.kind, TextEditingController(text: block.content)),
    if (widget.initial.isEmpty) ('latex', TextEditingController()),
  ];
  late bool _asTeaching = widget.asTeaching;

  @override
  void dispose() {
    for (final (_, control) in _fields) {
      control.dispose();
    }
    super.dispose();
  }

  List<BoardBlock> get _blocks => [
        for (final (kind, control) in _fields)
          if (control.text.trim().isNotEmpty)
            BoardBlock(kind, control.text.trim()),
      ];

  void _add(String kind) {
    if (_fields.length < 30) {
      setState(() => _fields.add((kind, TextEditingController())));
    }
  }

  void _insert(TextEditingController control, String value) {
    final text = control.text;
    final selection = control.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : start;
    control.value = TextEditingValue(
        text: text.replaceRange(start, end, value),
        selection: TextSelection.collapsed(offset: start + value.length));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _blocks;
    final ready = blocks.any((b) => b.kind != 'uncertain') &&
        blocks.fold(0, (sum, b) => sum + b.content.length) <= 2400;
    return Scaffold(
      appBar: AppBar(
        title: const Text('核对板书'),
        actions: [
          TextButton(
            onPressed: ready
                ? () =>
                    Navigator.pop(context, ReviewedBoard(blocks, _asTeaching))
                : null,
            child: const Text('确认'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Image.memory(widget.image, height: 168, fit: BoxFit.contain),
            if (blocks.any((b) => b.kind == 'uncertain'))
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('识别有待核对的位置，请对照原图后修改。'),
              ),
            for (final field in _fields) _editor(field),
            Row(children: [
              PopupMenuButton<String>(
                onSelected: _add,
                child: const Padding(
                    padding: EdgeInsets.all(12), child: Text('添加内容')),
                itemBuilder: (context) => [
                  for (final label in _labels.entries)
                    PopupMenuItem(value: label.key, child: Text(label.value)),
                ],
              ),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('把已确认的板书作为本轮讲解'),
              subtitle: const Text('关闭时，板书用于题设或提问。'),
              value: _asTeaching,
              onChanged: (value) => setState(() => _asTeaching = value),
            ),
          ],
        ),
      ),
    );
  }

  Widget _editor((String, TextEditingController) field) {
    final (kind, control) = field;
    final content = control.text.trim();
    return Padding(
      key: ObjectKey(control),
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (kind == 'latex' && content.isNotEmpty)
          RichMessage(BoardBlock(kind, content).preview,
              style: const TextStyle(fontSize: 17)),
        TextField(
          controller: control,
          maxLines: 4,
          minLines: 1,
          maxLength: 1400,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: kind == 'latex' ? '数学公式（LaTeX 源码）' : _labels[kind],
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              onPressed: () {
                setState(() => _fields.remove(field));
                WidgetsBinding.instance
                    .addPostFrameCallback((_) => control.dispose());
              },
              tooltip: '移除这一项',
              icon: const Icon(Icons.close),
            ),
          ),
        ),
        if (kind == 'latex')
          Wrap(spacing: 5, children: [
            for (final (code, label) in _symbols)
              TextButton(
                  onPressed: () => _insert(control, code), child: Text(label)),
          ]),
      ]),
    );
  }
}
