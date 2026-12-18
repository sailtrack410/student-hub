import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/api_client.dart';
import '../../api/pdm_api.dart';
import '../../models/pdm_models.dart';
import '../../services/message_state_events.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import 'pdm_connection_page.dart';

/// 消息 → 成长通知 (PDM)
/// 列表显示标题、时间、纯文本摘要和未读标记；详情整理纯文本正文及关联链接。
/// 统一响应系统返回与页面返回，实时刷新列表、消息入口及首页角标。
class PdmNotificationListPage extends StatefulWidget {
  final PdmNotices? initialNotices;

  const PdmNotificationListPage({super.key, this.initialNotices});

  @override
  State<PdmNotificationListPage> createState() =>
      _PdmNotificationListPageState();
}

class _PdmNotificationListPageState extends State<PdmNotificationListPage> {
  PdmNotices _notices = const PdmNotices();
  bool _loading = true;
  String? _errorCode;
  String? _errorMessage;
  StreamSubscription<void>? _messageStateSub;

  @override
  void initState() {
    super.initState();
    if (widget.initialNotices != null) {
      _notices = widget.initialNotices!;
      _loading = false;
    } else {
      _load();
    }
    _messageStateSub = MessageStateEvents.changes.listen((_) {
      if (mounted && widget.initialNotices == null) {
        _reloadSilently();
      }
    });
  }

  @override
  void dispose() {
    _messageStateSub?.cancel();
    super.dispose();
  }

  Future<void> _reloadSilently() async {
    try {
      final res = await PdmApi.notifications(refresh: false);
      if (!mounted) return;
      setState(() {
        _notices = res.content;
        _errorCode = null;
        _errorMessage = null;
      });
    } catch (_) {}
  }

  Future<void> _load({bool refresh = false}) async {
    setState(() {
      _loading = true;
      _errorCode = null;
      _errorMessage = null;
    });
    try {
      final res = await PdmApi.notifications(refresh: refresh);
      if (!mounted) return;
      setState(() {
        _notices = res.content;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorCode = e.code;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorCode = 'ERROR';
        _errorMessage = '获取 PDM 通知失败，请稍后重试';
      });
    }
  }

  void _markItemReadLocally(String id) {
    var changed = false;
    final updated = _notices.items.map((n) {
      if (n.id == id && !n.read) {
        changed = true;
        return n.copyWith(read: true);
      }
      return n;
    }).toList();
    if (!changed || !mounted) return;
    final unread = updated.where((n) => !n.read).length;
    setState(() {
      _notices = PdmNotices(
        unreadCount: unread,
        readScope: _notices.readScope,
        items: updated,
      );
    });
  }

