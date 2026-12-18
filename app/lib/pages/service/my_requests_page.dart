import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/pdm_api.dart';
import '../../api/study_api.dart';
import '../../api/service_request_api.dart';
import '../../models/pdm_models.dart';
import '../../models/service_request_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import '../pdm/pdm_connection_page.dart';
import '../study/study_todos_body.dart';
import '../pdm/pdm_todo_list_page.dart';
import 'work_order_detail_page.dart';

/// APP-我的申请与待办：真实分页列表 + 状态筛选 + PDM 成长待办 Tab + 详情跳转。
///
/// 数据来源 `GET /api/app/service-requests` 及 `GET /api/app/pdm/todos`。
class MyRequestsPage extends StatefulWidget {
  final int initialFilterIndex;
  final bool initialShowPdmTodos;
  final bool initialShowStudyTodos;
  final PdmTasks? initialPdmTasks;
  final Future<Map<String, dynamic>?> Function({
    int pageNum,
    int pageSize,
    String? status,
  })?
  requestsLoader;

  const MyRequestsPage({
    super.key,
    this.initialFilterIndex = 0,
    this.initialShowPdmTodos = false,
    this.initialShowStudyTodos = false,
    this.initialPdmTasks,
    this.requestsLoader,
  });

  @override
  State<MyRequestsPage> createState() => _MyRequestsPageState();
}

class _MyRequestsPageState extends State<MyRequestsPage> {
  static const _pageSize = 20;
  Map<String, int> _counts = const {};
  static const _filters = [
    _FilterTabItem('全部', 'ALL'),
    _FilterTabItem('处理中', 'IN_PROGRESS'),
    _FilterTabItem('待验收', 'PENDING_CONFIRMATION'),
    _FilterTabItem('已办结', 'CLOSED'),
  ];

  final ServiceRequestApi _api = ServiceRequestApi(ApiClient());
  final List<ServiceRequestSummary> _items = [];
  int _page = 1;
  int _total = 0;
  int _selectedFilterIndex = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _error = false;
  int _loadGeneration = 0;

  // PDM 成长待办 Tab 状态
  late bool _showPdmTodos;
  late bool _showStudyTodos;
  int _studyTotal = 0;
  PdmTasks _pdmTasks = const PdmTasks();
  bool _pdmLoading = false;
  bool _pdmLoadedOnce = false;
  String? _pdmErrorCode;
  String? _pdmErrorMessage;

  Future<Map<String, dynamic>?> _fetchPage() {
    final group = _filters[_selectedFilterIndex].group;
    final loader = widget.requestsLoader;
    if (loader != null) {
      return loader(pageNum: _page, pageSize: _pageSize, status: group);
    }
    return _api.fetchMyRequests(
      pageNum: _page,
      pageSize: _pageSize,
      statusGroup: group,
    );
  }

  @override
  void initState() {
    super.initState();
    _showPdmTodos = widget.initialShowPdmTodos || widget.initialShowStudyTodos;
    _showStudyTodos = !widget.initialShowPdmTodos;
    _selectedFilterIndex = widget.initialFilterIndex
        .clamp(0, _filters.length - 1)
        .toInt();
    if (widget.initialPdmTasks != null) {
      _pdmTasks = widget.initialPdmTasks!;
      _pdmLoadedOnce = true;
    }
    _load(reset: true);
    if (_showPdmTodos && !_pdmLoadedOnce) {
      _loadPdmTodos();
    }
  }

  Future<void> _loadPdmTodos({bool refresh = false}) async {
    setState(() {
      _pdmLoading = true;
      _pdmErrorCode = null;
      _pdmErrorMessage = null;
    });
    try {
      final res = await PdmApi.todos(refresh: refresh);
      if (!mounted) return;
      setState(() {
        _pdmTasks = res.content;
        _pdmLoading = false;
        _pdmLoadedOnce = true;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _pdmLoading = false;
        _pdmLoadedOnce = true;
        _pdmErrorCode = e.code;
        _pdmErrorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pdmLoading = false;
        _pdmLoadedOnce = true;
        _pdmErrorCode = 'ERROR';
        _pdmErrorMessage = '获取 PDM 待办失败，请稍后重试';
      });
    }
  }

