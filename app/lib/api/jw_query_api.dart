import '../models/jw_query_models.dart';
import 'api_client.dart';

class JwQueryApi {
  static ApiClient client = ApiClient();

  static Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return const <String, dynamic>{};
  }

  /// GET /api/app/exams/filters
  /// 获取考试学期与轮次筛选条件；可选参数未选择时直接省略。
  static Future<ExamFilters> fetchExamFilters({
    String? semesterCode,
    RequestCancellation? cancellation,
  }) async {
    final query = <String, dynamic>{
      if (semesterCode != null && semesterCode.trim().isNotEmpty)
        'semesterCode': semesterCode.trim(),
    };
    final data = await client.get(
      '/api/app/exams/filters',
      query: query.isEmpty ? null : query,
      cancellation: cancellation,
    );
    return ExamFilters.fromJson(_asMap(data));
  }

  /// GET /api/app/exams
  /// 查询考试安排列表；可选参数未选择时直接省略。
  static Future<ExamReport> fetchExams({
    String? semesterCode,
    String? round,
    RequestCancellation? cancellation,
  }) async {
    final query = <String, dynamic>{
      if (semesterCode != null && semesterCode.trim().isNotEmpty)
        'semesterCode': semesterCode.trim(),
      if (round != null && round.trim().isNotEmpty) 'round': round.trim(),
    };
    final data = await client.get(
      '/api/app/exams',
      query: query.isEmpty ? null : query,
      cancellation: cancellation,
    );
    return ExamReport.fromJson(_asMap(data));
  }

  /// GET /api/app/classrooms/filters
  /// 获取教室学期、校区、楼栋、教室类型与可选小节。
  static Future<ClassroomFilters> fetchClassroomFilters({
    String? semesterCode,
    String? campusId,
    RequestCancellation? cancellation,
  }) async {
    final query = <String, dynamic>{
      if (semesterCode != null && semesterCode.trim().isNotEmpty)
        'semesterCode': semesterCode.trim(),
      if (campusId != null && campusId.trim().isNotEmpty)
        'campusId': campusId.trim(),
    };
    final data = await client.get(
      '/api/app/classrooms/filters',
      query: query.isEmpty ? null : query,
      cancellation: cancellation,
    );
    return ClassroomFilters.fromJson(_asMap(data));
  }

  /// GET /api/app/classrooms/empty
  /// 查询空闲教室列表及分页。
  /// [sections] 为 null 或空时省略参数（表示全部 12 小节）。
  static Future<ClassroomReport> fetchEmptyClassrooms({
    String? semesterCode,
    String? campusId,
    String? buildingId,
    required int week,
    required int weekday,
    String? sections,
    String? roomType,
    int? minCapacity,
    int page = 1,
    int pageSize = 20,
    RequestCancellation? cancellation,
  }) async {
    final query = <String, dynamic>{
      if (semesterCode != null && semesterCode.trim().isNotEmpty)
        'semesterCode': semesterCode.trim(),
      if (campusId != null && campusId.trim().isNotEmpty)
        'campusId': campusId.trim(),
      if (buildingId != null && buildingId.trim().isNotEmpty)
        'buildingId': buildingId.trim(),
      'week': week,
      'weekday': weekday,
      if (sections != null && sections.trim().isNotEmpty)
        'sections': sections.trim(),
      if (roomType != null && roomType.trim().isNotEmpty)
        'roomType': roomType.trim(),
      if (minCapacity != null && minCapacity > 0) 'minCapacity': minCapacity,
      'page': page,
      'pageSize': pageSize,
    };
    final data = await client.get(
      '/api/app/classrooms/empty',
      query: query,
      cancellation: cancellation,
    );
    return ClassroomReport.fromJson(_asMap(data));
  }
}
