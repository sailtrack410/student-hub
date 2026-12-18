import '../models/community_models.dart';

/// 一组同级评论的分页状态。换帖或换排序时创建新实例，旧请求只更新旧实例。
class CommentPager {
  final List<CommunityComment> items = [];
  int next = 1;
  bool hasMore = true;
  bool loading = false;
  bool failed = false;

  Future<void> load(Future<CommentPage> Function(int) fetch) async {
    if (loading || !hasMore) return;
    loading = true;
    failed = false;
    try {
      final page = await fetch(next);
      final ids = items.map((item) => item.id).toSet();
      items.addAll(page.records.where((item) => ids.add(item.id)));
      hasMore = page.records.isNotEmpty && next * page.pageSize < page.total;
      next++;
    } catch (_) {
      failed = true;
    } finally {
      loading = false;
    }
  }
}
