import 'api_client.dart';
import '../models/grade_models.dart';

class GradeApi {
  static final ApiClient _client = ApiClient();

  static Future<GradeReport> fetchReport({
    String range = 'ALL',
    String scoreType = 'EFFECTIVE',
  }) async {
    final res = await _client.get(
      '/api/app/grades',
      query: {'range': range, 'scoreType': scoreType},
    );
    if (res is! Map<String, dynamic>) {
      throw const ApiException(code: 'INVALID_RESPONSE', message: '成绩数据格式异常');
    }
    return GradeReport.fromJson(res);
  }
}
