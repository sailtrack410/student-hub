import 'dart:async';

import '../models/study_models.dart';
import 'api_client.dart';

/// 学习待办与计划变更信号（不混入消息通知未读计数）
abstract final class StudyStateEvents {
  static final _changes = StreamController<void>.broadcast();
  static Stream<void> get changes => _changes.stream;
  static void changed() => _changes.add(null);
}

class StudyApi {
  static ApiClient client = ApiClient();

  static Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const ApiException(code: 'INVALID_RESPONSE', message: '学习数据格式异常，请重试');
  }

  /// GET /api/app/study/exams
  static Future<StudyExamList> fetchExams({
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
      '/api/app/study/exams',
      query: query.isEmpty ? null : query,
      cancellation: cancellation,
    );
    return StudyExamList.fromJson(_asMap(data));
  }

  /// GET /api/app/study/exams/{id}
  static Future<StudyExamView> fetchExam(String examId) async {
    final data = await client.get('/api/app/study/exams/$examId');
    return StudyExamView.fromJson(_asMap(data));
  }

  /// POST /api/app/study/plans
  static Future<StudyPlanDetail> createPlan({
    required String clientRequestId,
    required String examId,
    required String title,
    double? targetScore,
    String? note,
  }) async {
    final body = <String, dynamic>{
      'clientRequestId': clientRequestId,
      'examId': examId,
      'title': title.trim(),
      'targetScore': ?targetScore,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    };
    final data = await client.post('/api/app/study/plans', body: body);
    StudyStateEvents.changed();
    return StudyPlanDetail.fromJson(_asMap(data));
  }

  /// GET /api/app/study/plans
  static Future<StudyPage<StudyPlanView>> fetchPlans({
    String? state,
    int page = 1,
    int pageSize = 20,
    RequestCancellation? cancellation,
  }) async {
    final query = <String, dynamic>{
      if (state != null && state.trim().isNotEmpty) 'state': state.trim(),
      'page': page,
      'pageSize': pageSize,
    };
    final data = await client.get(
      '/api/app/study/plans',
      query: query,
      cancellation: cancellation,
    );
    return StudyPage.fromJson(_asMap(data), StudyPlanView.fromJson);
  }

  /// GET /api/app/study/plans/{id}
  static Future<StudyPlanDetail> fetchPlanDetail(String planId) async {
    final data = await client.get('/api/app/study/plans/$planId');
    return StudyPlanDetail.fromJson(_asMap(data));
  }

  /// PUT /api/app/study/plans/{id}
  /// 完整可编辑字段更新；省略 targetScore/note 会清空原值
  static Future<StudyPlanDetail> updatePlan({
    required String planId,
    required int expectedVersion,
    required String title,
    double? targetScore,
    String? note,
    required String state,
  }) async {
    final body = <String, dynamic>{
      'expectedVersion': expectedVersion,
      'title': title.trim(),
      'targetScore': targetScore,
      'note': (note != null && note.trim().isNotEmpty) ? note.trim() : null,
      'state': state,
    };
    final data = await client.put('/api/app/study/plans/$planId', body: body);
    StudyStateEvents.changed();
    return StudyPlanDetail.fromJson(_asMap(data));
  }

  /// POST /api/app/study/plans/{id}/sync-exam
  static Future<StudyPlanDetail> syncPlanExam(String planId) async {
    final data = await client.post('/api/app/study/plans/$planId/sync-exam');
    StudyStateEvents.changed();
    return StudyPlanDetail.fromJson(_asMap(data));
  }

  /// POST /api/app/study/plans/{id}/sessions
  static Future<StudySessionView> addSession({
    required String planId,
    required String clientRequestId,
    required StudySessionDraft schedule,
  }) async {
    final data = await client.post(
      '/api/app/study/plans/$planId/sessions',
      body: {'clientRequestId': clientRequestId, 'schedule': schedule.toJson()},
    );
    StudyStateEvents.changed();
    return StudySessionView.fromJson(_asMap(data));
  }

  /// PUT /api/app/study/plans/{id}/sessions/{sessionId}
  static Future<StudySessionView> updateSession({
    required String planId,
    required String sessionId,
    required int expectedVersion,
    required StudySessionDraft schedule,
  }) async {
    final data = await client.put(
      '/api/app/study/plans/$planId/sessions/$sessionId',
      body: {'expectedVersion': expectedVersion, 'schedule': schedule.toJson()},
    );
    StudyStateEvents.changed();
    return StudySessionView.fromJson(_asMap(data));
  }

  /// PUT /api/app/study/plans/{id}/sessions/{sessionId}/state
  static Future<StudySessionView> updateSessionState({
    required String planId,
    required String sessionId,
    required int expectedVersion,
    required String state,
    int? actualMinutes,
  }) async {
    final body = <String, dynamic>{
      'expectedVersion': expectedVersion,
      'state': state,
      if (state == 'COMPLETED' && actualMinutes != null)
        'actualMinutes': actualMinutes,
    };
    final data = await client.put(
      '/api/app/study/plans/$planId/sessions/$sessionId/state',
      body: body,
    );
    StudyStateEvents.changed();
    return StudySessionView.fromJson(_asMap(data));
  }

  /// GET /api/app/study/plans/{id}/sessions/{sessionId}/classroom-context
  static Future<StudyRoomContext> fetchClassroomContext({
    required String planId,
    required String sessionId,
  }) async {
    final data = await client.get(
      '/api/app/study/plans/$planId/sessions/$sessionId/classroom-context',
    );
    return StudyRoomContext.fromJson(_asMap(data));
  }

  /// GET /api/app/study/plans/{id}/sessions/{sessionId}/classrooms
  static Future<StudySessionRooms> fetchSessionClassrooms({
    required String planId,
    required String sessionId,
    String? buildingId,
    String? roomType,
    int? minCapacity,
    int page = 1,
    int pageSize = 20,
    RequestCancellation? cancellation,
  }) async {
    final query = <String, dynamic>{
      if (buildingId != null && buildingId.trim().isNotEmpty)
        'buildingId': buildingId.trim(),
      if (roomType != null && roomType.trim().isNotEmpty)
        'roomType': roomType.trim(),
      if (minCapacity != null && minCapacity > 0) 'minCapacity': minCapacity,
      'page': page,
      'pageSize': pageSize,
    };
    final data = await client.get(
      '/api/app/study/plans/$planId/sessions/$sessionId/classrooms',
      query: query,
      cancellation: cancellation,
    );
    return StudySessionRooms.fromJson(_asMap(data));
  }

  /// GET /api/app/study/plans/{id}/review
  /// 未填写时 data=null
  static Future<StudyReviewView?> fetchReview(String planId) async {
    final data = await client.get('/api/app/study/plans/$planId/review');
    if (data == null) return null;
    return StudyReviewView.fromJson(_asMap(data));
  }

  /// PUT /api/app/study/plans/{id}/review
  static Future<StudyReviewView> saveReview({
    required String planId,
    required int expectedVersion,
    required String summary,
    String? strengths,
    required String weaknesses,
    required String nextActions,
    int? selfRating,
    bool examEndedConfirmed = false,
  }) async {
    final body = <String, dynamic>{
      'expectedVersion': expectedVersion,
      'summary': summary.trim(),
      'strengths': (strengths != null && strengths.trim().isNotEmpty)
          ? strengths.trim()
          : null,
      'weaknesses': weaknesses.trim(),
      'nextActions': nextActions.trim(),
      'selfRating': selfRating,
      'examEndedConfirmed': examEndedConfirmed,
    };
    final data = await client.put(
      '/api/app/study/plans/$planId/review',
      body: body,
    );
    StudyStateEvents.changed();
    return StudyReviewView.fromJson(_asMap(data));
  }

  /// GET /api/app/study/todos
  static Future<StudyPage<StudyTodoItem>> fetchTodos({
    int page = 1,
    int pageSize = 20,
    RequestCancellation? cancellation,
  }) async {
    final data = await client.get(
      '/api/app/study/todos',
      query: {'page': page, 'pageSize': pageSize},
      cancellation: cancellation,
    );
    return StudyPage.fromJson(_asMap(data), StudyTodoItem.fromJson);
  }
}
