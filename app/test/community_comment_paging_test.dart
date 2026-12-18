import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartcampus_app/api/community_api.dart';
import 'package:smartcampus_app/models/community_models.dart';
import 'package:smartcampus_app/services/comment_pager.dart';

import 'community_interaction_test.dart' as fixtures;

void main() {
  test('楼中楼分页保留长 ID，失败重试不跳页，连续点击只请求一次', () async {
    final client = fixtures.FakeApiClient();
    final api = CommunityApi(client);
    final pager = CommentPager();
    const parent = '2133998650577334274';
    client.response = {
      'records': [
        {'commentId': '42', 'parentCommentId': parent, 'replyCount': '4'},
      ],
      'total': '2',
      'pageSize': '1',
    };
    final gate = Completer<void>();
    var calls = 0;
    Future<CommentPage> fetch(int page) async {
      calls++;
      await gate.future;
      return api.commentPage('123', page, 'desc', parent);
    }

    final first = pager.load(fetch);
    await pager.load(fetch);
    expect(calls, 1);
    gate.complete();
    await first;
    final uri = Uri.parse(client.lastPath!);
    expect(uri.path, '/api/app/community/posts/123/comments');
    expect(uri.queryParameters, {
      'sort': 'desc',
      'pageNum': '1',
      'pageSize': '10',
      'parentCommentId': parent,
    });
    expect(pager.items.single.parentCommentId, parent);
    expect(pager.items.single.replyCount, 4);
    client.fail = true;
    await pager.load(fetch);
    expect(pager.failed, true);
    expect(pager.next, 2);
    expect(pager.items.single.id, '42');
    client.fail = false;
    client.response = {
      'records': [
        {'commentId': '42'},
        {'commentId': '43'},
      ],
      'total': 3,
      'pageSize': 2,
    };
    await pager.load(fetch);
    expect(pager.items.map((c) => c.id), ['42', '43']);
    expect(pager.hasMore, false);
    expect(pager.failed, false);
    await pager.load(fetch);
    expect(calls, 3);
  });
}
