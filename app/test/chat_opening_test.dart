import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartcampus_app/pages/community/chat_detail_page.dart';

Map<String, dynamic> _message(int id, String text, {bool outgoing = false}) => {
  'messageId': '$id',
  'senderId': outgoing ? '77' : '42',
  'receiverId': outgoing ? '42' : '77',
  'content': text,
  'createdAt': '2026-12-17T09:30:00',
  'deliveredAt': '2026-12-17T09:31:00',
  'readAt': '2026-12-17T09:31:00',
};

void main() {
  // CommunityApi 复用同一个 HTTP 客户端，每次打开时重置服务端数据。
  final history = <Map<String, dynamic>>[];
  final client = MockClient((request) async {
    Object? data;
    if (request.url.path == '/api/app/community/messages') {
      if (request.method == 'GET') {
        data = history;
      } else if (request.method == 'POST') {
        final text = jsonDecode(request.body)['content'] as String;
        history.add(_message(history.length + 1, text, outgoing: true));
        data = history.last;
      }
    } else if (request.url.path.contains('presence')) {
      data = [];
    }
    return http.Response(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });

  Future<void> openChat(
    WidgetTester tester, {
    int count = 100,
    bool mixed = false,
    bool disableAnimations = false,
  }) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    history.clear();
    for (var i = 1; i <= count; i++) {
      final extra = mixed && i > 65 && i < count ? '\n第二行\n第三行\n第四行' : '';
      history.add(_message(i, '消息$i$extra', outgoing: i.isEven));
    }
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(disableAnimations: disableAnimations),
              child: const ChatDetailPage(peerId: '42', peerName: '同学'),
            ),
          ),
        ),
      );
      // 仅处理异步响应和首帧布局，不推进动画时间。
      await tester.pump();
      await tester.pump();
    }, () => client);
  }

  testWidgets('空会话显示提示，短会话自上而下按时间排列', (tester) async {
    await openChat(tester, count: 0);
    expect(find.text('开始和同学聊天吧'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await openChat(tester, count: 3);
    final first = tester.getCenter(find.text('消息1')).dy;
    final second = tester.getCenter(find.text('消息2')).dy;
    final third = tester.getCenter(find.text('消息3')).dy;
    expect(first, lessThan(second));
    expect(second, lessThan(third));
    expect(find.text('消息3').hitTestable(), findsOneWidget);
  });

  for (final reduced in [false, true]) {
    testWidgets('长短消息混排时首帧和键盘弹出后都能看到最新消息，减少动画=$reduced', (tester) async {
      await openChat(tester, mixed: true, disableAnimations: reduced);
      final latest = find.text('消息100').hitTestable();
      expect(latest, findsOneWidget);
      final initialY = tester.getCenter(latest).dy;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(tester.getCenter(latest).dy, initialY);

      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      expect(latest, findsOneWidget);
      expect(tester.getCenter(latest).dy, lessThan(initialY));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.getCenter(latest).dy, initialY);
    });
  }

  testWidgets('上滑查看历史后发送消息，返回底部并显示服务端确认的消息', (tester) async {
    await openChat(tester);
    expect(find.text('消息100').hitTestable(), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('消息100').hitTestable(), findsNothing);

    await tester.enterText(find.byType(TextField), '新消息');
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(history.last['content'], '新消息');
    expect(find.text('新消息').hitTestable(), findsOneWidget);
    expect(
      tester.getCenter(find.text('消息100')).dy,
      lessThan(tester.getCenter(find.text('新消息')).dy),
    );
  });
}
