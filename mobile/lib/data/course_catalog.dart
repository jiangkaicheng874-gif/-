/// 课程库条目。available 为 false 表示内容尚未开发，界面上置灰。
class CourseEntry {
  const CourseEntry({
    required this.title,
    required this.subject,
    required this.available,
    this.note,
  });

  final String title;
  final String subject;
  final bool available;
  final String? note;
}

/// 原型阶段只开放一门，其余标注未开发；后续由后端课程列表替换。
const List<CourseEntry> courseCatalog = [
  CourseEntry(title: '协方差为零与独立性', subject: '概率论与数理统计', available: true, note: '约 15 分钟'),
  CourseEntry(title: '线性代数', subject: '线性代数', available: false),
  CourseEntry(title: '高等数学', subject: '高等数学', available: false),
  CourseEntry(title: '假设检验', subject: '数理统计', available: false),
];
