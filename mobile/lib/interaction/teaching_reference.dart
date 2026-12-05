import 'package:flutter/material.dart';

class TeachingReference extends StatelessWidget {
  const TeachingReference({super.key, required this.load});
  final Future<Map> load;

  @override
  Widget build(BuildContext context) => FutureBuilder<Map>(
        future: load,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError)
            return Center(child: Text('${snapshot.error}'));
          final data = snapshot.data ?? {};
          final goals = (data['goals'] as List?)?.join('\n') ?? '';
          final sections = {
            '当前题目': data['question']?.toString() ?? '',
            '教学要求': data['requirements']?.toString() ?? '',
            '我的教案': data['lesson_plan']?.toString() ?? '',
            '教学目标': goals,
          };
          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final item in sections.entries) ...[
              Text(item.key, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              SelectableText(item.value.isNotEmpty
                  ? item.value
                  : item.key == '教学目标'
                      ? '知识规划就绪后会显示教学目标。'
                      : item.key == '我的教案'
                          ? '本会话没有已保存的教案。'
                          : '未设置'),
              const SizedBox(height: 18),
            ],
          ]);
        },
      );
}
