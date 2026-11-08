import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/api_client.dart';
import '../../api/jw_query_api.dart';
import '../../models/study_models.dart';
import '../study/study_classroom_page.dart';
import '../../models/jw_query_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import '../profile/jw_auth_page.dart';

class _ClassroomQuerySnapshot {
  final String semesterCode;
  final String campusId;
  final String? buildingId;
  final int week;
  final int weekday;
  final bool allSections;
  final List<int> sections;
  final String? roomType;
  final int? minCapacity;
  final int pageSize;

  const _ClassroomQuerySnapshot({
    required this.semesterCode,
    required this.campusId,
    this.buildingId,
    required this.week,
    required this.weekday,
    required this.allSections,
    required this.sections,
    this.roomType,
    this.minCapacity,
    this.pageSize = 20,
  });

  String? get sectionsParam =>
      allSections ? null : encodeSectionParam(sections);

  bool matchesDraft({
    required String? semesterCode,
    required String? campusId,
    required String? buildingId,
    required int? week,
    required int? weekday,
    required bool allSections,
    required Set<int> selectedSections,
    required String? roomType,
    required int? minCapacity,
  }) {
    if (this.semesterCode != semesterCode ||
        this.campusId != campusId ||
        (this.buildingId ?? '') != (buildingId ?? '') ||
        this.week != week ||
        this.weekday != weekday ||
        this.allSections != allSections ||
        (this.roomType ?? '') != (roomType ?? '') ||
        this.minCapacity != minCapacity) {
      return false;
    }
    if (allSections) return true;
    final sortedDraft = selectedSections.toList()..sort();
    if (sortedDraft.length != sections.length) return false;
    for (var i = 0; i < sortedDraft.length; i++) {
      if (sortedDraft[i] != sections[i]) return false;
    }
    return true;
  }
}

/// 办事大厅 → 教务服务 → 空教室查询
/// 维护“待查询条件 (Draft)”与“已查询条件 (Committed Snapshot)”两份状态；
/// 首次进入仅加载学校筛选条件，用户选择教学周、星期与节次后点击“查询空教室”才发起查询。
class EmptyClassroomPage extends StatefulWidget {
  final ClassroomFilters? initialFilters;
  final String? planId;
  final StudySessionView? session;

  const EmptyClassroomPage({
    super.key,
    this.initialFilters,
    this.planId,
    this.session,
  }) : assert((planId == null) == (session == null));

  @override
  State<EmptyClassroomPage> createState() => _EmptyClassroomPageState();
}

class _EmptyClassroomPageState extends State<EmptyClassroomPage> {
  final TextEditingController _capacityController = TextEditingController();

  ClassroomFilters? _filters;
  bool _filtersLoading = true;

  // 待查询条件 (Draft)
  String? _draftSemesterCode;
  String? _draftCampusId;
  String? _draftBuildingId; // null 表示全部楼栋
  int? _draftWeek;
  int? _draftWeekday;
  bool _draftAllSections = false;
  final Set<int> _draftSections = <int>{};
  String? _draftRoomType; // null 表示全部类型
  bool _moreFiltersExpanded = false;

  // 已提交查询快照与结果
  _ClassroomQuerySnapshot? _committedQuery;
  ClassroomReport? _report;
  List<EmptyClassroomItem> _accumulatedRooms = const [];
  bool _queryLoading = false;
  bool _loadingMore = false;
  String? _loadMoreError;

  String? _errorCode;
  String? _errorMessage;

  int _filterGeneration = 0;
  int _queryGeneration = 0;
  RequestCancellation? _activeFilterCancel;
  RequestCancellation? _activeQueryCancel;

  @override
  void initState() {
    super.initState();
    if (widget.planId != null) return;
    if (widget.initialFilters != null) {
      _applyFilters(widget.initialFilters!, resetCampusAndBuilding: true);
      _filtersLoading = false;
    } else {
      _loadFilters();
    }
  }

  @override
  void dispose() {
    _activeFilterCancel?.cancel();
    _activeQueryCancel?.cancel();
    _capacityController.dispose();
    super.dispose();
  }

