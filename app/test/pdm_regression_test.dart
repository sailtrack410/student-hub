import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartcampus_app/api/api_client.dart';
import 'package:smartcampus_app/api/pdm_api.dart';
import 'package:smartcampus_app/models/pdm_models.dart';
import 'package:smartcampus_app/pages/pdm/pdm_growth_page.dart';
import 'package:smartcampus_app/pages/pdm/pdm_notification_list_page.dart';

http.Response ok(dynamic content) => http.Response(
  jsonEncode({
    'success': true,
    'code': 'OK',
    'data': {'source': 'PDM', 'content': content},
  }),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
Map<String, dynamic> page(
  String period,
  List<Map<String, dynamic>> items, {
  int? total,
}) => {
  'period': period,
  'page': 1,
  'pageSize': 20,
  'total': total ?? items.length,
  'items': items,
};
const connected = PdmOverview(connection: PdmConnection(status: 'CONNECTED'));

void main() {
  late ApiClient previous;
  late List<http.Request> requests;
  late Future<http.Response> Function(http.Request) handler;
  setUp(() {
    previous = PdmApi.client;
    requests = [];
    PdmApi.client = ApiClient(
      client: MockClient((req) {
        requests.add(req);
        return handler(req);
      }),
    );
  });
  tearDown(() {
    PdmApi.client = previous;
  });
  Future<void> wide(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: child));
  }

  testWidgets('switching period keeps MONTH after late WEEK response', (
    tester,
  ) async {
    final week = Completer<http.Response>();
    handler = (req) async {
      if (req.url.path.endsWith('/records')) {
        if (req.url.queryParameters['period'] == 'WEEK') return week.future;
        return ok(
          page('MONTH', [
            {'id': 'month-id', 'startDate': '2026-10-01'},
          ]),
        );
      }
      return ok({
        'detail': {'id': 'week-id', 'startDate': '2026-11-02'},
        'mentorReviews': [],
      });
    };
    await wide(
      tester,
      const PdmGrowthPage(initialTabIndex: 2, initialOverview: connected),
    );
    await tester.pump();
    await tester.tap(find.text('月记录'));
    await tester.pumpAndSettle();
    expect(find.text('2026-10-01'), findsOneWidget);
    week.complete(
      ok(
        page('WEEK', [
          {'id': 'week-id', 'startDate': '2026-11-02'},
        ]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2026-10-01'), findsOneWidget);
    expect(find.text('2026-11-02'), findsNothing);
  });

  testWidgets('pagination requests page 2 and displays remaining rows', (
    tester,
  ) async {
    handler = (req) async {
      final second = req.url.queryParameters['page'] == '2';
      final data = page(
        'WEEK',
        List.generate(
          second ? 5 : 20,
          (i) => {
            'id': 'id-${second ? i + 20 : i}',
            'startDate':
                'row-${(second ? i + 20 : i).toString().padLeft(2, '0')}',
          },
        ),
        total: 25,
      );
      data['page'] = second ? 2 : 1;
      return ok(data);
    };
    await wide(
      tester,
      const PdmGrowthPage(initialTabIndex: 2, initialOverview: connected),
    );
    await tester.pumpAndSettle();
    await tester.fling(
      find.byType(ListView).last,
      const Offset(0, -4000),
      2000,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一页'));
    await tester.pumpAndSettle();
    expect(
      requests.where((r) => r.url.queryParameters['page'] == '2').length,
      1,
    );
    expect(find.text('row-24'), findsOneWidget);
  });

  testWidgets('force sync refreshes active record list', (tester) async {
    handler = (req) async {
      if (req.url.path.endsWith('/sync')) {
        return ok({
          'connection': {'status': 'CONNECTED'},
        });
      }
      return ok(
        page('WEEK', [
          {'id': 'old', 'startDate': '2026-11-02'},
        ]),
      );
    };
    await wide(
      tester,
      const PdmGrowthPage(initialTabIndex: 2, initialOverview: connected),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('强制同步'));
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.url.path.endsWith('/sync')).length, 1);
    expect(
      requests.where((r) => r.url.path.endsWith('/records')).length,
      greaterThanOrEqualTo(2),
    );
  });

  testWidgets('term selection follows current flag', (tester) async {
    handler = (req) async {
      if (req.url.path.endsWith('/term-options')) {
        return ok([
          {
            'label': '2025-2026学年第二学期',
            'academicYear': '2025',
            'termType': '2',
            'current': '0',
          },
          {
            'label': '2026-2027学年第一学期',
            'academicYear': '2026',
            'termType': '1',
            'current': '1',
          },
        ]);
      }
      return ok(null);
    };
    await wide(
      tester,
      const PdmGrowthPage(initialTabIndex: 1, initialOverview: connected),
    );
    await tester.pumpAndSettle();
    final goal = requests.lastWhere((r) => r.url.path.endsWith('/term-goal'));
    expect(goal.url.queryParameters['academicYear'], '2026');
    expect(goal.url.queryParameters['termType'], '1');
  });

  testWidgets(
    'notification detail failure is visible even with cached initial notice',
    (tester) async {
      handler = (req) async => http.Response(
        jsonEncode({
          'success': false,
          'code': 'PDM_404_01',
          'message': '通知不存在',
        }),
        404,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
      await wide(
        tester,
        const PdmNotificationDetailPage(
          notificationId: 'stale-id',
          initial: PdmNotice(id: 'stale-id', title: '旧通知', description: '旧正文'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('旧正文'), findsOneWidget);
      expect(find.text('通知不存在'), findsOneWidget);
    },
  );
  testWidgets(
    'plan contents render planContent text without raw object metadata',
    (tester) async {
      handler = (req) async => ok({
        'period': 'MONTH',
        'kind': 'PLAN',
        'detail': {
          'projectList': [
            {
              'planTypeName': '课程',
              'planContents': [
                {
                  'id': 'item-id',
                  'planContent': '复习课程知识',
                  'star': '0',
                  'projectNo': null,
                },
              ],
            },
          ],
        },
        'mentorReviews': [],
        'mentorReviewsStatus': 'EMPTY',
      });
      await wide(
        tester,
        const PdmRecordDetailPage(
          recordId: 'record-id',
          period: 'MONTH',
          initialKind: 'PLAN',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('复习课程知识'), findsOneWidget);
      expect(find.textContaining('planContent:'), findsNothing);
      expect(find.textContaining('projectNo: null'), findsNothing);
    },
  );
  testWidgets('submission badge does not use plan evaluation label', (
    tester,
  ) async {
    handler = (req) async => ok(
      page('MONTH', [
        {
          'id': 'r1',
          'startDate': '2026-10-01',
          'planStateName': '已评价',
          'state': '0',
          'planState': '1',
          'weekPlanState': '0',
          'weekSummaryState': '0',
          'reviewState': '0',
        },
      ]),
    );
    await wide(
      tester,
      const PdmGrowthPage(
        initialTabIndex: 2,
        initialRecordPeriod: 'MONTH',
        initialOverview: connected,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('评价：待评价'), findsOneWidget);
    expect(find.text('提交：已评价'), findsNothing);
  });

  testWidgets(
    'third classroom credit renders actual okScore instead of empty state',
    (tester) async {
      handler = (req) async => ok({
        'credits': {
          'pdmCredit': {'required': 175, 'completed': 42.5, 'remaining': 132.5},
          'second': {'okScore': '0', 'noScore': '0'},
          'third': {'okScore': '0.5', 'noScore': '3.5'},
        },
        'abilities': [],
        'statistics': [],
        'assessment': {},
        'graduation': {},
        'employment': null,
        'capProjects': {},
      });
      await wide(
        tester,
        const PdmGrowthPage(initialTabIndex: 3, initialOverview: connected),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('0.5'), findsOneWidget);
    },
  );
  for (final period in ['WEEK', 'MONTH']) {
    testWidgets('$period separates summary completion and plan review fields', (
      tester,
    ) async {
      handler = (req) async => ok(
        page(period, [
          {
            'id': 'r1',
            'startDate': '2026-10-01',
            'state': '1',
            'planStateName': '已评价',
            'planState': '1',
            'weekPlanState': '0',
            'reviewState': '0',
            'weekSummaryState': '1',
          },
        ]),
      );
      await wide(
        tester,
        PdmGrowthPage(
          initialTabIndex: 2,
          initialRecordPeriod: period,
          initialOverview: connected,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('总结：已总结'), findsOneWidget);
      expect(find.text('评价：已评价'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pdm-kind-PLAN')));
      await tester.pumpAndSettle();
      expect(find.text(period == 'WEEK' ? '评价：待评价' : '评价：已评价'), findsOneWidget);
      expect(find.textContaining('提交：'), findsNothing);
    });
  }

  testWidgets(
    'DAY has summary state and does not invent unsupported mentor review',
    (tester) async {
      handler = (req) async => ok(
        page('DAY', [
          {
            'id': 'r1',
            'startDate': '2026-10-01',
            'state': '0',
            'reviewState': '1',
          },
        ]),
      );
      await wide(
        tester,
        const PdmGrowthPage(
          initialTabIndex: 2,
          initialRecordPeriod: 'DAY',
          initialOverview: connected,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('总结：待总结'), findsOneWidget);
      expect(find.textContaining('评价：'), findsNothing);
    },
  );

  testWidgets('zero classroom credits stay numeric and noScore is displayed', (
    tester,
  ) async {
    handler = (req) async => ok({
      'credits': {
        'second': {'okScore': 0, 'noScore': '0'},
        'third': {'okScore': '0.5', 'noScore': '3.5'},
      },
    });
    await wide(
      tester,
      const PdmGrowthPage(initialTabIndex: 3, initialOverview: connected),
    );
    await tester.pumpAndSettle();
    expect(find.text('已获 0 学分\n未获 0 学分'), findsOneWidget);
    expect(find.text('已获 0.5 学分\n未获 3.5 学分'), findsOneWidget);
    expect(find.text('暂无学分记录'), findsNothing);
  });

  for (final tab in [1, 3]) {
    testWidgets('force sync reloads active tab $tab', (tester) async {
      handler = (req) async {
        if (req.url.path.endsWith('/sync')) {
          return ok({
            'connection': {'status': 'CONNECTED'},
          });
        }
        if (req.url.path.endsWith('/term-options')) {
          return ok([
            {'academicYear': '2026', 'termType': '1', 'current': '1'},
          ]);
        }
        if (req.url.path.endsWith('/term-goal')) return ok(null);
        return ok({});
      };
      await wide(
        tester,
        PdmGrowthPage(initialTabIndex: tab, initialOverview: connected),
      );
      await tester.pumpAndSettle();
      final suffix = tab == 1 ? '/term-goal' : '/achievements';
      expect(requests.where((r) => r.url.path.endsWith(suffix)).length, 1);
      await tester.tap(find.byTooltip('强制同步'));
      await tester.pumpAndSettle();
      expect(requests.where((r) => r.url.path.endsWith(suffix)).length, 2);
    });
  }

  testWidgets(
    'late failed WEEK request does not replace successful MONTH page',
    (tester) async {
      final week = Completer<http.Response>();
      handler = (req) async => req.url.queryParameters['period'] == 'WEEK'
          ? week.future
          : ok(
              page('MONTH', [
                {'id': 'month', 'startDate': '2026-10-01'},
              ]),
            );
      await wide(
        tester,
        const PdmGrowthPage(initialTabIndex: 2, initialOverview: connected),
      );
      await tester.pump();
      await tester.tap(find.text('月记录'));
      await tester.pumpAndSettle();
      week.complete(
        http.Response(
          jsonEncode({
            'success': false,
            'code': 'PDM_502_01',
            'message': '旧周请求失败',
          }),
          502,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2026-10-01'), findsOneWidget);
      expect(find.text('旧周请求失败'), findsNothing);
    },
  );

  testWidgets('record detail keeps selected PLAN after late SUMMARY response', (
    tester,
  ) async {
    final summary = Completer<http.Response>();
    handler = (req) async {
      if (req.url.queryParameters['kind'] == 'SUMMARY') return summary.future;
      return ok({
        'period': 'MONTH',
        'kind': 'PLAN',
        'detail': {'summary': '当前目标内容'},
        'mentorReviews': [],
      });
    };
    await wide(
      tester,
      const PdmRecordDetailPage(recordId: 'r1', period: 'MONTH'),
    );
    await tester.pump();
    await tester.tap(find.text('目标计划'));
    await tester.pumpAndSettle();
    summary.complete(
      ok({
        'period': 'MONTH',
        'kind': 'SUMMARY',
        'detail': {'summary': '过期总结内容'},
        'mentorReviews': [],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('当前目标内容'), findsOneWidget);
    expect(find.text('过期总结内容'), findsNothing);
  });

  testWidgets(
    'cached notice retry clears error and reads latest successful detail',
    (tester) async {
      var fail = true;
      handler = (req) async {
        if (fail) {
          return http.Response(
            jsonEncode({
              'success': false,
              'code': 'PDM_404_01',
              'message': '通知不存在',
            }),
            404,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'code': 'OK',
            'data': {
              'id': 'notice',
              'title': '更新通知',
              'description': '最新正文',
              'read': true,
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      };
      await wide(
        tester,
        const PdmNotificationDetailPage(
          notificationId: 'notice',
          initial: PdmNotice(id: 'notice', title: '旧通知', description: '旧正文'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('通知不存在'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('pdm-notice-mark-read-button')),
        findsNothing,
      );
      fail = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('通知不存在'), findsNothing);
      expect(find.text('最新正文'), findsOneWidget);
      expect(find.text('旧正文'), findsNothing);
    },
  );
}