  Future<void> _openNotice(PdmNotice item) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PdmNotificationDetailPage(
          notificationId: item.id,
          initial: item,
          onMarkedRead: () => _markItemReadLocally(item.id),
        ),
      ),
    );
    if (!mounted) return;
    if (widget.initialNotices == null) {
      unawaited(_reloadSilently());
    }
  }

  Future<void> _openConnection() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const PdmConnectionPage()));
    if (mounted) _load(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          _notices.unreadCount > 0
              ? 'PDM 成长通知 (${_notices.unreadCount})'
              : 'PDM 成长通知',
          style: const TextStyle(
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_errorCode == 'PDM_409_01' || _errorCode == 'PDM_401_01') {
      final isExpired = _errorCode == 'PDM_401_01';
      return AppStatusPanel(
        title: isExpired ? 'PDM 授权已失效' : '尚未连接 PDM 账号',
        message: isExpired
            ? '请前往“我的 → PDM 连接”重新粘贴链接导入，不会影响当前平台登录态。'
            : '连接后即可查看学校公告、导师评价与审核结果通知。',
        onRetry: _openConnection,
        retryLabel: isExpired ? '重新导入链接' : '去连接 PDM',
      );
    }
    if (_errorCode != null) {
      return AppStatusPanel(
        title: _errorMessage ?? 'PDM 服务暂时不可用',
        message: '学校服务异常时保留原凭证，不会将异常伪装为空通知列表。',
        onRetry: () => _load(refresh: true),
        retryLabel: '重试',
      );
    }
    if (_notices.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _load(refresh: true),
        color: AppColors.brand,
        child: ListView(
          children: const [
            SizedBox(height: 120),
            AppStatusPanel(
              title: '暂无 PDM 成长通知',
              message: '学校公告、导师评价及审核结果将在此展示',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      color: AppColors.brand,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        itemCount: _notices.items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) =>
            _buildNoticeTile(_notices.items[index]),
      ),
    );
  }

  Widget _buildNoticeTile(PdmNotice item) {
    final unread = !item.read;
    final summary = item.plainSummary;
    return Material(
      key: ValueKey('pdm-notice-${item.id}'),
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openNotice(item),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.feedDivider),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: unread
                      ? const Color(0xFFEFF6FF)
                      : const Color(0xFFF1F5F9),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.notifications_outlined,
                  size: 20,
                  color: unread ? AppColors.brand : AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (unread)
                          Container(
                            width: 7,
                            height: 7,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: const BoxDecoration(
                              color: AppColors.danger,
                              shape: BoxShape.circle,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            item.cleanTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: unread
                                  ? FontWeight.bold
                                  : FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (item.createdAt?.isNotEmpty == true) ...[
                          const SizedBox(width: 8),
                          Text(
                            item.createdAt!,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (summary.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: unread
                              ? AppColors.textBody
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// PDM 通知详情页（清洗 HTML 标签后纯文本分段渲染，并提取关联链接）
class PdmNotificationDetailPage extends StatefulWidget {
  final String notificationId;
  final PdmNotice? initial;
  final VoidCallback? onMarkedRead;

  const PdmNotificationDetailPage({
    super.key,
    required this.notificationId,
    this.initial,
    this.onMarkedRead,
  });

  @override
  State<PdmNotificationDetailPage> createState() =>
      _PdmNotificationDetailPageState();
}

class _PdmNotificationDetailPageState extends State<PdmNotificationDetailPage> {
  PdmNotice? _notice;
  bool _loading = true;
  bool _markingRead = false;
  bool _markedRead = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _notice = widget.initial;
    _markedRead = widget.initial?.read == true;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await PdmApi.notice(widget.notificationId);
      if (!mounted) return;
      setState(() {
        _notice = detail;
        _markedRead = detail.read;
        _loading = false;
      });
      if (!detail.read) {
        await _markRead();
      } else {
        widget.onMarkedRead?.call();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载通知详情失败';
      });
    }
  }

  Future<void> _markRead() async {
    if (_markingRead || _markedRead) return;
    setState(() => _markingRead = true);
    try {
      await PdmApi.markNoticeRead(widget.notificationId);
      widget.onMarkedRead?.call();
      if (!mounted) return;
      setState(() {
        _markingRead = false;
        _markedRead = true;
        if (_notice != null) _notice = _notice!.copyWith(read: true);
      });
    } catch (_) {
      if (mounted) setState(() => _markingRead = false);
    }
  }

  void _copyLink(String url) {
    Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('已复制链接到剪贴板'),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final notice = _notice;
    final parsed =
        notice?.parsedBody ??
        const PdmCleanHtmlContent(plainText: '', summary: '');
    final bodyText = parsed.plainText.isNotEmpty
        ? parsed.plainText
        : (notice?.cleanTitle ?? '暂无正文内容');

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.of(context).pop(_markedRead),
        ),
        title: const Text(
          '通知详情',
          style: TextStyle(
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          if (notice != null && !_markedRead && !_loading && _error == null)
            TextButton(
              key: const ValueKey('pdm-notice-mark-read-button'),
              onPressed: _markingRead ? null : _markRead,
              child: const Text('标为已读'),
            ),
        ],
      ),
      body: _loading && notice == null
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error != null && notice == null
          ? AppStatusPanel(title: _error!, onRetry: _load, retryLabel: '重试')
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  AppStatusPanel(
                    title: _error!,
                    onRetry: _load,
                    retryLabel: '重试',
                  ),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.feedDivider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.brandSoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _markedRead ? '已读 · PDM' : '未读 · PDM',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.brand,
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (notice?.createdAt?.isNotEmpty == true)
                            Text(
                              notice!.createdAt!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SelectableText(
                        notice?.cleanTitle ?? 'PDM 成长通知',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                          height: 1.4,
                        ),
                      ),
                      const Divider(height: 24),
                      // 按清洗后的纯文本安全渲染外部通知正文，不注入 HTML/WebView
                      SelectableText(
                        bodyText,
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.textBody,
                          height: 1.65,
                        ),
                      ),
                      if (parsed.links.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Divider(height: 1),
                        const SizedBox(height: 12),
                        const Text(
                          '相关链接 / 附件地址',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final link in parsed.links)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: InkWell(
                              onTap: () => _copyLink(link.url),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.link_rounded,
                                      size: 16,
                                      color: AppColors.brand,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            link.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.brand,
                                            ),
                                          ),
                                          if (link.label != link.url)
                                            Text(
                                              link.url,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Text(
                                      '复制链接',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.brand,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
