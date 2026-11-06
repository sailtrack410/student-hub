import '../models/pdm_models.dart';
import '../services/message_state_events.dart';
import 'api_client.dart';

class PdmApi {
  static ApiClient client = ApiClient();

  static Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return const <String, dynamic>{};
  }

  /// POST /api/app/pdm/import
  /// 导入链接；不同账号替换需 replace=true
  static Future<PdmConnection> importLink({
    required String url,
    bool replace = false,
  }) async {
    final data = await client.post(
      '/api/app/pdm/import',
      body: {'url': url.trim(), 'replace': replace},
    );
    MessageStateEvents.changed();
    return PdmConnection.fromJson(_asMap(data));
  }

  /// GET /api/app/pdm/connection
  /// 查询本地连接状态和连接账号，不触发学校请求
  static Future<PdmConnection> connection() async {
    final data = await client.get('/api/app/pdm/connection');
    return PdmConnection.fromJson(_asMap(data));
  }

  /// DELETE /api/app/pdm/connection
  /// 删除本地连接、凭证、通知已读及记录引用，不退出学校会话
  static Future<void> disconnect() async {
    await client.delete('/api/app/pdm/connection');
    MessageStateEvents.changed();
  }

  /// POST /api/app/pdm/sync
  /// 强制更新概览基础数据，返回与 overview 相同结构
  static Future<PdmDataEnvelope<PdmOverview>> sync() async {
    final data = await client.post('/api/app/pdm/sync');
    MessageStateEvents.changed();
    return PdmDataEnvelope.fromJson(
      _asMap(data),
      (raw) => PdmOverview.fromJson(_asMap(raw)),
    );
  }

  /// GET /api/app/pdm/overview
  static Future<PdmDataEnvelope<PdmOverview>> overview({
    bool refresh = false,
  }) async {
    final data = await client.get(
      '/api/app/pdm/overview',
      query: refresh ? const {'refresh': 'true'} : null,
    );
    return PdmDataEnvelope.fromJson(
      _asMap(data),
      (raw) => PdmOverview.fromJson(_asMap(raw)),
    );
  }

  /// GET /api/app/pdm/todos
  static Future<PdmDataEnvelope<PdmTasks>> todos({
    bool refresh = false,
  }) async {
    final data = await client.get(
      '/api/app/pdm/todos',
      query: refresh ? const {'refresh': 'true'} : null,
    );
    return PdmDataEnvelope.fromJson(
      _asMap(data),
      (raw) => PdmTasks.fromJson(_asMap(raw)),
    );
  }

  /// GET /api/app/pdm/notifications
  static Future<PdmDataEnvelope<PdmNotices>> notifications({
    bool refresh = false,
  }) async {
    final data = await client.get(
      '/api/app/pdm/notifications',
      query: refresh ? const {'refresh': 'true'} : null,
    );
    return PdmDataEnvelope.fromJson(
      _asMap(data),
      (raw) => PdmNotices.fromJson(_asMap(raw)),
    );
  }

  /// GET /api/app/pdm/notifications/{notificationId}
  /// 返回单个 Notice，不自动标已读
  static Future<PdmNotice> notice(String notificationId) async {
    final data = await client.get(
      '/api/app/pdm/notifications/$notificationId',
    );
    return PdmNotice.fromJson(_asMap(data));
  }

  /// POST /api/app/pdm/notifications/{notificationId}/read
  /// 本地幂等标已读，不改变待办数量
  static Future<void> markNoticeRead(String notificationId) async {
    await client.post('/api/app/pdm/notifications/$notificationId/read');
    MessageStateEvents.changed();
  }

  /// GET /api/app/pdm/records
  /// period: DAY / WEEK / MONTH
  static Future<PdmDataEnvelope<PdmRecordsPage>> records({
    String period = 'WEEK',
    int page = 1,
    int pageSize = 20,
    String? startDate,
    String? endDate,
  }) async {
    final query = <String, dynamic>{
      'period': period,
      'page': page,
      'pageSize': pageSize,
      if (startDate != null && startDate.isNotEmpty) 'startDate': startDate,
      if (endDate != null && endDate.isNotEmpty) 'endDate': endDate,
    };
    final data = await client.get('/api/app/pdm/records', query: query);
    return PdmDataEnvelope.fromJson(
      _asMap(data),
      (raw) => PdmRecordsPage.fromJson(_asMap(raw)),
    );
  }

  /// GET /api/app/pdm/records/{recordId}
  /// kind: PLAN / SUMMARY
  static Future<PdmDataEnvelope<PdmRecordDetail>> recordDetail({
    required String recordId,
    String period = 'WEEK',
    String kind = 'SUMMARY',
  }) async {
    final data = await client.get(
      '/api/app/pdm/records/$recordId',
      query: {'period': period, 'kind': kind},
    );
    return PdmDataEnvelope.fromJson(
      _asMap(data),
      (raw) => PdmRecordDetail.fromJson(_asMap(raw)),
    );
  }

  /// GET /api/app/pdm/term-options
  static Future<PdmDataEnvelope<List<Map<String, dynamic>>>>
  termOptions() async {
    final data = await client.get('/api/app/pdm/term-options');
    return PdmDataEnvelope.fromJson(_asMap(data), (raw) {
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return const <Map<String, dynamic>>[];
    });
  }

  /// GET /api/app/pdm/term-goal
  /// content 可为 null（学校未填写目标）
  static Future<PdmDataEnvelope<Map<String, dynamic>?>> termGoal({
    String? academicYear,
    String? termType,
  }) async {
    final query = <String, dynamic>{
      if (academicYear != null && academicYear.isNotEmpty)
        'academicYear': academicYear,
      if (termType != null && termType.isNotEmpty) 'termType': termType,
    };
    final data = await client.get(
      '/api/app/pdm/term-goal',
      query: query.isEmpty ? null : query,
    );
    return PdmDataEnvelope.fromJson(_asMap(data), (raw) {
      if (raw is Map) return Map<String, dynamic>.from(raw);
      return null;
    });
  }

  /// GET /api/app/pdm/achievements
  static Future<PdmDataEnvelope<PdmAchievements>> achievements() async {
    final data = await client.get('/api/app/pdm/achievements');
    return PdmDataEnvelope.fromJson(
      _asMap(data),
      (raw) => PdmAchievements.fromJson(_asMap(raw)),
    );
  }
}
