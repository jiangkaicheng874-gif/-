/// 后端接口对应的数据模型（字段与 backend/API.md 保持一致）。
///
/// 命名约定：类名带 Api 前缀，避免和现有 UI 用的 mock 模型（models.dart）重名。
library;

DateTime? parseApiTime(dynamic value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}

int parseInt(dynamic value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

String parseString(dynamic value, [String fallback = '']) {
  if (value is String) return value;
  if (value == null) return fallback;
  return value.toString();
}

/// 账号：role 为 student / teacher
class ApiUser {
  const ApiUser({required this.id, required this.username, required this.displayName, required this.role});

  final int id;
  final String username;
  final String displayName;
  final String role;

  bool get isTeacher => role == 'teacher';
  bool get isStudent => role == 'student';

  factory ApiUser.fromJson(Map<String, dynamic> json) => ApiUser(
        id: parseInt(json['id']),
        username: parseString(json['username']),
        displayName: parseString(json['display_name']),
        role: parseString(json['role'], 'student'),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'display_name': displayName,
        'role': role,
      };
}

class ApiCourse {
  const ApiCourse({required this.id, required this.title, required this.teacherId});

  final int id;
  final String title;
  final int teacherId;

  factory ApiCourse.fromJson(Map<String, dynamic> json) => ApiCourse(
        id: parseInt(json['id']),
        title: parseString(json['title']),
        teacherId: parseInt(json['teacher_id']),
      );
}

class ApiClass {
  const ApiClass({required this.id, required this.courseId, required this.name});

  final int id;
  final int courseId;
  final String name;

  factory ApiClass.fromJson(Map<String, dynamic> json) => ApiClass(
        id: parseInt(json['id']),
        courseId: parseInt(json['course_id']),
        name: parseString(json['name']),
      );
}

/// 作业。knowledge_point_id 为 cov-indep 时后端启用协方差专用讲题规则。
class ApiAssignment {
  const ApiAssignment({
    required this.id,
    required this.classId,
    required this.courseId,
    required this.title,
    required this.question,
    required this.requirements,
    this.knowledgePointId,
    this.dueAt,
    this.publishedAt,
  });

  final int id;
  final int classId;
  final int courseId;
  final String title;
  final String question;
  final String requirements;
  final String? knowledgePointId;
  final DateTime? dueAt;
  final DateTime? publishedAt;

  bool get isOverdue => dueAt != null && DateTime.now().isAfter(dueAt!);

  factory ApiAssignment.fromJson(Map<String, dynamic> json) => ApiAssignment(
        id: parseInt(json['id']),
        classId: parseInt(json['class_id']),
        courseId: parseInt(json['course_id']),
        title: parseString(json['title']),
        question: parseString(json['question']),
        requirements: parseString(json['requirements']),
        knowledgePointId: json['knowledge_point_id'] as String?,
        dueAt: parseApiTime(json['due_at']),
        publishedAt: parseApiTime(json['published_at']),
      );
}

class ApiLessonPlan {
  const ApiLessonPlan({required this.assignmentId, required this.studentId, required this.content, this.updatedAt});

  final int assignmentId;
  final int studentId;
  final String content;
  final DateTime? updatedAt;

  factory ApiLessonPlan.fromJson(Map<String, dynamic> json) => ApiLessonPlan(
        assignmentId: parseInt(json['assignment_id']),
        studentId: parseInt(json['student_id']),
        content: parseString(json['content']),
        updatedAt: parseApiTime(json['updated_at']),
      );
}

/// 讲题会话。status 为 active / completed。
class ApiSession {
  const ApiSession({
    required this.id,
    required this.assignmentId,
    required this.studentId,
    required this.basis,
    required this.status,
    this.createdAt,
    this.endedAt,
  });

  final int id;
  final int assignmentId;
  final int studentId;
  final String basis;
  final String status;
  final DateTime? createdAt;
  final DateTime? endedAt;

  bool get isActive => status == 'active';

  factory ApiSession.fromJson(Map<String, dynamic> json) => ApiSession(
        id: parseInt(json['id']),
        assignmentId: parseInt(json['assignment_id']),
        studentId: parseInt(json['student_id']),
        basis: parseString(json['basis'], 'normal'),
        status: parseString(json['status'], 'active'),
        createdAt: parseApiTime(json['created_at']),
        endedAt: parseApiTime(json['ended_at']),
      );
}

/// 会话消息。role 为 user（学生讲解）/ student（小知）/ teacher（大老师）。
class ApiMessage {
  const ApiMessage({required this.id, required this.sessionId, required this.role, required this.text, required this.source, this.createdAt});

  final int id;
  final int sessionId;
  final String role;
  final String text;
  final String source;
  final DateTime? createdAt;

  factory ApiMessage.fromJson(Map<String, dynamic> json) => ApiMessage(
        id: parseInt(json['id']),
        sessionId: parseInt(json['session_id']),
        role: parseString(json['role'], 'student'),
        text: parseString(json['text']),
        source: parseString(json['source'], 'mock'),
        createdAt: parseApiTime(json['created_at']),
      );
}

/// 教师看到的单个学生学习进度。
/// status 为 not_started / plan_saved / in_progress / completed。
class ApiProgress {
  const ApiProgress({required this.studentId, required this.displayName, required this.status, this.planUpdatedAt});

  final int studentId;
  final String displayName;
  final String status;
  final DateTime? planUpdatedAt;

  String get statusLabel => switch (status) {
        'not_started' => '未开始',
        'plan_saved' => '已备课',
        'in_progress' => '讲题中',
        'completed' => '已完成',
        _ => status,
      };

  factory ApiProgress.fromJson(Map<String, dynamic> json) => ApiProgress(
        studentId: parseInt(json['student_id']),
        displayName: parseString(json['display_name']),
        status: parseString(json['status'], 'not_started'),
        planUpdatedAt: parseApiTime(json['plan_updated_at']),
      );
}
