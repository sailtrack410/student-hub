import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartcampus_app/api/api_client.dart';
import 'package:smartcampus_app/api/jw_query_api.dart';
import 'package:smartcampus_app/api/study_api.dart';
import 'package:smartcampus_app/models/jw_query_models.dart';
import 'package:smartcampus_app/models/service_catalog_models.dart';
import 'package:smartcampus_app/pages/schedule/empty_classroom_page.dart';
import 'package:smartcampus_app/pages/schedule/exam_schedule_page.dart';
import 'package:smartcampus_app/pages/service/service_hall_page.dart';

void main() {
  late ApiClient originalClient;
  late ApiClient originalStudyClient;
  late List<http.Request> requests;
  late http.Response Function(http.Request) handler;

  http.Response jsonResponse(int statusCode, Map<String, dynamic> body) {
    return http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  setUp(() {
    originalClient = JwQueryApi.client;
    originalStudyClient = StudyApi.client;
    requests = [];
    JwQueryApi.client = ApiClient(
      client: MockClient((req) async {
        requests.add(req);
        return handler(req);
      }),
    );
    StudyApi.client = JwQueryApi.client;
  });

  tearDown(() {
    JwQueryApi.client = originalClient;
    StudyApi.client = originalStudyClient;
  });

  test('encodeSectionParam compacts contiguous ranges and sorts numbers', () {
    expect(encodeSectionParam([5, 6, 1, 2, 9]), '1-2,5-6,9');
    expect(encodeSectionParam([]), '');
  });

  testWidgets(
    'ExamSchedulePage loads filters then exams, preserves leading zeros in seatNo, and opens ExamDetailPage',
    (tester) async {
      handler = (req) {
        if (req.url.path == '/api/app/exams/filters') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'semesterCode': '20260',
              'semesterName': '2026-2027学年第一学期',
              'availableSemesters': [
                {'code': '20260', 'name': '2026-2027学年第一学期'},
                {'code': '20251', 'name': '2025-2026学年第二学期'},
              ],
              'availableRounds': [
                {'code': '1', 'name': '2026-2027学年第一学期期末考试'},
              ],
              'source': 'KINGOSOFT',
              'syncedAt': '2026-11-06T14:00:00Z',
            },
          });
        }
        if (req.url.path == '/api/app/study/exams/9000000000000001') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'id': '9000000000000001',
              'courseCode': 'C001',
              'courseName': '高等数学',
              'seatNo': '07',
              'semesterName': '2026-2027学年第一学期',
              'roundName': '期末考试',
            },
          });
        }
        if (req.url.path == '/api/app/study/exams') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'semesterCode': '20260',
              'semesterName': '2026-2027学年第一学期',
              'round': '1',
              'roundName': '2026-2027学年第一学期期末考试',
              'isEmpty': false,
              'totalCount': 1,
              'exams': [
                {
                  'id': '9000000000000001',
                  'courseCode': 'C001',
                  'courseName': '高等数学',
                  'examDate': '2026-11-12',
                  'examTime': '14:00-16:00',
                  'location': '教学楼 A301',
                  'seatNo': '07',
                  'examType': '考试',
                },
              ],
              'role': 'STUDENT',
              'message': '查询成功',
              'source': 'KINGOSOFT',
              'syncedAt': '2026-11-06T14:00:00Z',
            },
          });
        }
        return jsonResponse(404, {'success': false, 'code': 'COMMON_404'});
      };

      await tester.pumpWidget(const MaterialApp(home: ExamSchedulePage()));
      await tester.pumpAndSettle();

      expect(find.text('共 1 场考试'), findsOneWidget);
      expect(find.text('高等数学'), findsOneWidget);
      expect(find.text('座位号：07'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('exam-card-0')));
      await tester.pumpAndSettle();

      expect(find.byType(ExamDetailPage), findsOneWidget);
      expect(find.text('C001'), findsOneWidget);
      expect(find.text('07'), findsOneWidget);
    },
  );

  testWidgets(
    'ExamSchedulePage distinguishes 3 empty states and JW_401_02 / JW_502_01 errors',
    (tester) async {
      var mode = 'NO_SEMESTER';
      handler = (req) {
        if (mode == 'JW_401') {
          return jsonResponse(401, {
            'success': false,
            'code': 'JW_401_02',
            'message': '教务认证已失效，请重新认证',
          });
        }
        if (mode == 'JW_502') {
          return jsonResponse(502, {
            'success': false,
            'code': 'JW_502_01',
            'message': '学校教务响应超时',
          });
        }
        if (req.url.path == '/api/app/exams/filters') {
          if (mode == 'NO_SEMESTER') {
            return jsonResponse(200, {
              'success': true,
              'code': 'OK',
              'data': {
                'semesterCode': null,
                'semesterName': null,
                'availableSemesters': [],
                'availableRounds': [],
                'source': 'KINGOSOFT',
                'syncedAt': '2026-11-06T14:00:00Z',
              },
            });
          }
          if (mode == 'NO_ROUND') {
            return jsonResponse(200, {
              'success': true,
              'code': 'OK',
              'data': {
                'semesterCode': '20260',
                'semesterName': '2026-2027学年第一学期',
                'availableSemesters': [
                  {'code': '20260', 'name': '2026-2027学年第一学期'},
                ],
                'availableRounds': [],
                'source': 'KINGOSOFT',
                'syncedAt': '2026-11-06T14:00:00Z',
              },
            });
          }
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'semesterCode': '20260',
              'semesterName': '2026-2027学年第一学期',
              'availableSemesters': [
                {'code': '20260', 'name': '2026-2027学年第一学期'},
              ],
              'availableRounds': [
                {'code': '1', 'name': '开学补考'},
              ],
              'source': 'KINGOSOFT',
              'syncedAt': '2026-11-06T14:00:00Z',
            },
          });
        }
        return jsonResponse(200, {
          'success': true,
          'code': 'OK',
          'data': {
            'semesterCode': '20260',
            'semesterName': '2026-2027学年第一学期',
            'round': '1',
            'roundName': '开学补考',
            'isEmpty': true,
            'totalCount': 0,
            'exams': [],
            'role': 'STUDENT',
            'message': '开学补考 暂无考试课程记录',
            'source': 'KINGOSOFT',
            'syncedAt': '2026-11-06T14:00:00Z',
          },
        });
      };

      // 1. No semester
      await tester.pumpWidget(const MaterialApp(home: ExamSchedulePage()));
      await tester.pumpAndSettle();
      expect(find.text('暂无已发布的考试学期'), findsOneWidget);

      // 2. No round
      mode = 'NO_ROUND';
      await tester.pumpWidget(
        const MaterialApp(home: ExamSchedulePage(key: ValueKey('r2'))),
      );
      await tester.pumpAndSettle();
      expect(find.text('该学期暂无已发布的考试轮次'), findsOneWidget);

      // 3. Empty exams
      mode = 'EMPTY_EXAMS';
      await tester.pumpWidget(
        const MaterialApp(home: ExamSchedulePage(key: ValueKey('r3'))),
      );
      await tester.pumpAndSettle();
      expect(find.text('当前轮次暂无考试安排'), findsOneWidget);
      expect(find.text('开学补考 暂无考试课程记录'), findsOneWidget);

      // 4. JW_401_02
      mode = 'JW_401';
      await tester.pumpWidget(
        const MaterialApp(home: ExamSchedulePage(key: ValueKey('r4'))),
      );
      await tester.pumpAndSettle();
      expect(find.text('教务认证已失效或尚未绑定'), findsOneWidget);
      expect(find.text('去教务认证'), findsOneWidget);

      // 5. JW_502_01
      mode = 'JW_502';
      await tester.pumpWidget(
        const MaterialApp(home: ExamSchedulePage(key: ValueKey('r5'))),
      );
      await tester.pumpAndSettle();
      expect(find.text('教务服务暂不可用'), findsOneWidget);
    },
  );

  testWidgets(
    'EmptyClassroomPage waits for user time selection, separates draft from committed query, and supports load-more pagination',
    (tester) async {
      handler = (req) {
        if (req.url.path == '/api/app/classrooms/filters') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'semesterCode': '20260',
              'semesterName': '2026-2027学年第一学期',
              'availableSemesters': [
                {'code': '20260', 'name': '2026-2027学年第一学期'},
              ],
              'campus': {'code': '01', 'name': '安州校区'},
              'campuses': [
                {'code': '01', 'name': '安州校区'},
              ],
              'buildings': [
                {'code': 'B1', 'name': '博明楼'},
              ],
              'roomTypes': [
                {'code': 'T1', 'name': '普通教室'},
              ],
              'sectionNumbers': [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
              'source': 'KINGOSOFT',
              'syncedAt': '2026-11-06T14:00:00Z',
            },
          });
        }
        if (req.url.path == '/api/app/classrooms/empty') {
          final page = int.parse(req.url.queryParameters['page'] ?? '1');
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'semesterCode': '20260',
              'semesterName': '2026-2027学年第一学期',
              'campus': {'code': '01', 'name': '安州校区'},
              'building': null,
              'week': int.parse(req.url.queryParameters['week']!),
              'weekday': int.parse(req.url.queryParameters['weekday']!),
              'sections': [5, 6],
              'allDayFree': false,
              'upstreamTotal': 30,
              'excludedNonClassrooms': 5,
              'total': 21,
              'page': page,
              'pageSize': 20,
              'rooms': [
                {
                  'roomName': page == 1 ? '博明楼-101' : '博明楼-202',
                  'campusName': '安州校区',
                  'type': '普通教室',
                  'capacity': 60,
                  'physicalRoom': true,
                },
              ],
              'source': 'KINGOSOFT',
              'syncedAt': '2026-11-06T14:00:00Z',
            },
          });
        }
        return jsonResponse(404, {'success': false, 'code': 'COMMON_404'});
      };

      await tester.pumpWidget(const MaterialApp(home: EmptyClassroomPage()));
      await tester.pumpAndSettle();

      // Initially only filters are fetched, no empty query submitted
      expect(
        requests.where((r) => r.url.path == '/api/app/classrooms/empty'),
        isEmpty,
      );
      expect(find.text('请选择时段后查询'), findsOneWidget);

      // Select week 10
      await tester.tap(
        find.byKey(const ValueKey('classroom-week-picker-trigger')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('classroom-week-option-10')));
      await tester.pumpAndSettle();

      // Select weekday 3 (周三) and sections 5, 6
      await tester.tap(find.byKey(const ValueKey('classroom-weekday-3')));
      await tester.tap(find.byKey(const ValueKey('classroom-section-5')));
      await tester.tap(find.byKey(const ValueKey('classroom-section-6')));
      await tester.pump();

      // Submit query
      await tester.tap(
        find.byKey(const ValueKey('classroom-submit-query-btn')),
      );
      await tester.pumpAndSettle();

      final queryReqs = requests
          .where((r) => r.url.path == '/api/app/classrooms/empty')
          .toList();
      expect(queryReqs.length, 1);
      expect(queryReqs.first.url.queryParameters['week'], '10');
      expect(queryReqs.first.url.queryParameters['weekday'], '3');
      expect(queryReqs.first.url.queryParameters['sections'], '5-6');

      expect(find.text('找到 21 间空教室'), findsOneWidget);
      expect(find.text('博明楼-101'), findsOneWidget);
      expect(find.text('该时段无排课，实际开放情况以现场为准。'), findsOneWidget);

      // Modify draft weekday to 周四 without submitting -> shows dirty banner, keeps committed summary
      await tester.tap(find.byKey(const ValueKey('classroom-weekday-4')));
      await tester.pump();
      expect(find.text('筛选条件已修改，以下为上一组条件的结果；请点击“查询空教室”更新'), findsOneWidget);
      expect(find.textContaining('第10周 · 周三 · 第5—6节'), findsOneWidget);

      // Load more still uses committed snapshot (weekday=3, page=2)
      final loadMoreBtn = find.byKey(const ValueKey('classroom-load-more-btn'));
      await tester.dragUntilVisible(
        loadMoreBtn,
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(loadMoreBtn);
      await tester.pumpAndSettle();

      expect(find.text('博明楼-202'), findsOneWidget);
      final lastReq = requests.last;
      expect(lastReq.url.queryParameters['page'], '2');
      expect(lastReq.url.queryParameters['weekday'], '3');
    },
  );

  testWidgets('ServiceHallPage displays 教务服务 group with 考试安排 and 空教室查询', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ServiceHallPage(
          initialCategories: [
            ServiceCategoryData(
              categoryId: '1',
              categoryCode: 'REPAIR',
              name: '后勤报修服务',
              description: '',
              items: [
                ServiceItemData(
                  itemId: '1001',
                  itemCode: 'REPAIR-DORM',
                  name: '宿舍报修',
                  summary: '宿舍设施报修',
                ),
              ],
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('教务服务'), findsOneWidget);
    expect(find.text('考试安排'), findsOneWidget);
    expect(find.text('空教室查询'), findsOneWidget);
  });
}
