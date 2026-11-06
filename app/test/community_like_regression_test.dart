import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartcampus_app/api/community_api.dart';
import 'package:smartcampus_app/pages/community/post_detail_page.dart';
import 'package:smartcampus_app/services/community_interaction_store.dart';

import 'community_interaction_test.dart' as fixtures;

/// 回归：点赞误报失败（修复提交 5dfc3f8）。
///
/// 根因：ApiClient 成功时已剥掉 Result 外层、只返回 data，客户端却仍按
/// `{success:true, data:{...}}` 校验，导致服务端明明成功也走失败分支。
/// 契约依据（服务端 DTO）：
///   CommunityPostResponse    -> postId / liked / likeCount
///   CommunityCommentResponse -> commentId / liked / likeCount
/// 本文件锁定「剥壳后按 data 内字段判定」的行为，防止再次回退。
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('帖子点赞契约', () {
    test('剥壳后的 liked/likeCount 判定为成功', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);
      client.response = {'postId': 12, 'liked': true, 'likeCount': 31};

      final liked = await api.togglePostLikeResultRaw('12');

      expect(liked, isNotNull);
      expect(liked!.isLiked, isTrue);
      expect(liked.likeCount, 31);
      expect(client.lastPath, '/api/app/community/posts/12/like');
    });

    test('取消点赞 liked=false 也是成功，不能当成失败', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);
      client.response = {'postId': 12, 'liked': false, 'likeCount': 30};

      final result = await api.togglePostLikeResultRaw('12');

      expect(result, isNotNull);
      expect(result!.isLiked, isFalse);
      expect(result.likeCount, 30);
    });

    test('兼容未剥壳结构（success + data）', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);
      client.response = {
        'success': true,
        'data': {'postId': 12, 'liked': true, 'likeCount': 31},
      };

      final result = await api.togglePostLikeResultRaw('12');

      expect(result?.isLiked, isTrue);
      expect(result?.likeCount, 31);
    });

    test('缺 likeCount 或 liked 时判定为失败，不静默成功', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);

      client.response = {'postId': 12, 'liked': true};
      expect(await api.togglePostLikeResultRaw('12'), isNull);

      client.response = {'postId': 12, 'likeCount': 31};
      expect(await api.togglePostLikeResultRaw('12'), isNull);

      client.response = {'success': true};
      expect(await api.togglePostLikeResultRaw('12'), isNull);
    });

    test('postId 回显不一致判定为失败（防止串帖）', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);
      client.response = {'postId': 99, 'liked': true, 'likeCount': 31};

      expect(await api.togglePostLikeResultRaw('12'), isNull);
    });

    test('业务失败 success=false 与网络异常都判定为失败', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);

      client.response = {'success': false, 'message': '内容不存在'};
      expect(await api.togglePostLikeResultRaw('12'), isNull);

      client.fail = true;
      expect(await api.togglePostLikeResultRaw('12'), isNull);
    });
  });

  group('评论点赞契约', () {
    test('剥壳后的 liked/likeCount 判定为成功', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);
      client.response = {'commentId': 5, 'liked': true, 'likeCount': 9};

      final result = await api.toggleCommentLikeRaw('5');

      expect(result, isTrue);
      expect(client.lastPath, '/api/app/community/comments/5/like');
    });

    test('取消评论点赞 liked=false 也是成功', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);
      client.response = {'commentId': 5, 'liked': false, 'likeCount': 8};

      expect(await api.toggleCommentLikeRaw('5'), isTrue);
    });

    test('缺 liked / likeCount 时判定为失败', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);

      client.response = {'commentId': 5, 'likeCount': 9};
      expect(await api.toggleCommentLikeRaw('5'), isFalse);

      client.response = {'commentId': 5, 'liked': true};
      expect(await api.toggleCommentLikeRaw('5'), isFalse);

      client.response = {'success': true};
      expect(await api.toggleCommentLikeRaw('5'), isFalse);
    });

    test('业务失败 success=false 与网络异常都判定为失败', () async {
      final client = fixtures.FakeApiClient();
      final api = CommunityApi(client);

      client.response = {'success': false, 'message': '评论不存在'};
      expect(await api.toggleCommentLikeRaw('5'), isFalse);

      client.fail = true;
      expect(await api.toggleCommentLikeRaw('5'), isFalse);
    });
  });

  group('失败提示与回滚', () {
    testWidgets('评论点赞失败时恢复原计数并提示重试', (tester) async {
      final store = CommunityInteractionStore(
        accountId: 'viewer',
        gateway: fixtures.FakeGateway(),
      );
      addTearDown(store.dispose);

      // post_ 前缀走内置评论；测试环境 ApiClient 指向不存在的 127.0.0.1:9000，
      // 评论点赞请求必然失败，用于验证回滚与提示。
      final post = fixtures.post('post_like');
      await tester.pumpWidget(
        MaterialApp(home: PostDetailPage(post: post, interactionStore: store)),
      );
      await tester.pumpAndSettle();

      expect(find.text('89'), findsOneWidget);
      await tester.tap(find.text('89'));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // 乐观 +1 后失败回滚，提示如实说明已恢复。
      expect(find.text('90'), findsNothing);
      expect(find.text('89'), findsOneWidget);
      expect(find.text('点赞失败，已恢复原状态，请重试'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
