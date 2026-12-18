import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartcampus_app/api/api_client.dart';
import 'package:smartcampus_app/api/jw_query_api.dart';
import 'package:smartcampus_app/api/study_api.dart';
import 'package:smartcampus_app/models/pdm_models.dart';
import 'package:smartcampus_app/pages/service/my_requests_page.dart';
import 'package:smartcampus_app/models/study_models.dart';
import 'package:smartcampus_app/pages/schedule/exam_schedule_page.dart';
import 'package:smartcampus_app/pages/study/study_classroom_page.dart';
import 'package:smartcampus_app/pages/study/study_plan_detail_page.dart';
import 'package:smartcampus_app/pages/study/study_plan_list_page.dart';
import 'package:smartcampus_app/pages/study/study_review_page.dart';
import 'package:smartcampus_app/pages/study/study_todos_body.dart';
import 'package:smartcampus_app/pages/home/widgets/study_upcoming_card.dart';

const examId = '2118819022489395202';
const planId = '2118819022489395203';
Map<String, dynamic> exam({String? linkedPlan, String status = 'UPCOMING'}) => {
  'id': examId,
  'courseName': '软件工程',
  'courseCode': 'CS101',
  'examDate': '2099-06-12',
  'examTime': '14:00-16:00',
  'seatNo': '007',
  'timeStatus': status,
  'sourceState': 'AVAILABLE',
  'planId': linkedPlan,
  'startsAt': '2099-06-12T06:00:00Z',
  'endsAt': '2099-06-12T08:00:00Z',
};
Map<String, dynamic> session({int version = 3}) => {
  'id': 'session1',
  'planId': planId,
  'title': '复习第一章',
  'date': '2099-06-10',
  'startTime': '14:10:00',
  'endTime': '15:00:00',
  'state': 'PLANNED',
  'version': version,
};
Map<String, dynamic> detail({
  String reviewStatus = 'NOT_DUE',
  int version = 5,
}) => {
  'plan': {
    'id': planId,
    'title': '软件工程复习',
    'exam': exam(linkedPlan: planId),
    'state': 'ACTIVE',
    'version': version,
    'targetScore': '88.25',
    'note': '重点看第一章',
    'sessionCount': 1,
    'reviewStatus': reviewStatus,
  },
  'sessions': [session()],
  'review': null,
};
Map<String, dynamic> contextData({bool ready = false}) => {
  'planId': planId,
  'sessionId': 'session1',
  'date': '2099-06-10',
  'startTime': '14:10:00',
  'endTime': '15:00:00',
  'semesterCode': ready ? '20260' : null,
  'campusId': ready ? '1' : null,
  'week': ready ? 9 : null,
  'weekday': 3,
  'sections': ready ? [1, 2] : [],
  'queryReady': ready,
  'requiredFields': ready
      ? []
      : ['semesterCode', 'campusId', 'week', 'sections'],
};
const filters = {
  'semesterCode': '20260',
  'semesterName': '2026-2027学年第一学期',
  'campus': {'code': '1', 'name': '安州校区'},
  'availableSemesters': [
    {'code': '20260', 'name': '2026-2027学年第一学期'},
  ],
  'campuses': [
    {'code': '1', 'name': '安州校区'},
  ],
  'buildings': [
    {'code': 'A', 'name': '教学楼'},
  ],
  'roomTypes': [],
  'sectionNumbers': [1, 2, 3, 4],
};
http.Response ok(dynamic data) => http.Response(
  jsonEncode({'success': true, 'code': 'OK', 'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  late ApiClient originalStudy;
  late ApiClient originalJw;
  late List<http.Request> requests;
  late FutureOr<http.Response> Function(http.Request) handler;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    originalStudy = StudyApi.client;
    originalJw = JwQueryApi.client;
    requests = [];
    final client = ApiClient(
      client: MockClient((r) async {
        requests.add(r);
        return await handler(r);
      }),
    );
    StudyApi.client = client;
    JwQueryApi.client = client;
    handler = (r) => throw StateError('Unexpected ${r.method} ${r.url.path}');
  });
  tearDown(() {
    StudyApi.client = originalStudy;
    JwQueryApi.client = originalJw;
  });

  test('IDs, nullable values, local times, target score and cancelled links retain semantics', () {
    final e = StudyExamView.fromJson(exam(linkedPlan: planId));
    expect(e.id, examId);
    expect(e.planId, planId);
    expect(e.displaySeatNo, '007');
    expect(e.canCreatePlan, isFalse);
    expect(normalizeStudyTime('14:10:00'), '14:10');
    expect(normalizeStudyTime('14:10:15'), '14:10:15');
    expect(
      StudyPlanDetail.fromJson(detail()).plan.formattedTargetScore,
      '88.25 分',
    );
    expect(
      StudyExamView.fromJson({...exam(), 'sourceState': 'SOURCE_MISSING'})
          .canCreatePlan,
      isFalse,
    );
  });

  test('all 15 operations use documented paths, nested rooms, version and full updates', () async {
    handler = (r) {
      final path = r.url.path;
      if (path.endsWith('/classroom-context')) return ok(contextData());
      if (path.endsWith('/classrooms')) {
        return ok({
          'context': contextData(ready: true),
          'result': {'rooms': [], 'total': 0},
        });
      }
      if (path.endsWith('/review')) {
        return ok(
          r.method == 'GET'
              ? null
              : {
                  'planId': planId,
                  'summary': '总结',
                  'weaknesses': '薄弱',
                  'nextActions': '改进',
                  'version': 2,
                },
        );
      }
      if (path.endsWith('/todos')) {
        return ok({
          'page': 1,
          'pageSize': 20,
          'total': 1,
          'items': [
            {
              'id': 'review:$planId',
              'type': 'EXAM_REVIEW',
              'planId': planId,
              'title': '复盘',
            },
          ],
        });
      }
      if (path.endsWith('/exams')) {
        return ok({
          'exams': [exam()],
        });
      }
      if (path.endsWith('/exams/$examId')) return ok(exam());
      if (path.contains('/sessions')) return ok(session());
      if (path.endsWith('/plans') && r.method == 'GET') {
        return ok({
          'items': [detail()['plan']],
        });
      }
      return ok(detail());
    };
    final draft = StudySessionDraft(
      title: '第一章',
      date: '2099-06-10',
      startTime: '14:10:00',
      endTime: '15:00:00',
    );
    await StudyApi.fetchExams();
    await StudyApi.fetchExam(examId);
    await StudyApi.createPlan(
      clientRequestId: 'fixed',
      examId: examId,
      title: '复习',
    );
    await StudyApi.fetchPlans();
    await StudyApi.fetchPlanDetail(planId);
    await StudyApi.updatePlan(
      planId: planId,
      expectedVersion: 5,
      title: '复习',
      state: 'ACTIVE',
    );
    await StudyApi.syncPlanExam(planId);
    await StudyApi.addSession(
      planId: planId,
      clientRequestId: 'fixed-session',
      schedule: draft,
    );
    await StudyApi.updateSession(
      planId: planId,
      sessionId: 'session1',
      expectedVersion: 3,
      schedule: draft,
    );
    await StudyApi.updateSessionState(
      planId: planId,
      sessionId: 'session1',
      expectedVersion: 4,
      state: 'PLANNED',
      actualMinutes: 99,
    );
    await StudyApi.fetchClassroomContext(planId: planId, sessionId: 'session1');
    final rooms = await StudyApi.fetchSessionClassrooms(
      planId: planId,
      sessionId: 'session1',
    );
    expect(rooms.context.queryReady, isTrue);
    expect(rooms.result.rooms, isEmpty);
    expect(await StudyApi.fetchReview(planId), isNull);
    await StudyApi.saveReview(
      planId: planId,
      expectedVersion: 0,
      summary: '总结',
      weaknesses: '薄弱',
      nextActions: '改进',
      examEndedConfirmed: true,
    );
    expect((await StudyApi.fetchTodos()).items.single.isReview, isTrue);
    expect(requests, hasLength(15));
    final putPlan = jsonDecode(requests[5].body) as Map;
    expect(putPlan['expectedVersion'], 5);
    expect(putPlan.containsKey('note'), isTrue);
    expect(putPlan['targetScore'], isNull);
    expect(jsonDecode(requests[8].body)['schedule']['startTime'], '14:10');
    expect(jsonDecode(requests[9].body).containsKey('actualMinutes'), isFalse);
    expect(jsonDecode(requests[13].body)['expectedVersion'], 0);
    expect(
      requests[11].url.queryParameters.containsKey('semesterCode'),
      isFalse,
    );
  });

  testWidgets(
    'exam detail reloads snapshot and opens create plan without school credentials',
    (tester) async {
      handler = (r) => ok(exam());
      await tester.pumpWidget(
        const MaterialApp(home: ExamDetailPage(examId: examId)),
      );
      await tester.pumpAndSettle();
      expect(find.text('007'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('exam-plan-action')),
      );
      await tester.tap(find.byKey(const ValueKey('exam-plan-action')));
      await tester.pumpAndSettle();
      expect(find.byType(StudyPlanFormPage), findsOneWidget);
      expect(requests.single.url.path, '/api/app/study/exams/$examId');
    },
  );

  testWidgets(
    'lost create response retries same key and same payload with form locked',
    (tester) async {
      handler = (r) async {
        if (r.method == 'POST') {
          throw const ApiException(
            code: 'TIMEOUT',
            message: '请求超时',
            kind: ApiErrorKind.timeout,
          );
        }
        return ok(detail());
      };
      await tester.pumpWidget(
        MaterialApp(
          home: StudyPlanFormPage(exam: StudyExamView.fromJson(exam())),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey('study-plan-submit-btn'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('study-plan-title-input')),
            )
            .enabled,
        isFalse,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      final posts = requests.where((r) => r.method == 'POST').toList();
      expect(posts, hasLength(2));
      expect(posts[0].body, posts[1].body);
    },
  );

  testWidgets(
    'room context must be saved before querying and preserves original schedule/version',
    (tester) async {
      var ready = false;
      handler = (r) {
        if (r.url.path.endsWith('/classrooms/filters')) return ok(filters);
        if (r.url.path.endsWith('/classroom-context')) {
          return ok(contextData(ready: ready));
        }
        if (r.method == 'PUT') {
          ready = true;
          return ok(session(version: 4));
        }
        if (r.url.path.endsWith('/classrooms')) {
          return ok({
            'context': contextData(ready: true),
            'result': {
              'semesterCode': '20260',
              'campus': {'code': '1', 'name': '安州校区'},
              'week': 9,
              'weekday': 3,
              'total': 1,
              'rooms': [
                {
                  'roomName': 'A101',
                  'campusName': '安州',
                  'type': '普通',
                  'capacity': 60,
                },
              ],
            },
          });
        }
        return ok(detail());
      };
      await tester.pumpWidget(
        const MaterialApp(
          home: StudyClassroomPage(planId: planId, sessionId: 'session1'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        requests.where((r) => r.url.path.endsWith('/classrooms')),
        isEmpty,
      );
      await tester.tap(
        find.byKey(const ValueKey('study-classroom-edit-context')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('study-context-week')),
        '9',
      );
      await tester.tap(find.widgetWithText(FilterChip, '第1节'));
      await tester.tap(find.widgetWithText(FilterChip, '第2节'));
      await tester.ensureVisible(
        find.byKey(const ValueKey('study-context-save')),
      );
      await tester.tap(find.byKey(const ValueKey('study-context-save')));
      await tester.pumpAndSettle();
      final put = requests.singleWhere((r) => r.method == 'PUT');
      final body = jsonDecode(put.body);
      expect(body['expectedVersion'], 3);
      expect(body['schedule']['title'], '复习第一章');
      expect(body['schedule']['startTime'], '14:10');
      expect(body['schedule']['sections'], '1-2');
      expect(find.text('A101'), findsOneWidget);
      expect(
        requests.indexOf(put),
        lessThan(
          requests.indexWhere((r) => r.url.path.endsWith('/classrooms')),
        ),
      );
    },
  );

  testWidgets(
    'unknown exam requires explicit confirmation and review uses its own version',
    (tester) async {
      handler = (r) {
        if (r.url.path.endsWith('/review')) {
          if (r.method == 'GET') return ok(null);
          return ok({
            'planId': planId,
            'summary': '总结',
            'weaknesses': '概念',
            'nextActions': '重练',
            'version': 1,
          });
        }
        final d = detail(reviewStatus: 'UNKNOWN');
        (d['plan'] as Map)['exam'] = {
          ...exam(),
          'endsAt': null,
          'timeStatus': 'UNKNOWN',
        };
        return ok(d);
      };
      await tester.pumpWidget(
        const MaterialApp(home: StudyReviewPage(planId: planId)),
      );
      await tester.pumpAndSettle();
      for (final pair in [
        ('summary', '总结'),
        ('weaknesses', '概念'),
        ('next-actions', '重练'),
      ]) {
        final field = find.byKey(ValueKey('study-review-${pair.$1}-input'));
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, pair.$2);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      }
      final save = find.byKey(const ValueKey('study-review-submit-btn'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(requests.where((r) => r.method == 'PUT'), isEmpty);
      final check = find.byKey(
        const ValueKey('study-review-confirm-ended-checkbox'),
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.pumpAndSettle();
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      final body = jsonDecode(
        requests.singleWhere((r) => r.method == 'PUT').body,
      );
      expect(body['examEndedConfirmed'], isTrue);
      expect(body['expectedVersion'], 0);
    },
  );

  testWidgets(
    'study todos open session by identity and refresh after state event',
    (tester) async {
      var complete = false;
      handler = (r) {
        if (r.url.path.endsWith('/todos')) {
          return ok({
            'page': 1,
            'pageSize': 20,
            'total': complete ? 0 : 1,
            'items': complete
                ? []
                : [
                    {
                      'id': 'session:session1',
                      'type': 'STUDY_SESSION',
                      'planId': planId,
                      'sessionId': 'session1',
                      'title': '学习第一章',
                    },
                  ],
          });
        }
        return ok(detail());
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: StudyTodosBody())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('学习第一章'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<StudyPlanDetailPage>(find.byType(StudyPlanDetailPage))
            .highlightSessionId,
        'session1',
      );
      complete = true;
      StudyStateEvents.changed();
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(StudyPlanDetailPage))).pop();
      await tester.pumpAndSettle();
      expect(find.text('暂无学习待办'), findsOneWidget);
    },
  );

  testWidgets(
    'home loads local todos when school exams fail and shows at most 3 items',
    (tester) async {
      handler = (r) {
        if (r.url.path.endsWith('/exams')) {
          return http.Response(
            jsonEncode({
              'success': false,
              'code': 'JW_401_02',
              'message': '未认证',
            }),
            401,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return ok({
          'items': List.generate(
            3,
            (i) => {'id': 's$i', 'planId': planId, 'title': '学习$i'},
          ),
          'total': 3,
        });
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: StudyUpcomingCard())),
      );
      await tester.pumpAndSettle();
      expect(find.text('近期安排'), findsOneWidget);
      expect(find.text('学习0'), findsOneWidget);
      expect(find.byType(ListTile), findsNWidgets(4));
    },
  );
  test(
    'malformed successful review is rejected instead of treated as empty',
    () async {
      handler = (_) => ok('broken');
      await expectLater(
        StudyApi.fetchReview(planId),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'INVALID_RESPONSE'),
        ),
      );
    },
  );

  testWidgets(
    '360px todo container separates learning and PDM counts and refreshes learning',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      handler = (_) => ok({'items': [], 'total': 2});
      await tester.pumpWidget(
        MaterialApp(
          home: MyRequestsPage(
            initialShowStudyTodos: true,
            initialPdmTasks: PdmTasks.fromJson({
              'pendingCount': 3,
              'items': [],
            }),
            requestsLoader: ({pageNum = 1, pageSize = 20, status}) async => {
              'list': [],
              'total': 0,
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('我的待办 (5)'), findsOneWidget);
      expect(find.text('学习待办 (2)'), findsOneWidget);
      expect(find.text('成长待办·PDM (3)'), findsOneWidget);
      final before = requests
          .where((r) => r.url.path.endsWith('/study/todos'))
          .length;
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();
      expect(
        requests.where((r) => r.url.path.endsWith('/study/todos')).length,
        greaterThan(before),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'session timeout keeps request identity and fields until original retry succeeds',
    (tester) async {
      handler = (r) {
        if (r.method == 'POST') {
          throw const ApiException(
            code: 'TIMEOUT',
            message: 'timeout',
            kind: ApiErrorKind.timeout,
          );
        }
        return ok(detail());
      };
      await tester.pumpWidget(
        const MaterialApp(home: StudyPlanDetailPage(planId: planId)),
      );
      await tester.pumpAndSettle();
      final add = find.byKey(const ValueKey('study-plan-add-session-btn'));
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      for (final pair in [('title', '复习'), ('date', '2099-06-10')]) {
        final field = find.byKey(ValueKey('study-session-${pair.$1}-input'));
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, pair.$2);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      }
      final save = find.byKey(const ValueKey('study-session-save-btn'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('study-session-title-input')),
            )
            .enabled,
        isFalse,
      );
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      final posts = requests.where((r) => r.method == 'POST').toList();
      expect(posts, hasLength(2));
      expect(posts[0].body, posts[1].body);
    },
  );

  testWidgets(
    'session conflict reloads parent and next write uses refreshed child version',
    (tester) async {
      var version = 3;
      handler = (r) {
        if (r.method == 'PUT') {
          version = 4;
          return http.Response(
            jsonEncode({
              'success': false,
              'code': 'STUDY_409_02',
              'message': '版本已更新',
            }),
            409,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return ok({
          ...detail(),
          'sessions': [session(version: version)],
        });
      };
      await tester.pumpWidget(
        const MaterialApp(home: StudyPlanDetailPage(planId: planId)),
      );
      await tester.pumpAndSettle();
      final cancel = find.byKey(
        const ValueKey('study-session-cancel-session1'),
      );
      for (var i = 0; i < 2; i++) {
        await tester.ensureVisible(cancel);
        await tester.pumpAndSettle();
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
      }
      final puts = requests.where((r) => r.method == 'PUT').toList();
      expect(puts, hasLength(2));
      expect(jsonDecode(puts[0].body)['expectedVersion'], 3);
      expect(jsonDecode(puts[1].body)['expectedVersion'], 4);
    },
  );

  testWidgets(
    'known future exam cannot create a review through direct navigation',
    (tester) async {
      handler = (r) => ok(r.url.path.endsWith('/review') ? null : detail());
      await tester.pumpWidget(
        const MaterialApp(home: StudyReviewPage(planId: planId)),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('study-review-submit-btn')),
        findsNothing,
      );
      expect(requests.where((r) => r.method == 'PUT'), isEmpty);
    },
  );
  testWidgets(
    'plan editing conflict loads latest fields and retries using the latest plan version',
    (tester) async {
      handler = (r) {
        if (r.method == 'PUT') {
          return http.Response(
            jsonEncode({
              'success': false,
              'code': 'STUDY_409_02',
              'message': '版本已更新',
            }),
            409,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return ok(detail(version: 9));
      };
      await tester.pumpWidget(
        MaterialApp(
          home: StudyPlanFormPage(
            existingPlan: StudyPlanDetail.fromJson(detail()).plan,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('study-plan-submit-btn'));
      for (var i = 0; i < 2; i++) {
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
      }
      final puts = requests.where((r) => r.method == 'PUT').toList();
      expect(puts, hasLength(2));
      expect(jsonDecode(puts[0].body)['expectedVersion'], 5);
      expect(
        requests.map((r) => '${r.method} ${r.url.path}').toList(),
        contains('GET /api/app/study/plans/$planId'),
      );
      expect(jsonDecode(puts[1].body)['expectedVersion'], 9);
    },
  );
}