  Future<void> _openPdmConnection() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const PdmConnectionPage()));
    if (mounted) _loadPdmTodos(refresh: true);
  }

  Future<void> _load({bool reset = false}) async {
    final generation = reset ? ++_loadGeneration : _loadGeneration;
    if (reset) {
      setState(() {
        _loading = true;
        _error = false;
        _loadingMore = false;
        _page = 1;
        _items.clear();
        _total = 0;
      });
    } else {
      if (_loadingMore || _items.length >= _total) return;
      setState(() => _loadingMore = true);
    }

    final page = await _fetchPage();
    if (!mounted || generation != _loadGeneration) return;

    if (page == null) {
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = true;
      });
      return;
    }

    _appendPageRecords(page);
    setState(() {
      _loading = false;
      _loadingMore = false;
      _error = false;
    });
  }

  void _appendPageRecords(Map<String, dynamic> page) {
    final counts = page['groupCounts'];
    _counts = counts is Map
        ? {
            for (final tab in _filters)
              if (int.tryParse('${counts[tab.group]}') case final int count)
                tab.group: count,
          }
        : const {};
    final records = (page['records'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (e) => ServiceRequestSummary.fromJson(Map<String, dynamic>.from(e)),
        )
        .where((e) => e.requestId.isNotEmpty)
        .toList();
    final existingIds = _items.map((item) => item.requestId).toSet();
    _items.addAll(records.where((item) => existingIds.add(item.requestId)));
    _total = int.tryParse(page['total']?.toString() ?? '') ?? _items.length;
    if (records.isEmpty) _total = _items.length;
    _page += 1;
  }

  // 旧服务端没有分组统计，不能用已加载的部分内容推断总数。
  bool _matchesLegacyGroup(ServiceRequestSummary item, int index) =>
      switch (index) {
        1 => !item.isClosed && !item.isPendingConfirmation,
        2 => !item.isClosed && item.isPendingConfirmation,
        3 => item.isClosed,
        _ => true,
      };

  int _countForFilter(int index) {
    if (_counts.isNotEmpty) return _counts[_filters[index].group] ?? -1;
    if (_loading || _error) return -1;
    if (index == 0) return _total;
    if (_items.length < _total) return -1;
    return _items.where((item) => _matchesLegacyGroup(item, index)).length;
  }

  Future<void> _openDetail(ServiceRequestSummary item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkOrderDetailPage(requestId: item.requestId),
      ),
    );
    if (mounted) await _load(reset: true);
  }

  Future<void> _urge(ServiceRequestSummary item) async {
    final result = await ServiceRequestApi.urge(item.requestId);
    if (!mounted) return;
    if (result == null) {
      _toast('催办失败，请稍后重试');
      return;
    }
    if (result['urged'] == false) {
      final seconds = result['nextUrgeAvailableSeconds'] ?? 0;
      _toast('催办过于频繁，请 ${seconds}s 后再试', color: const Color(0xFFD97706));
      return;
    }
    _toast(
      result['message']?.toString() ?? '催办已记录',
      color: const Color(0xFF16A34A),
    );
  }

  Future<void> _cancel(ServiceRequestSummary item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('撤销申请'),
        content: const Text('撤销后申请将终止，确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('再想想'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('确认撤销'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await _api.cancelRequest(item.requestId);
    if (!mounted) return;
    if (!ok) {
      _toast('撤销失败，请稍后重试');
      return;
    }
    _toast('申请已撤销', color: const Color(0xFF16A34A));
    await _load(reset: true);
  }

  void _toast(String message, {Color color = const Color(0xFFDC2626)}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.card,
        elevation: 0,
        title: const Text(
          '我的申请与待办',
          style: TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: (_showPdmTodos ? _pdmLoading : _loading)
                ? null
                : () {
                    if (_showPdmTodos) {
                      _loadPdmTodos(refresh: true);
                      StudyStateEvents.changed();
                    } else {
                      _load(reset: true);
                    }
                  },
            icon: const Icon(Icons.refresh_rounded, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildModeSwitchBar(),
          if (!_showPdmTodos) _buildFilterBar(),
          Expanded(
            child: _showPdmTodos
                ? Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                key: const ValueKey('todos-study-tab'),
                                label: Text('学习待办 ($_studyTotal)'),
                                selected: _showStudyTodos,
                                onSelected: (_) =>
                                    setState(() => _showStudyTodos = true),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ChoiceChip(
                                key: const ValueKey('todos-pdm-tab'),
                                label: Text(
                                  '成长待办·PDM (${_pdmTasks.pendingCount})',
                                ),
                                selected: !_showStudyTodos,
                                onSelected: (_) =>
                                    setState(() => _showStudyTodos = false),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: IndexedStack(
                          index: _showStudyTodos ? 0 : 1,
                          children: [
                            StudyTodosBody(
                              onCountChanged: (count) {
                                if (mounted) {
                                  setState(() => _studyTotal = count);
                                }
                              },
                            ),
                            PdmTodoListBody(
                              tasks: _pdmTasks,
                              loading: _pdmLoading,
                              errorCode: _pdmErrorCode,
                              errorMessage: _pdmErrorMessage,
                              onRefresh: () => _loadPdmTodos(refresh: true),
                              onOpenConnection: _openPdmConnection,
                              onTapTask: (task) =>
                                  PdmActionNavigator.open(context, task.action),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : _buildBody(),
          ),
        ],
      ),
    );
  }

  Widget _buildModeSwitchBar() {
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              key: const ValueKey('my-requests-mode-service'),
              onTap: () {
                if (_showPdmTodos) setState(() => _showPdmTodos = false);
              },
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: !_showPdmTodos
                      ? AppColors.brand
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  '办事申请',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: !_showPdmTodos
                        ? Colors.white
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              key: const ValueKey('my-requests-mode-pdm'),
              onTap: () {
                if (!_showPdmTodos) {
                  setState(() => _showPdmTodos = true);
                  if (!_pdmLoadedOnce && !_pdmLoading) {
                    _loadPdmTodos();
                  }
                }
              },
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: _showPdmTodos
                      ? AppColors.brand
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  _pdmTasks.pendingCount + _studyTotal > 0
                      ? '我的待办 (${_pdmTasks.pendingCount + _studyTotal})'
                      : '我的待办',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _showPdmTodos
                        ? Colors.white
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.cardGroupGap,
        4,
        AppSpacing.cardGroupGap,
        10,
      ),
      child: Row(
        children: [
          for (var i = 0; i < _filters.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () {
                  if (i == _selectedFilterIndex) return;
                  _selectedFilterIndex = i;
                  _load(reset: true);
                },
                behavior: HitTestBehavior.opaque,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: _selectedFilterIndex == i
                        ? AppColors.brandSoft
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    children: [
                      Text(
                        _filters[i].label,
                        style: TextStyle(
                          fontFamily: AppTypography.fontFamily,
                          fontSize: AppTypography.metaSize,
                          fontWeight: _selectedFilterIndex == i
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _selectedFilterIndex == i
                              ? AppColors.brand
                              : AppColors.textSecondary,
                        ),
                      ),
                      if (_countForFilter(i) >= 0) ...[
                        const SizedBox(height: 2),
                        Text(
                          '${_countForFilter(i)}',
                          style: TextStyle(
                            fontSize: AppTypography.metaSize,
                            color: _selectedFilterIndex == i
                                ? AppColors.brand
                                : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const AppStatusPanel(title: '正在加载申请', loading: true);
    }
    if (_error && _items.isEmpty) {
      return AppStatusPanel(
        title: '申请列表加载失败',
        onRetry: () => _load(reset: true),
        retryLabel: '重新加载',
      );
    }

    final visible = _counts.isNotEmpty
        ? _items
        : _items
              .where((e) => _matchesLegacyGroup(e, _selectedFilterIndex))
              .toList();
    if (visible.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.18),
            const Icon(
              Icons.inbox_outlined,
              size: 52,
              color: Color(0xFFCBD5E1),
            ),
            const SizedBox(height: 12),
            Text(
              _items.length < _total
                  ? '已加载的申请中暂无匹配结果'
                  : _selectedFilterIndex == 0
                  ? '还没有提交过申请'
                  : '当前筛选暂无申请',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Noto Sans SC',
                fontSize: 13,
                color: Color(0xFF64748B),
              ),
            ),
            if (_items.length < _total) ...[
              const SizedBox(height: 12),
              Center(
                child: TextButton(
                  onPressed: _loadingMore ? null : () => _load(),
                  child: Text(_loadingMore ? '加载中…' : '加载更多'),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pageHorizontal,
          AppSpacing.cardGroupGap,
          AppSpacing.pageHorizontal,
          28,
        ),
        itemCount: visible.length + (_items.length < _total ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= visible.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.cardPadding,
              ),
              child: Center(
                child: TextButton(
                  onPressed: _loadingMore ? null : () => _load(),
                  child: Text(_loadingMore ? '加载中…' : '加载更多'),
                ),
              ),
            );
          }
          return _buildCard(visible[index]);
        },
      ),
    );
  }

  Widget _buildCard(ServiceRequestSummary item) {
    final color = _statusColor(item.status);
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.cardGap),
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.feedDivider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.requestNo.isEmpty ? '申请编号待生成' : item.requestNo,
                  style: const TextStyle(
                    fontFamily: AppTypography.fontFamily,
                    fontSize: AppTypography.metaSize,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              _statusPill(
                item.displayStatusLabel,
                item.isPendingConfirmation ? const Color(0xFFD97706) : color,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.cardGroupGap),
          Text(
            item.title.isEmpty ? item.itemName : item.title,
            style: const TextStyle(
              fontFamily: AppTypography.fontFamily,
              fontSize: AppTypography.cardTitleSize,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
              height: AppTypography.titleLineHeight,
            ),
          ),
          const SizedBox(height: AppSpacing.titleSummaryGap),
          Text(
            '${item.itemName} · ${_formatTime(item.submittedAt)}提交',
            style: const TextStyle(
              fontFamily: AppTypography.fontFamily,
              fontSize: AppTypography.metaSize,
              color: AppColors.textSecondary,
            ),
          ),
          if (item.isRepair &&
              item.workOrderNo != null &&
              item.workOrderNo!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.cardGroupGap),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.build_circle_outlined,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.titleSummaryGap),
                  Expanded(
                    child: Text(
                      '工单 ${item.workOrderNo} · ${workOrderStatusLabel(item.workOrderStatus ?? '')}'
                      '${item.assigneeName?.isNotEmpty == true ? ' · ${item.assigneeName}' : ''}',
                      style: const TextStyle(
                        fontFamily: AppTypography.fontFamily,
                        fontSize: AppTypography.metaSize,
                        color: AppColors.textBody,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.cardGroupGap),
          Row(
            children: [
              if (item.canUrge) ...[
                OutlinedButton(
                  onPressed: () => _urge(item),
                  child: Text(item.isRepair ? '催单' : '催办'),
                ),
                const SizedBox(width: 8),
              ],
              if (item.canCancel)
                TextButton(
                  onPressed: () => _cancel(item),
                  child: const Text(
                    '撤销',
                    style: TextStyle(color: Color(0xFFDC2626)),
                  ),
                ),
              const Spacer(),
              TextButton(
                onPressed: () => _openDetail(item),
                child: Text(
                  item.isPendingConfirmation
                      ? '去验收'
                      : item.isClosed
                      ? '查看详情'
                      : '查看进度',
                  style: const TextStyle(
                    color: AppColors.brand,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  Color _statusColor(String status) {
    return switch (status) {
      'COMPLETED' => const Color(0xFF059669),
      'REJECTED' => const Color(0xFFDC2626),
      'CANCELLED' => const Color(0xFF64748B),
      'PROCESSING' => AppColors.brand,
      _ => const Color(0xFFD97706),
    };
  }

  String _formatTime(String? raw) {
    if (raw == null || raw.isEmpty) return '-';
    final normalized = raw.replaceFirst('T', ' ');
    return normalized.length > 16 ? normalized.substring(0, 16) : normalized;
  }
}

class _FilterTabItem {
  final String label;

  final String group;

  const _FilterTabItem(this.label, this.group);
}
