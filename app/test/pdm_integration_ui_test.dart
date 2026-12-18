import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartcampus_app/api/api_client.dart';
import 'package:smartcampus_app/api/pdm_api.dart';
import 'package:smartcampus_app/models/pdm_models.dart';
import 'package:smartcampus_app/pages/pdm/pdm_connection_page.dart';
import 'package:smartcampus_app/pages/pdm/pdm_growth_page.dart';
import 'package:smartcampus_app/pages/pdm/pdm_notification_list_page.dart';
import 'package:smartcampus_app/pages/service/my_requests_page.dart';

void main() {
  late ApiClient originalClient;
  late List<http.Request> requests;
  late http.Response Function(http.Request) handler;

  http.Response jsonResponse(
    int statusCode,
    Map<String, dynamic> body,
  ) {
    return http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  setUp(() {
    originalClient = PdmApi.client;
    requests = [];
    PdmApi.client = ApiClient(
      client: MockClient((req) async {
        requests.add(req);
        return handler(req);
      }),
    );
  });

  tearDown(() {
    PdmApi.client = originalClient;
  });

  test('formatPdmFinishRate converts 0.9 to 90% and preserves null', () {
    expect(formatPdmFinishRate(null), isNull);
    expect(formatPdmFinishRate(0.9), '90%');
    expect(formatPdmFinishRate(0.855), '85.5%');
    expect(formatPdmFinishRate(1), '100%');
  });

  test('PdmRecordsPage.fromJson accepts string total, numeric total, and null', () {
    final fromString = PdmRecordsPage.fromJson({
      'period': 'WEEK',
      'page': '1',
      'pageSize': '20',
      'total': '10',
      'items': [
        {'id': 'rec-1', 'startDate': '2026-10-01'},
      ],
    });
    expect(fromString.total, 10);
    expect(fromString.page, 1);
    expect(fromString.items.length, 1);

    final fromZeroString = PdmRecordsPage.fromJson({
      'period': 'MONTH',
      'total': '0',
      'items': [],
    });
    expect(fromZeroString.total, 0);
  });

  test('Term label and profile termDisplayText avoid duplicate or inverted semester names', () {
    expect(
      formatPdmTermOptionLabel({
        'label': '2026-2027学年第一学期',
        'academicYear': '2026',
        'termType': '1',
      }),
      '2026-2027学年第一学期',
    );
    expect(
      formatPdmTermOptionLabel({
        'academicYear': '2025',
        'termType': '2',
      }),
      '2025学年第二学期',
    );
    const profile = PdmProfile(
      pdmUserId: 'u1',
      studentNo: '20230001',
      academicYear: '2026',
      academicYearName: '2026-2027学年第一学期',
      term: '1',
    );
    expect(profile.termDisplayText, '2026-2027学年第一学期');
  });

  test('parsePdmNoticeHtml strips HTML tags and extracts safe links', () {
    const html =
        '<p>各位同学：&nbsp;请点击<a href="https://pdm.mycc.edu.cn/doc/guide.pdf">查看操作指南</a>，切勿泄露账号。</p><br/><div>谢谢配合！</div>';
    final parsed = parsePdmNoticeHtml(html);
    expect(parsed.plainText.contains('<p>'), isFalse);
    expect(parsed.plainText.contains('&nbsp;'), isFalse);
    expect(parsed.plainText, contains('各位同学： 请点击查看操作指南，切勿泄露账号。'));
    expect(parsed.plainText, contains('谢谢配合！'));
    expect(parsed.links.length, 1);
    expect(parsed.links.first.label, '查看操作指南');
    expect(parsed.links.first.url, 'https://pdm.mycc.edu.cn/doc/guide.pdf');
  });

  testWidgets(
    'PdmConnectionPage prompts for replace=true when server returns PDM_409_02 and does not duplicate term name',
    (tester) async {
      handler = (req) {
        if (req.url.path == '/api/app/pdm/connection' && req.method == 'GET') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'status': 'CONNECTED',
              'source': 'PDM',
              'account': {
                'pdmUserId': 'u-old',
                'studentNo': '20230001',
                'name': '旧同学',
                'academicYearName': '2026-2027学年第一学期',
                'term': '1',
              },
              'identityVerified': false,
            },
          });
        }
        if (req.url.path == '/api/app/pdm/import' && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (body['replace'] != true) {
            return jsonResponse(409, {
              'success': false,
              'code': 'PDM_409_02',
              'message': '连接账号已变化，请刷新后确认替换',
            });
          }
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'status': 'CONNECTED',
              'source': 'PDM',
              'account': {
                'pdmUserId': 'u-new',
                'studentNo': '20230002',
                'name': '新同学',
              },
              'identityVerified': false,
            },
          });
        }
        return jsonResponse(404, {'success': false, 'code': 'NOT_FOUND'});
      };

      await tester.pumpWidget(const MaterialApp(home: PdmConnectionPage()));
      await tester.pumpAndSettle();

      expect(find.text('旧同学'), findsOneWidget);
      expect(find.text('2026-2027学年第一学期'), findsOneWidget);
      expect(find.textContaining('第一学期 · 第二学期'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('pdm-import-url-input')),
        'https://pdm.mycc.edu.cn/pdm/pdmui/student/mb/index.html?Authorization=TOKEN#/home',
      );
      await tester.tap(find.byKey(const ValueKey('pdm-import-submit-button')));
      await tester.pumpAndSettle();

      expect(find.text('确认替换连接的 PDM 账号？'), findsOneWidget);
      await tester.tap(find.text('确认替换'));
      await tester.pumpAndSettle();

      expect(find.text('新同学'), findsOneWidget);
      final imports = requests
          .where((r) => r.url.path == '/api/app/pdm/import')
          .toList();
      expect(imports.length, 2);
      expect(jsonDecode(imports[0].body)['replace'], isFalse);
      expect(jsonDecode(imports[1].body)['replace'], isTrue);
    },
  );

  testWidgets(
    'MyRequestsPage switches to PDM todos tab, shows 待处理 when dueDate is null, and navigates to clean term goal empty state',
    (tester) async {
      handler = (req) {
        if (req.url.path == '/api/app/pdm/todos') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'source': 'PDM',
              'syncedAt': '2026-11-07T00:00:00Z',
              'content': {
                'pendingCount': 1,
                'completedCount': 0,
                'items': [
                  {
                    'id': 'sha256-todo-1',
                    'upstreamId': null,
                    'title': '本学期目标待提交',
                    'description': '本学期目标待提交',
                    'type': '96',
                    'status': 'PENDING',
                    'dueDate': null,
                    'action': {'target': 'PDM_TERM_GOAL', 'parameters': {}},
                  },
                ],
              },
            },
          });
        }
        if (req.url.path == '/api/app/pdm/overview') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'source': 'PDM',
              'syncedAt': '2026-11-07T00:00:00Z',
              'content': {
                'connection': {'status': 'CONNECTED'},
                'mentorStatus': 'UNBOUND',
                'todos': {'pendingCount': 1, 'completedCount': 0, 'items': []},
                'notifications': {'unreadCount': 0, 'items': []},
                'credits': {
                  'pdmCredit': {'required': 10, 'completed': 3, 'remaining': 7},
                },
              },
            },
          });
        }
        if (req.url.path == '/api/app/pdm/term-options') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'source': 'PDM',
              'content': [
                {
                  'label': '2026-2027学年第一学期',
                  'academicYear': '2026',
                  'termType': '1',
                  'current': '1',
                },
              ],
            },
          });
        }
        if (req.url.path == '/api/app/pdm/term-goal') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {'source': 'PDM', 'content': null},
          });
        }
        return jsonResponse(200, {'success': true, 'data': {}});
      };

      await tester.pumpWidget(
        MaterialApp(
          home: MyRequestsPage(
            initialShowPdmTodos: true,
            requestsLoader:
                ({int pageNum = 1, int pageSize = 20, String? status}) async =>
                    {'records': [], 'total': 0},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('本学期目标待提交'), findsOneWidget);
      expect(find.text('待处理'), findsWidgets);
      expect(find.text('查看学期目标'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pdm-todo-sha256-todo-1')));
      await tester.pumpAndSettle();

      expect(find.byType(PdmGrowthPage), findsOneWidget);
      expect(find.text('2026-2027学年第一学期'), findsOneWidget);
      expect(find.text('本学期暂无目标'), findsOneWidget);
      expect(find.textContaining('content=null'), findsNothing);
    },
  );

  testWidgets(
    'PdmNotificationListPage strips HTML in list/detail and updates unread count even on system back pop',
    (tester) async {
      const noticeId =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      var isReadOnServer = false;
      handler = (req) {
        if (req.url.path == '/api/app/pdm/notifications' &&
            req.method == 'GET') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'source': 'PDM',
              'content': {
                'unreadCount': isReadOnServer ? 0 : 1,
                'readScope': 'LOCAL_WITH_UPSTREAM_STATE',
                'items': [
                  {
                    'id': noticeId,
                    'title': '导师审阅提醒',
                    'description':
                        '<p>您的周总结已由导师审阅，请点击<a href="https://pdm.mycc.edu.cn/guide">查看详情</a>。</p>',
                    'read': isReadOnServer,
                  },
                ],
              },
            },
          });
        }
        if (req.url.path == '/api/app/pdm/notifications/$noticeId' &&
            req.method == 'GET') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'id': noticeId,
              'title': '导师审阅提醒',
              'description':
                  '<p>您的周总结已由导师审阅，请点击<a href="https://pdm.mycc.edu.cn/guide">查看详情</a>。</p>',
              'read': isReadOnServer,
            },
          });
        }
        if (req.url.path == '/api/app/pdm/notifications/$noticeId/read' &&
            req.method == 'POST') {
          isReadOnServer = true;
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': null,
          });
        }
        return jsonResponse(404, {'success': false, 'code': 'NOT_FOUND'});
      };

      await tester.pumpWidget(
        const MaterialApp(home: PdmNotificationListPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text('PDM 成长通知 (1)'), findsOneWidget);
      expect(find.textContaining('<p>'), findsNothing);
      expect(find.text('您的周总结已由导师审阅，请点击查看详情。'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('pdm-notice-$noticeId')));
      await tester.pumpAndSettle();

      expect(find.text('相关链接 / 附件地址'), findsOneWidget);
      expect(find.text('查看详情'), findsOneWidget);

      // Simulate Android system back (pop without returning result)
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pop();
      await tester.pumpAndSettle();

      // List title should immediately reflect 0 unread
      expect(find.text('PDM 成长通知'), findsOneWidget);
      expect(find.text('PDM 成长通知 (1)'), findsNothing);
    },
  );

  testWidgets(
    'PdmGrowthPage handles string total records at 360dp without overflow, and distinguishes mentorStatus / mentorReviewsStatus degradation',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      handler = (req) {
        if (req.url.path == '/api/app/pdm/overview') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'source': 'PDM',
              'syncedAt': '2026-11-07T00:00:00Z',
              'content': {
                'connection': {'status': 'CONNECTED'},
                'mentor': null,
                'mentorStatus': 'UNAVAILABLE',
                'todos': {'pendingCount': 0, 'completedCount': 1, 'items': []},
                'notifications': {'unreadCount': 2, 'items': []},
                'credits': {
                  'pdmCredit': {
                    'required': 175,
                    'completed': 44.5,
                    'remaining': 130.5,
                  },
                },
              },
            },
          });
        }
        if (req.url.path == '/api/app/pdm/records') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'source': 'PDM',
              'content': {
                'period': 'WEEK',
                'page': 1,
                'pageSize': 20,
                'total': '10',
                'items': [
                  {
                    'id': 'rec-100',
                    'startDate': '2026-10-01',
                    'endDate': '2026-10-07',
                    'finishRate': 0.9,
                    'planStateName': '已提交',
                    'reviewState': '0',
                  },
                ],
              },
            },
          });
        }
        if (req.url.path == '/api/app/pdm/records/rec-100') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'source': 'PDM',
              'content': {
                'period': 'WEEK',
                'kind': 'SUMMARY',
                'detail': {
                  'id': 'rec-100',
                  'startDate': '2026-10-01',
                  'finishRate': 0.9,
                  'summary': '<p>完成了第一阶段开发</p>',
                },
                'mentorReviews': [],
                'mentorReviewsStatus': 'UNAVAILABLE',
              },
            },
          });
        }
        if (req.url.path == '/api/app/pdm/achievements') {
          return jsonResponse(200, {
            'success': true,
            'code': 'OK',
            'data': {
              'source': 'PDM',
              'content': {
                'credits': {
                  'pdmCredit': {'required': 175, 'completed': 44.5, 'remaining': 130.5},
                  'second': {},
                  'third': {},
                },
                'abilities': [
                  {'categoryName': '专业技能', 'score': 85, 'sortOrder': 1},
                ],
                'statistics': [
                  {'certificateTypeName': '学科竞赛', 'num': 2},
                ],
                'assessment': {'overallScore': 88, 'grade': null},
                'graduation': {
                  'studentNo': null,
                  'reportStatus': null,
                  'firstDraftStatus': null,
                  'finalDraftStatus': null,
                },
                'employment': null,
                'capProjects': {
                  'assistantList': [],
                  'foundingList': [],
                  'experimentalClassList': [],
                },
              },
            },
          });
        }
        return jsonResponse(200, {'success': true, 'data': {}});
      };

      await tester.pumpWidget(const MaterialApp(home: PdmGrowthPage()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'overview overflow');

      // Overview: mentorStatus=UNAVAILABLE shows retryable banner instead of "暂未绑定导师"
      expect(find.text('导师信息暂不可用'), findsOneWidget);
      expect(find.byKey(const ValueKey('pdm-overview-mentor-retry')), findsOneWidget);

      // Switch to Tab 2 (目标总结) and verify no overflow and string total "10" works
      await tester.tap(find.text('目标总结'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'records tab overflow');
      expect(find.text('共 10 条'), findsOneWidget);
      expect(find.text('2026-10-01 至 2026-10-07'), findsOneWidget);

      // Open record detail and verify mentorReviewsStatus=UNAVAILABLE shows retry
      await tester.tap(find.byKey(const ValueKey('pdm-record-rec-100')));
      await tester.pumpAndSettle();
      expect(find.text('完成了第一阶段开发'), findsOneWidget);
      expect(find.text('导师评价暂不可用，记录详情不受影响'), findsOneWidget);
      expect(find.byKey(const ValueKey('pdm-record-reviews-retry')), findsOneWidget);

      // Go back and switch to Tab 3 (成长成果) to verify clean empty states without raw Map
      Navigator.of(tester.element(find.byType(PdmRecordDetailPage))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('成长成果'));
      await tester.pumpAndSettle();

      expect(find.text('学科竞赛：2'), findsOneWidget);
      expect(find.text('毕业设计：当前阶段暂无开题或稿件记录'), findsOneWidget);
      expect(find.textContaining('{studentNo:'), findsNothing);
      expect(find.textContaining('等级：—'), findsNothing);
    },
  );
}
