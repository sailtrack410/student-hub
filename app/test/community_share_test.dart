import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartcampus_app/pages/community/community_home_page.dart';
import 'package:smartcampus_app/pages/community/post_detail_page.dart';
import 'package:smartcampus_app/services/community_interaction_store.dart';
import 'community_interaction_test.dart' as fixtures;
import 'package:smartcampus_app/api/community_api.dart';
import 'package:smartcampus_app/models/community_models.dart';
import 'package:smartcampus_app/pages/community/community_share_sheet.dart';

CommunityPost sharePost({String title = ' 校园活动 ', String? slug = 'ABC234xy'}) =>
    CommunityPost(
      id: '9',
      authorId: 'a',
      authorName: '同学',
      authorLevel: 'Lv.1',
      timeAgo: '刚刚',
      location: '校园',
      title: title,
      content: '这段正文不应进入剪贴板和系统分享',
      shareSlug: slug,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final detail in [false, true]) {
    testWidgets('${detail ? '详情' : '列表'}更多菜单只复制链接', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      final store = CommunityInteractionStore(accountId: 'viewer', gateway: fixtures.FakeGateway());
      addTearDown(store.dispose);
      tester.view.physicalSize = const Size(430, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: detail
          ? PostDetailPage(post: sharePost(), interactionStore: store)
          : CommunityHomePage(initialPosts: [sharePost()], interactionStore: store)));
      await tester.pumpAndSettle();
      await tester.tap(detail
          ? find.byIcon(Icons.more_horiz_rounded).first
          : find.byTooltip('帖子更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制链接'));
      await tester.pumpAndSettle();
      expect(copied, 'https://mycc.sailtrack.cn/c/ABC234xy');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('分享只包含标题和链接，空标题及空分享码可回退', () {
    expect(
      CommunityApi.shareTextOf(sharePost()),
      '校园活动\nhttps://mycc.sailtrack.cn/c/ABC234xy',
    );
    expect(
      CommunityApi.shareTextOf(sharePost(title: ' ', slug: ' ')),
      'https://mycc.sailtrack.cn/c/9',
    );
    expect(
      CommunityApi.shareLinkOf(sharePost(slug: null)),
      'https://mycc.sailtrack.cn/c/9',
    );
  });

  testWidgets('系统分享传递标题和链接，且不写入剪贴板', (tester) async {
    MethodCall? shared;
    var clipboardWrites = 0;
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      shared = call;
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') clipboardWrites++;
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => CommunityShareSheet.show(context, sharePost()),
              child: const Text('打开分享'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开分享'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标题＋链接分享'));
    await tester.pumpAndSettle();
    expect(shared?.method, 'share');
    expect(
      shared?.arguments['text'],
      '校园活动\nhttps://mycc.sailtrack.cn/c/ABC234xy',
    );
    expect(shared?.arguments['subject'], '校园活动');
    expect(clipboardWrites, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('复制操作只写入规范分享链接', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => CommunityShareSheet.show(context, sharePost()),
              child: const Text('打开分享'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开分享'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(RegExp('复制(内容|链接)')));
    await tester.pumpAndSettle();
    expect(copied, 'https://mycc.sailtrack.cn/c/ABC234xy');
  });
}
