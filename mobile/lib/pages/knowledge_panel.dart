import 'package:flutter/material.dart';

class KnowledgePanel extends StatefulWidget {
  const KnowledgePanel(
      {super.key, required this.load, required this.messageCount});
  final Future<Map?> Function({bool initialize}) load;
  final int messageCount;

  @override
  State<KnowledgePanel> createState() => _KnowledgePanelState();
}

class _KnowledgePanelState extends State<KnowledgePanel> {
  Future<Map?>? _knowledge;
  bool _open = false;

  @override
  void didUpdateWidget(KnowledgePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_open && oldWidget.messageCount != widget.messageCount) {
      _knowledge = widget.load(initialize: true);
    }
  }

  void _reload() {
    final next = widget.load(initialize: true);
    setState(() {
      _knowledge = next;
    });
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
        title: const Text('小知的知识状态'),
        onExpansionChanged: (open) {
          _open = open;
          if (open) _reload();
        },
        children: [
          if (_open)
            FutureBuilder<Map?>(
              future: _knowledge,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('正在读取教学目标与讲解证据…'),
                  );
                }
                final data = snapshot.data;
                if (data == null) {
                  return TextButton(
                      onPressed: _reload, child: const Text('知识状态暂未就绪，重试'));
                }
                return _KnowledgeDetails(data: data);
              },
            ),
        ],
      );
}

class _KnowledgeDetails extends StatelessWidget {
  const _KnowledgeDetails({required this.data});
  final Map data;

  @override
  Widget build(BuildContext context) {
    final state = data['state'] as Map;
    final goals = (data['goals'] as List).cast<String>();
    final coverage = data['coverage'] as Map;
    final entries = <String, Map>{
      for (final bucket in [
        'initial_knowledge',
        'learned_knowledge',
        'misconceptions',
        'resolved_questions'
      ])
        for (final entry in (state[bucket] as List).cast<Map>())
          entry['id'] as String: entry,
    };
    final sections = {
      '初始知识': 'initial_knowledge',
      '新习得知识 · 待核验': 'learned_knowledge',
      '错误认知与修正': 'misconceptions',
      '尚未解决的问题': 'unresolved_questions',
      '人类已回应的问题': 'resolved_questions',
    };
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.24),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
        children: [
          Text('教学目标覆盖 ${coverage.length}/${goals.length} · 按讲解证据记录'),
          for (final (index, goal) in goals.indexed)
            Text(
                '${coverage.containsKey('G${index + 1}') ? '已涉及' : '待讲授'} · $goal'),
          for (final section in sections.entries) ...[
            const SizedBox(height: 8),
            Text(section.key,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if ((state[section.value] as List).isEmpty) const Text('暂无'),
            for (final item in (state[section.value] as List).cast<Map>())
              Text(_description(item, entries)),
          ],
        ],
      ),
    );
  }

  String _description(Map item, Map<String, Map> entries) {
    final replacement = entries[item['replaced_by']]?['text'];
    final evidence = (item['evidence'] as List).cast<Map>();
    final rounds = evidence
        .map((row) => row['turn'])
        .where((round) => round != 0)
        .toSet()
        .join('、');
    return '${item['text']}${replacement == null ? '' : ' → $replacement'}'
        '${rounds.isEmpty ? '' : '（第 $rounds 轮）'}';
  }
}