  int? get _parsedDraftMinCapacity {
    final text = _capacityController.text.trim();
    if (text.isEmpty) return null;
    final v = int.tryParse(text);
    if (v == null || v < 1 || v > 10000) return -1;
    return v;
  }

  bool get _hasValidTimeSelection =>
      _draftWeek != null &&
      _draftWeekday != null &&
      (_draftAllSections || _draftSections.isNotEmpty);

  bool get _canSubmitQuery {
    final f = _filters;
    if (_filtersLoading || _queryLoading || f == null || !f.canQuery) {
      return false;
    }
    if (_parsedDraftMinCapacity == -1) return false;
    return _hasValidTimeSelection;
  }

  bool get _isDraftDirtyComparedToCommitted {
    final committed = _committedQuery;
    if (committed == null) return false;
    final cap = _parsedDraftMinCapacity;
    return !committed.matchesDraft(
      semesterCode: _draftSemesterCode,
      campusId: _draftCampusId,
      buildingId: _draftBuildingId,
      week: _draftWeek,
      weekday: _draftWeekday,
      allSections: _draftAllSections,
      selectedSections: _draftSections,
      roomType: _draftRoomType,
      minCapacity: cap == -1 ? null : cap,
    );
  }

  void _applyFilters(
    ClassroomFilters filters, {
    bool resetCampusAndBuilding = false,
  }) {
    _filters = filters;
    _draftSemesterCode = filters.semesterCode;
    _draftCampusId = filters.campus?.code;
    if (resetCampusAndBuilding ||
        (_draftBuildingId != null &&
            !filters.buildings.any((b) => b.code == _draftBuildingId))) {
      _draftBuildingId = null;
    }
    if (_draftRoomType != null &&
        !filters.roomTypes.any((t) => t.code == _draftRoomType)) {
      _draftRoomType = null;
    }
    _draftSections.removeWhere((s) => !filters.sectionNumbers.contains(s));
  }

