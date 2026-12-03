import 'api_client.dart';
import 'api_models.dart';

/// 后端接口的薄封装：页面只依赖这一层，不直接拼 URL
class Repository {
  Repository(this.api);

  final ApiClient api;

  Future<List<ApiCourse>> courses() async {
    final data = await api.get('/courses');
    return (data as List<dynamic>)
        .map((e) => ApiCourse.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<ApiClass>> classes(int courseId) async {
    final data = await api.get('/courses/$courseId/classes');
    return (data as List<dynamic>)
        .map((e) => ApiClass.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<ApiAssignment>> assignments({int? classId}) async {
    final data = await api.get(
      '/assignments',
      query: classId == null ? null : {'class_id': '$classId'},
    );
    return (data as List<dynamic>)
        .map((e) => ApiAssignment.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<ApiAssignment> assignment(int id) async {
    final data = await api.get('/assignments/$id');
    return ApiAssignment.fromJson(data as Map<String, dynamic>);
  }

  /// 首次保存前返回 null
  Future<ApiLessonPlan?> lessonPlan(int assignmentId) async {
    final data = await api.get('/assignments/$assignmentId/lesson-plan');
    if (data == null) return null;
    return ApiLessonPlan.fromJson(data as Map<String, dynamic>);
  }

  Future<ApiLessonPlan> saveLessonPlan(int assignmentId, String content) async {
    final data = await api.put('/assignments/$assignmentId/lesson-plan', body: {'content': content});
    return ApiLessonPlan.fromJson(data as Map<String, dynamic>);
  }

  /// 教师看到的班级完成进度
  Future<List<ApiProgress>> progress(int assignmentId) async {
    final data = await api.get('/assignments/$assignmentId/progress');
    return (data as List<dynamic>)
        .map((e) => ApiProgress.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }
}
