import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartcampus_app/api/api_client.dart';
import 'package:smartcampus_app/api/service_request_api.dart';
import 'package:smartcampus_app/pages/service/service_apply_page.dart';

void main() {
  test('申请列表使用独立的业务分组参数，保留旧状态过滤', () async {
    final queries = <Map<String, String>>[];
    final api = ServiceRequestApi(
      ApiClient(
        client: MockClient((req) async {
          queries.add(req.url.queryParameters);
          return http.Response('{"success":true,"data":{"records":[]}}', 200);
        }),
      ),
    );
    await api.fetchMyRequests(statusGroup: 'PENDING_CONFIRMATION');
    await api.fetchMyRequests(status: 'PROCESSING');
    expect(queries.first['statusGroup'], 'PENDING_CONFIRMATION');
    expect(queries.first.containsKey('status'), isFalse);
    expect(queries.last['status'], 'PROCESSING');
    expect(queries.last.containsKey('statusGroup'), isFalse);
  });
  test('certificate accepts only integers in the configured range', () {
    const field = {
      'key': 'copies',
      'label': '份数',
      'required': true,
      'min': 1,
      'max': 5,
    };
    for (final v in ['1', '2', '5']) {
      expect(validateServiceNumber(field, v), isNull);
    }
    for (final v in ['', '0', '2.5', '6', 'x', '0x2']) {
      expect(validateServiceNumber(field, v), isNotNull);
    }
  });
  test(
    'retries retain the header, changed and new applications get a fresh key',
    () async {
      final keys = <String>[];
      final api = ServiceRequestApi(
        ApiClient(
          client: MockClient((req) async {
            keys.add(req.headers['Idempotency-Key']!);
            expect(jsonDecode(req.body)['formData']['copies'], isA<int>());
            if (keys.length == 1) {
              throw http.ClientException('response lost');
            }
            return http.Response(
              '{"success":true,"data":{"requestId":"42"}}',
              200,
            );
          }),
        ),
      );
      final intent = ServiceSubmission();
      Future<Map<String, dynamic>> send(
        ServiceSubmission submission,
        int copies,
      ) => api.submitRequestRaw(
        itemId: '3001',
        formData: {'copies': copies},
        submission: submission,
      );
      await expectLater(send(intent, 2), throwsA(isA<ApiException>()));
      expect((await send(intent, 2))['requestId'], '42');
      await send(intent, 3);
      await send(ServiceSubmission(), 3);
      expect(keys[0], keys[1]);
      expect(keys[1], isNot(keys[2]));
      expect(keys[2], isNot(keys[3]));
    },
  );
  test('business validation feedback survives the API boundary', () async {
    final api = ServiceRequestApi(
      ApiClient(
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(
              '{"success":false,"code":"INVALID_PARAMETER","message":"份数超限"}',
            ),
            400,
          ),
        ),
      ),
    );
    await expectLater(
      api.submitRequestRaw(itemId: '3001', formData: {'copies': 6}),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', '份数超限')),
    );
  });
}