  Future<void> _loadFilters({
    String? semesterCode,
    String? campusId,
    bool resetBuilding = false,
  }) async {
    final gen = ++_filterGeneration;
    // 筛选条件发生变化，立即使旧查询请求失效
    ++_queryGeneration;
    _activeFilterCancel?.cancel();
    _activeQueryCancel?.cancel();
    final cancel = RequestCancellation();
    _activeFilterCancel = cancel;

    setState(() {
      _filtersLoading = true;
      _queryLoading = false;
      _loadingMore = false;
      _errorCode = null;
      _errorMessage = null;
      if (resetBuilding) {
        _draftBuildingId = null;
      }
    });

    try {
      final filters = await JwQueryApi.fetchClassroomFilters(
        semesterCode: semesterCode,
        campusId: campusId,
        cancellation: cancel,
      );
      if (!mounted || gen != _filterGeneration) return;
      setState(() {
        _applyFilters(filters, resetCampusAndBuilding: resetBuilding);
        _filtersLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || gen != _filterGeneration || e.code == 'CANCELLED') return;
      setState(() {
        _filtersLoading = false;
        _errorCode = e.code;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted || gen != _filterGeneration) return;
      setState(() {
        _filtersLoading = false;
        _errorCode = 'NETWORK_ERROR';
        _errorMessage = '网络连接失败，请稍后重试';
      });
    }
  }

  void _onSemesterChanged(String? nextSemester) {
    if (nextSemester == null || nextSemester == _draftSemesterCode) return;
    setState(() {
      _draftSemesterCode = nextSemester;
      _draftBuildingId = null;
    });
    unawaited(
      _loadFilters(
        semesterCode: nextSemester,
        campusId: _draftCampusId,
        resetBuilding: true,
      ),
    );
  }

  void _onCampusChanged(String? nextCampus) {
    if (nextCampus == null || nextCampus == _draftCampusId) return;
    setState(() {
      _draftCampusId = nextCampus;
      _draftBuildingId = null;
    });
    unawaited(
      _loadFilters(
        semesterCode: _draftSemesterCode,
        campusId: nextCampus,
        resetBuilding: true,
      ),
    );
  }

  void _invalidateActiveQuery() {
    ++_queryGeneration;
    _activeQueryCancel?.cancel();
    if (_queryLoading || _loadingMore) {
      _queryLoading = false;
      _loadingMore = false;
    }
  }

  Future<void> _submitQuery() async {
    if (!_canSubmitQuery) return;
    final cap = _parsedDraftMinCapacity;
    if (cap == -1) {
      _showToast('最小容量请输入 1–10000 之间的整数');
      return;
    }
    final sortedSections = _draftAllSections
        ? List<int>.of(_filters!.sectionNumbers)
        : (_draftSections.toList()..sort());

    final snapshot = _ClassroomQuerySnapshot(
      semesterCode: _draftSemesterCode!,
      campusId: _draftCampusId!,
      buildingId: _draftBuildingId,
      week: _draftWeek!,
      weekday: _draftWeekday!,
      allSections: _draftAllSections,
      sections: sortedSections,
      roomType: _draftRoomType,
      minCapacity: cap,
      pageSize: 20,
    );

    await _executeQuerySnapshot(snapshot, page: 1, append: false);
  }

  Future<void> _executeQuerySnapshot(
    _ClassroomQuerySnapshot snapshot, {
    required int page,
    required bool append,
  }) async {
    final gen = ++_queryGeneration;
    _activeQueryCancel?.cancel();
    final cancel = RequestCancellation();
    _activeQueryCancel = cancel;

    setState(() {
      if (append) {
        _loadingMore = true;
        _loadMoreError = null;
      } else {
        _committedQuery = snapshot;
        _queryLoading = true;
        _loadingMore = false;
        _loadMoreError = null;
        _errorCode = null;
        _errorMessage = null;
      }
    });

    try {
      final report = await JwQueryApi.fetchEmptyClassrooms(
        semesterCode: snapshot.semesterCode,
        campusId: snapshot.campusId,
        buildingId: snapshot.buildingId,
        week: snapshot.week,
        weekday: snapshot.weekday,
        sections: snapshot.sectionsParam,
        roomType: snapshot.roomType,
        minCapacity: snapshot.minCapacity,
        page: page,
        pageSize: snapshot.pageSize,
        cancellation: cancel,
      );
      if (!mounted || gen != _queryGeneration) return;

      // 若 rooms=[] 但 total>0，处理为页码超出范围并回到有效第一页，不显示全局无结果
      if (report.rooms.isEmpty && report.total > 0 && page > 1) {
        await _executeQuerySnapshot(snapshot, page: 1, append: false);
        return;
      }

      setState(() {
        _report = report;
        _queryLoading = false;
        _loadingMore = false;
        _loadMoreError = null;
        if (append) {
          final seen = _accumulatedRooms.map((r) => r.tempKey).toSet();
          _accumulatedRooms = [
            ..._accumulatedRooms,
            ...report.rooms.where((r) => seen.add(r.tempKey)),
          ];
        } else {
          _accumulatedRooms = List<EmptyClassroomItem>.of(report.rooms);
        }
      });
    } on ApiException catch (e) {
      if (!mounted || gen != _queryGeneration || e.code == 'CANCELLED') return;
      if (append) {
        setState(() {
          _loadingMore = false;
          _loadMoreError = e.message;
        });
        return;
      }
      if (e.code == 'COMMON_400') {
        _showToast(e.message);
        await _loadFilters(
          semesterCode: _draftSemesterCode,
          campusId: _draftCampusId,
          resetBuilding: true,
        );
        return;
      }
      setState(() {
        _queryLoading = false;
        _errorCode = e.code;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted || gen != _queryGeneration) return;
      if (append) {
        setState(() {
          _loadingMore = false;
          _loadMoreError = '加载下一页失败，请重试';
        });
      } else {
        setState(() {
          _queryLoading = false;
          _errorCode = 'NETWORK_ERROR';
          _errorMessage = '网络连接失败，请稍后重试';
        });
      }
    }
  }

  Future<void> _loadNextPage() async {
    final snapshot = _committedQuery;
    final report = _report;
    if (snapshot == null ||
        report == null ||
        _loadingMore ||
        _queryLoading ||
        !report.hasNextPage) {
      return;
    }
    await _executeQuerySnapshot(snapshot, page: report.page + 1, append: true);
  }

  Future<void> _onPullRefresh() async {
    if (_committedQuery != null) {
      await _executeQuerySnapshot(_committedQuery!, page: 1, append: false);
    } else {
      await _loadFilters(
        semesterCode: _draftSemesterCode,
        campusId: _draftCampusId,
      );
    }
  }

  Future<void> _openJwAuth() async {
    final savedSnapshot = _committedQuery;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const JwAuthPage(isReauth: true)));
    if (!mounted) return;
    await _loadFilters(
      semesterCode: _draftSemesterCode,
      campusId: _draftCampusId,
    );
    if (!mounted || _errorCode != null || _filters?.canQuery != true) return;
    if (savedSnapshot != null && _hasValidTimeSelection) {
      await _submitQuery();
    }
  }

  Future<void> _pickWeekSheet() async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SizedBox(
            height: 360,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Row(
                    children: [
                      const Text(
                        '选择教学周 (1—53周)',
                        style: TextStyle(
                          fontSize: AppTypography.groupTitleSize,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.all(16),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 5,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.8,
                        ),
                    itemCount: 53,
                    itemBuilder: (_, index) {
                      final w = index + 1;
                      final isSelected = _draftWeek == w;
                      return InkWell(
                        key: ValueKey('classroom-week-option-$w'),
                        onTap: () => Navigator.of(ctx).pop(w),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.brand
                                : AppColors.chipBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '第$w周',
                            style: TextStyle(
                              fontSize: AppTypography.metaSize,
                              fontWeight: FontWeight.w600,
                              color: isSelected
                                  ? Colors.white
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected != null && selected != _draftWeek) {
      setState(() {
        _invalidateActiveQuery();
        _draftWeek = selected;
      });
    }
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.planId != null) {
      return StudyClassroomPage(
        planId: widget.planId!,
        sessionId: widget.session!.id,
      );
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.card,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          '空教室查询',
          style: TextStyle(
            fontFamily: AppTypography.fontFamily,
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
    if (_filtersLoading && _filters == null) {
      return const AppStatusPanel(title: '正在加载教室筛选条件', loading: true);
    }

    if (_errorCode != null && _filters == null) {
      return _buildErrorPanel(_errorCode!, _errorMessage);
    }

    final filters = _filters;
    if (filters == null) {
      return AppStatusPanel(title: '教室筛选条件加载失败', onRetry: _loadFilters);
    }

    return RefreshIndicator(
      onRefresh: _onPullRefresh,
      color: AppColors.brand,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pageHorizontal,
          12,
          AppSpacing.pageHorizontal,
          28,
        ),
        children: [
          _buildFilterFormCard(filters),
          const SizedBox(height: AppSpacing.cardGap),
          _buildResultArea(filters),
        ],
      ),
    );
  }

  Widget _buildErrorPanel(String code, String? message) {
    if (code == 'JW_401_02') {
      return AppStatusPanel(
        title: '教务认证已失效或尚未绑定',
        message: message ?? '请完成学生教务认证后查询空教室，您的筛选条件将为您保留。',
        onRetry: _openJwAuth,
        retryLabel: '去教务认证',
      );
    }
    if (code == 'AUTH_403') {
      return AppStatusPanel(
        title: '当前身份暂不支持',
        message: message ?? '本功能当前仅支持学生教务身份查询。',
      );
    }
    if (code == 'COMMON_404' || code == 'HTTP_404') {
      return AppStatusPanel(
        title: '功能暂不可用',
        message: '当前环境尚未开启空教室查询接口，请核对服务版本。',
        onRetry: () => _loadFilters(
          semesterCode: _draftSemesterCode,
          campusId: _draftCampusId,
        ),
      );
    }
    return AppStatusPanel(
      title: code == 'JW_502_01' ? '教务服务暂不可用' : (message ?? '查询失败，请稍后重试'),
      message: code == 'JW_502_01' ? (message ?? '学校教务系统响应超时或异常，请稍后重试') : null,
      onRetry: () {
        if (_committedQuery != null) {
          _executeQuerySnapshot(_committedQuery!, page: 1, append: false);
        } else {
          _loadFilters(
            semesterCode: _draftSemesterCode,
            campusId: _draftCampusId,
          );
        }
      },
      retryLabel: '重试',
    );
  }

  Widget _buildFilterFormCard(ClassroomFilters filters) {
    final disabled = _filtersLoading || _queryLoading;
    final buildingItems = <DropdownMenuItem<String?>>[
      const DropdownMenuItem<String?>(value: null, child: Text('全部楼栋')),
      ...filters.buildings.map(
        (b) => DropdownMenuItem<String?>(
          value: b.code,
          child: Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    ];

    final roomTypeItems = <DropdownMenuItem<String?>>[
      const DropdownMenuItem<String?>(value: null, child: Text('全部类型')),
      ...filters.roomTypes.map(
        (t) => DropdownMenuItem<String?>(
          value: t.code,
          child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.feedDivider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. 学期、校区、楼栋
          _buildLabeledDropdown<String>(
            label: '学期',
            dropdownKey: const ValueKey('classroom-semester-dropdown'),
            value:
                filters.availableSemesters.any(
                  (s) => s.code == _draftSemesterCode,
                )
                ? _draftSemesterCode
                : null,
            hint: '暂无可查询学期',
            enabled: !disabled && filters.availableSemesters.isNotEmpty,
            items: filters.availableSemesters
                .map(
                  (s) => DropdownMenuItem<String>(
                    value: s.code,
                    child: Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: _onSemesterChanged,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildLabeledDropdown<String>(
                  label: '校区',
                  dropdownKey: const ValueKey('classroom-campus-dropdown'),
                  value: filters.campuses.any((c) => c.code == _draftCampusId)
                      ? _draftCampusId
                      : null,
                  hint: '暂无校区',
                  enabled: !disabled && filters.campuses.isNotEmpty,
                  items: filters.campuses
                      .map(
                        (c) => DropdownMenuItem<String>(
                          value: c.code,
                          child: Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: _onCampusChanged,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildLabeledDropdown<String?>(
                  label: '楼栋',
                  dropdownKey: const ValueKey('classroom-building-dropdown'),
                  value:
                      filters.buildings.any((b) => b.code == _draftBuildingId)
                      ? _draftBuildingId
                      : null,
                  hint: '全部楼栋',
                  enabled: !disabled && filters.canQuery,
                  items: buildingItems,
                  onChanged: (val) {
                    setState(() {
                      _invalidateActiveQuery();
                      _draftBuildingId = val;
                    });
                  },
                ),
              ),
            ],
          ),
          const Divider(height: 22, color: AppColors.feedDivider),

          // 2. 教学周选择
          Row(
            children: [
              const Text(
                '教学周：',
                style: TextStyle(
                  fontSize: AppTypography.feedSummarySize,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                key: const ValueKey('classroom-week-picker-trigger'),
                onTap: disabled ? null : _pickWeekSheet,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: _draftWeek != null
                        ? AppColors.brandSoft
                        : AppColors.chipBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _draftWeek != null
                          ? AppColors.brand
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _draftWeek != null ? '第 $_draftWeek 周' : '选择教学周',
                        style: TextStyle(
                          fontSize: AppTypography.feedSummarySize,
                          fontWeight: FontWeight.w600,
                          color: _draftWeek != null
                              ? AppColors.brand
                              : AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: _draftWeek != null
                            ? AppColors.brand
                            : AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // 3. 星期选择 (1-7)
          const Text(
            '星期：',
            style: TextStyle(
              fontSize: AppTypography.feedSummarySize,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (int d = 1; d <= 7; d++)
                _buildSelectPill(
                  key: ValueKey('classroom-weekday-$d'),
                  label: formatWeekdayLabel(d),
                  selected: _draftWeekday == d,
                  enabled: !disabled,
                  onTap: () {
                    setState(() {
                      _invalidateActiveQuery();
                      _draftWeekday = d;
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),

          // 4. 节次多选 (1-12 小节 + 明确选择“全部节次”)
          Row(
            children: [
              const Text(
                '节次 (小节)：',
                style: TextStyle(
                  fontSize: AppTypography.feedSummarySize,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const Spacer(),
              _buildSelectPill(
                key: const ValueKey('classroom-sections-all'),
                label: '全部节次',
                selected: _draftAllSections,
                enabled: !disabled,
                onTap: () {
                  setState(() {
                    _invalidateActiveQuery();
                    _draftAllSections = !_draftAllSections;
                    if (_draftAllSections) {
                      _draftSections.clear();
                    }
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: filters.sectionNumbers.map((sec) {
              final selected =
                  _draftAllSections || _draftSections.contains(sec);
              return _buildSelectPill(
                key: ValueKey('classroom-section-$sec'),
                label: '第$sec节',
                selected: selected,
                enabled: !disabled,
                onTap: () {
                  setState(() {
                    _invalidateActiveQuery();
                    if (_draftAllSections) {
                      _draftAllSections = false;
                      _draftSections
                        ..clear()
                        ..add(sec);
                    } else if (_draftSections.contains(sec)) {
                      _draftSections.remove(sec);
                    } else {
                      _draftSections.add(sec);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 10),

          // 5. 更多筛选：教室类型、最小容量
          InkWell(
            key: const ValueKey('classroom-more-filters-toggle'),
            onTap: () =>
                setState(() => _moreFiltersExpanded = !_moreFiltersExpanded),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Text(
                    '更多筛选：教室类型、最小容量',
                    style: TextStyle(
                      fontSize: AppTypography.metaSize,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _moreFiltersExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_moreFiltersExpanded) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildLabeledDropdown<String?>(
                    label: '类型',
                    dropdownKey: const ValueKey('classroom-type-dropdown'),
                    value:
                        filters.roomTypes.any((t) => t.code == _draftRoomType)
                        ? _draftRoomType
                        : null,
                    hint: '全部类型',
                    enabled: !disabled,
                    items: roomTypeItems,
                    onChanged: (val) {
                      setState(() {
                        _invalidateActiveQuery();
                        _draftRoomType = val;
                      });
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    children: [
                      const Text(
                        '容量≥',
                        style: TextStyle(
                          fontSize: AppTypography.metaSize,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: AppColors.chipBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: TextField(
                            key: const ValueKey('classroom-min-capacity-input'),
                            controller: _capacityController,
                            enabled: !disabled,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: (_) {
                              setState(_invalidateActiveQuery);
                            },
                            style: const TextStyle(
                              fontSize: AppTypography.feedSummarySize,
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              filled: false,
                              border: InputBorder.none,
                              hintText: '不限 (人)',
                              hintStyle: TextStyle(
                                fontSize: AppTypography.metaSize,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),

          // 6. 查询按钮
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: const ValueKey('classroom-submit-query-btn'),
              onPressed: _canSubmitQuery ? _submitQuery : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.brand,
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFCBD5E1),
                disabledForegroundColor: Colors.white,
                elevation: 0,
              ),
              child: Text(_queryLoading ? '正在查询...' : '查询空教室'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLabeledDropdown<T>({
    required String label,
    required Key dropdownKey,
    required T? value,
    required String hint,
    required bool enabled,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Row(
      children: [
        Text(
          '$label：',
          style: const TextStyle(
            fontSize: AppTypography.metaSize,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: AppColors.chipBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                key: dropdownKey,
                value: value,
                isExpanded: true,
                hint: Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppTypography.metaSize,
                    color: AppColors.textSecondary,
                  ),
                ),
                style: const TextStyle(
                  fontSize: AppTypography.metaSize,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
                items: items,
                onChanged: enabled ? onChanged : null,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSelectPill({
    required Key key,
    required String label,
    required bool selected,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      onTap: enabled ? onTap : null,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.brand : AppColors.chipBg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppTypography.metaSize,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildResultArea(ClassroomFilters filters) {
    // 没有有效学期或校区时，显示不可查询状态
    if (!filters.canQuery) {
      return const AppStatusPanel(title: '当前暂无可查询的排课学期或校区');
    }

    if (_errorCode != null) {
      return _buildErrorPanel(_errorCode!, _errorMessage);
    }

    if (_queryLoading) {
      return const AppStatusPanel(title: '正在查询空教室', loading: true);
    }

    // 用户尚未提交查询时，显示提示，不展示假结果
    final report = _report;
    if (_committedQuery == null || report == null) {
      return const AppStatusPanel(
        title: '请选择时段后查询',
        message: '选择教学周、星期与节次后点击“查询空教室”',
      );
    }

    final isDirty = _isDraftDirtyComparedToCommitted;
    // 结果上方的时段、校区摘要严格使用本次已提交查询及响应数据
    final summaryText = <String>[
      if (report.campus.name.isNotEmpty) report.campus.name,
      if (report.building != null && report.building!.name.isNotEmpty)
        report.building!.name,
      '第${report.week}周',
      formatWeekdayLabel(report.weekday),
      formatSectionSummary(report.sections, allDayFree: report.allDayFree),
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isDirty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.warningSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.warningSoftBorder),
            ),
            child: const Text(
              '筛选条件已修改，以下为上一组条件的结果；请点击“查询空教室”更新',
              style: TextStyle(
                fontSize: AppTypography.metaSize,
                fontWeight: FontWeight.w600,
                color: Color(0xFFB45309),
              ),
            ),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                summaryText,
                style: const TextStyle(
                  fontSize: AppTypography.feedSummarySize,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    '找到 ${report.total} 间空教室',
                    style: const TextStyle(
                      fontSize: AppTypography.groupTitleSize,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '最近同步：${formatJwSyncedAt(report.syncedAt)}',
                    style: const TextStyle(
                      fontSize: AppTypography.metaSize,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (report.total == 0)
          const AppStatusPanel(title: '该时段暂无符合条件的空教室')
        else ...[
          for (final room in _accumulatedRooms) ...[
            _buildRoomCard(room),
            const SizedBox(height: 10),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Center(
              child: Text(
                '该时段无排课，实际开放情况以现场为准。',
                style: TextStyle(
                  fontSize: AppTypography.metaSize,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
          if (_loadMoreError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Center(
                child: Column(
                  children: [
                    Text(
                      _loadMoreError!,
                      style: const TextStyle(
                        fontSize: AppTypography.metaSize,
                        color: AppColors.danger,
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('classroom-retry-load-more-btn'),
                      onPressed: _loadingMore ? null : _loadNextPage,
                      child: const Text('重试加载本页'),
                    ),
                  ],
                ),
              ),
            )
          else if (report.hasNextPage)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Center(
                child: OutlinedButton(
                  key: const ValueKey('classroom-load-more-btn'),
                  onPressed: _loadingMore ? null : _loadNextPage,
                  child: Text(_loadingMore ? '加载中...' : '加载更多'),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildRoomCard(EmptyClassroomItem room) {
    return Container(
      key: ValueKey('classroom-room-${room.tempKey}'),
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.feedDivider),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.brandSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.meeting_room_outlined,
              size: 20,
              color: AppColors.brand,
            ),
          ),
          const SizedBox(width: AppSpacing.avatarTextGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  room.roomName,
                  style: const TextStyle(
                    fontSize: AppTypography.itemTitleSize,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${room.campusName} · ${room.type} · ${room.capacity} 人',
                  style: const TextStyle(
                    fontSize: AppTypography.metaSize,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
