import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'report_page.dart';

class OnlineReports extends StatefulWidget {
  const OnlineReports({super.key});
  @override
  State<OnlineReports> createState() => _OnlineReportsState();
}

class _OnlineReportsState extends State<OnlineReports> {
  Future<List<Map<String, dynamic>>>? _records;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _records ??= AppScope.of(context).api!.sessions('completed');
  }

  void _refresh() {
    final records = AppScope.of(context).api!.sessions('completed');
    setState(() {
      _records = records;
    });
  }

  Future<void> _open(Map<String, dynamic> row) async {
    try {
      await AppScope.of(context).openSavedSession(row);
      if (!mounted) return;
      Navigator.push(
          context, MaterialPageRoute<void>(builder: (_) => const ReportPage()));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return LargeTitleScaffold(
      title: '报告',
      maxContentWidth: 1200,
      wideSingleColumn: true,
      children: [
        if (!state.sessionActive && state.messages.isNotEmpty)
          SoftCard(
            onTap: () => Navigator.push(context,
                MaterialPageRoute<void>(builder: (_) => const ReportPage())),
            child: Text('本次讲题 · ${state.remoteTopic ?? ''}',
                style: AppText.headline),
          ),
        SectionHeader('已结束的讲题',
            trailing: TextButton(onPressed: _refresh, child: const Text('刷新'))),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _records,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError)
              return SoftCard(child: Text('${snapshot.error}'));
            final records = snapshot.data ?? [];
            if (records.isEmpty)
              return const SoftCard(child: Text('还没有新的学习报告'));
            return InsetGroup(children: [
              for (final row in records)
                GroupRow(
                  leading: const IconTile(Icons.description_outlined,
                      color: AppColors.blue),
                  title: row['title'] as String,
                  subtitle: '教学记录与评价',
                  onTap: () => _open(row),
                ),
            ]);
          },
        ),
        const Text('报告记录讲题过程。正式测验成绩与掌握度尚未接入。', style: AppText.footnote),
      ],
    );
  }
}
