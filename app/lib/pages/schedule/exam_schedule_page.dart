import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/jw_query_api.dart';
import '../../api/study_api.dart';
import '../../models/study_models.dart';
import '../study/study_plan_list_page.dart';
import '../study/study_plan_detail_page.dart';
import '../../models/jw_query_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import '../profile/jw_auth_page.dart';

/// 办事大厅 → 教务服务 → 考试安排
/// 支持学期与轮次筛选、考试卡片列表、点击进入考试详情、下拉刷新及三种成功空态区分。
class ExamSchedulePage extends StatefulWidget {
  final ExamFilters? initialFilters;
  final StudyExamList? initialReport;

  const ExamSchedulePage({super.key, this.initialFilters, this.initialReport});

  @override
  State<ExamSchedulePage> createState() => _ExamSchedulePageState();
}

class _ExamSchedulePageState extends State<ExamSchedulePage> {
  ExamFilters? _filters;
  StudyExamList? _report;

  String? _selectedSemesterCode;
  String? _selectedRoundCode;

  bool _filtersLoading = true;
  bool _reportLoading = false;

  String? _errorCode;
  String? _errorMessage;
  bool _staleUpdateFailed = false;

  int _filterGeneration = 0;
  int _reportGeneration = 0;
  RequestCancellation? _activeFilterCancel;
  RequestCancellation? _activeReportCancel;

  @override
  void initState() {
    super.initState();
    if (widget.initialFilters != null) {
      _filters = widget.initialFilters;
      _selectedSemesterCode = widget.initialFilters!.semesterCode;
      _selectedRoundCode = widget.initialFilters!.availableRounds.isNotEmpty
          ? widget.initialFilters!.availableRounds.first.code
          : null;
      _filtersLoading = false;
      if (widget.initialReport != null) {
        _report = widget.initialReport;
      } else if (_selectedSemesterCode != null && _selectedRoundCode != null) {
        _loadReport(
          semesterCode: _selectedSemesterCode!,
          roundCode: _selectedRoundCode!,
        );
      }
    } else {
      _loadFiltersAndInitialReport();
    }
  }

  @override
  void dispose() {
    _activeFilterCancel?.cancel();
    _activeReportCancel?.cancel();
    super.dispose();
  }

  Future<void> _loadFiltersAndInitialReport({
    String? requestedSemesterCode,
    String? preserveRoundCode,
    bool isRefresh = false,
  }) async {
    final gen = ++_filterGeneration;
    ++_reportGeneration;
    _activeFilterCancel?.cancel();
    _activeReportCancel?.cancel();
    final cancel = RequestCancellation();
    _activeFilterCancel = cancel;

    setState(() {
      if (!isRefresh || _filters == null) {
        _filtersLoading = true;
      }
      _reportLoading = false;
      _errorCode = null;
      _errorMessage = null;
      _staleUpdateFailed = false;
    });

    try {
      final filters = await JwQueryApi.fetchExamFilters(
        semesterCode: requestedSemesterCode,
        cancellation: cancel,
      );
      if (!mounted || gen != _filterGeneration) return;

      final validSemester = filters.semesterCode;
      final rounds = filters.availableRounds;
      String? nextRound;
      var roundInvalidated = false;

      if (rounds.isNotEmpty) {
        if (preserveRoundCode != null &&
            rounds.any((r) => r.code == preserveRoundCode)) {
          nextRound = preserveRoundCode;
        } else {
          if (preserveRoundCode != null) roundInvalidated = true;
          nextRound = rounds.first.code;
        }
      }

      setState(() {
        _filters = filters;
        _selectedSemesterCode = validSemester;
        _selectedRoundCode = nextRound;
        _filtersLoading = false;
        if (validSemester == null || nextRound == null) {
          _report = null;
        }
      });

      if (roundInvalidated && mounted) {
        _showToast('原选考试轮次已变更，已为您切换到当前有效轮次');
      }

      if (validSemester != null && nextRound != null) {
        await _loadReport(
          semesterCode: validSemester,
          roundCode: nextRound,
          isRefresh: isRefresh,
        );
      }
    } on ApiException catch (e) {
      if (!mounted || gen != _filterGeneration || e.code == 'CANCELLED') return;
      _handleApiError(e, isRefresh: isRefresh);
    } catch (_) {
      if (!mounted || gen != _filterGeneration) return;
      setState(() {
        _filtersLoading = false;
        _reportLoading = false;
        if (isRefresh && _report != null) {
          _staleUpdateFailed = true;
        } else {
          _errorCode = 'NETWORK_ERROR';
          _errorMessage = '网络连接失败，请稍后重试';
        }
      });
    }
  }

  Future<void> _loadReport({
    required String semesterCode,
    required String roundCode,
    bool isRefresh = false,
  }) async {
    final gen = ++_reportGeneration;
    _activeReportCancel?.cancel();
    final cancel = RequestCancellation();
    _activeReportCancel = cancel;

    setState(() {
      if (!isRefresh || _report == null) {
        _reportLoading = true;
      }
      _errorCode = null;
      _errorMessage = null;
      _staleUpdateFailed = false;
    });

    try {
      final report = await StudyApi.fetchExams(
        semesterCode: semesterCode,
        round: roundCode,
        cancellation: cancel,
      );
      if (!mounted || gen != _reportGeneration) return;
      setState(() {
        _report = report;
        _reportLoading = false;
        _staleUpdateFailed = false;
      });
    } on ApiException catch (e) {
      if (!mounted || gen != _reportGeneration || e.code == 'CANCELLED') return;
      if (e.code == 'COMMON_400') {
        _showToast(e.message);
        await _loadFiltersAndInitialReport(
          requestedSemesterCode: null,
          preserveRoundCode: null,
        );
        return;
      }
      _handleApiError(e, isRefresh: isRefresh);
    } catch (_) {
      if (!mounted || gen != _reportGeneration) return;
      setState(() {
        _reportLoading = false;
        if (isRefresh && _report != null) {
          _staleUpdateFailed = true;
        } else {
          _errorCode = 'NETWORK_ERROR';
          _errorMessage = '网络连接失败，请稍后重试';
        }
      });
    }
  }

  void _handleApiError(ApiException e, {required bool isRefresh}) {
    setState(() {
      _filtersLoading = false;
      _reportLoading = false;
      if (isRefresh &&
          _report != null &&
          e.code != 'JW_401_02' &&
          e.code != 'AUTH_403') {
        _staleUpdateFailed = true;
        _errorMessage = e.message;
      } else {
        _errorCode = e.code;
        _errorMessage = e.message;
      }
    });
  }

  void _onSemesterChanged(String? nextSemester) {
    if (nextSemester == null || nextSemester == _selectedSemesterCode) return;
    setState(() {
      _selectedSemesterCode = nextSemester;
      _selectedRoundCode = null;
      _report = null;
      _errorCode = null;
      _errorMessage = null;
    });
    unawaited(
      _loadFiltersAndInitialReport(requestedSemesterCode: nextSemester),
    );
  }

  void _onRoundChanged(String? nextRound) {
    if (nextRound == null ||
        nextRound == _selectedRoundCode ||
        _selectedSemesterCode == null) {
      return;
    }
    setState(() {
      _selectedRoundCode = nextRound;
      _report = null;
      _errorCode = null;
      _errorMessage = null;
    });
    unawaited(
      _loadReport(semesterCode: _selectedSemesterCode!, roundCode: nextRound),
    );
  }

  Future<void> _onPullRefresh() {
    return _loadFiltersAndInitialReport(
      requestedSemesterCode: _selectedSemesterCode,
      preserveRoundCode: _selectedRoundCode,
      isRefresh: true,
    );
  }

  Future<void> _openJwAuth() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const JwAuthPage(isReauth: true)));
    if (!mounted) return;
    await _loadFiltersAndInitialReport(
      requestedSemesterCode: _selectedSemesterCode,
      preserveRoundCode: _selectedRoundCode,
    );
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
          '考试安排',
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
      return const AppStatusPanel(title: '正在加载考试筛选条件', loading: true);
    }

    if (_errorCode != null) {
      return _buildErrorPanel(_errorCode!, _errorMessage);
    }

    final filters = _filters;
    if (filters == null) {
      return AppStatusPanel(
        title: '考试筛选条件加载失败',
        onRetry: _loadFiltersAndInitialReport,
      );
    }

    // 空态 1：学校未发布考试学期
    if (filters.semesterCode == null || filters.availableSemesters.isEmpty) {
      return RefreshIndicator(
        onRefresh: _onPullRefresh,
        color: AppColors.brand,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 120),
            AppStatusPanel(title: '暂无已发布的考试学期'),
          ],
        ),
      );
    }

    return Column(
      children: [
        _buildFilterHeader(filters),
        const Divider(height: 1, thickness: 1, color: AppColors.feedDivider),
        if (_staleUpdateFailed) _buildStaleWarningBar(),
        Expanded(child: _buildContentArea(filters)),
      ],
    );
  }

  Widget _buildErrorPanel(String code, String? message) {
    if (code == 'JW_401_02') {
      return AppStatusPanel(
        title: '教务认证已失效或尚未绑定',
        message: message ?? '请完成学生教务认证后查看考试安排，不会影响当前平台登录态。',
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
        message: '当前环境尚未开启考试查询接口，请核对服务版本。',
        onRetry: () => _loadFiltersAndInitialReport(
          requestedSemesterCode: _selectedSemesterCode,
          preserveRoundCode: _selectedRoundCode,
        ),
      );
    }
    return AppStatusPanel(
      title: code == 'JW_502_01' ? '教务服务暂不可用' : (message ?? '查询失败，请稍后重试'),
      message: code == 'JW_502_01' ? (message ?? '学校教务系统响应超时或异常，请稍后重试') : null,
      onRetry: () => _loadFiltersAndInitialReport(
        requestedSemesterCode: _selectedSemesterCode,
        preserveRoundCode: _selectedRoundCode,
      ),
      retryLabel: '重试',
    );
  }

  Widget _buildStaleWarningBar() {
    return Container(
      width: double.infinity,
      color: AppColors.warningSoft,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: Color(0xFFB45309),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage ?? '更新失败，当前显示为上次加载的考试记录',
              style: const TextStyle(
                fontSize: AppTypography.metaSize,
                color: Color(0xFFB45309),
              ),
            ),
          ),
          TextButton(
            onPressed: _onPullRefresh,
            child: const Text('重试', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterHeader(ExamFilters filters) {
    final controlsDisabled = _filtersLoading || _reportLoading;
    final semesters = filters.availableSemesters;
    final rounds = filters.availableRounds;

    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pageHorizontal,
        10,
        AppSpacing.pageHorizontal,
        12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildDropdownRow(
            label: '学期',
            key: const ValueKey('exam-semester-dropdown'),
            value: semesters.any((s) => s.code == _selectedSemesterCode)
                ? _selectedSemesterCode
                : null,
            options: semesters,
            enabled: !controlsDisabled && semesters.isNotEmpty,
            hint: '暂无可选学期',
            onChanged: _onSemesterChanged,
          ),
          const SizedBox(height: 8),
          _buildDropdownRow(
            label: '轮次',
            key: const ValueKey('exam-round-dropdown'),
            value: rounds.any((r) => r.code == _selectedRoundCode)
                ? _selectedRoundCode
                : null,
            options: rounds,
            enabled: !controlsDisabled && rounds.isNotEmpty,
            hint: '该学期暂无已发布轮次',
            onChanged: _onRoundChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildDropdownRow({
    required String label,
    required Key key,
    required String? value,
    required List<JwOption> options,
    required bool enabled,
    required String hint,
    required ValueChanged<String?> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(
            '$label：',
            style: const TextStyle(
              fontSize: AppTypography.feedSummarySize,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppColors.chipBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: key,
                value: value,
                isExpanded: true,
                isDense: false,
                hint: Text(
                  hint,
                  style: const TextStyle(
                    fontSize: AppTypography.feedSummarySize,
                    color: AppColors.textSecondary,
                  ),
                ),
                style: const TextStyle(
                  fontSize: AppTypography.feedSummarySize,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
                items: options
                    .map(
                      (opt) => DropdownMenuItem<String>(
                        value: opt.code,
                        child: Text(
                          opt.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: enabled ? onChanged : null,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildContentArea(ExamFilters filters) {
    // 空态 2：已有学期，但轮次为空
    if (filters.availableRounds.isEmpty || _selectedRoundCode == null) {
      return RefreshIndicator(
        onRefresh: _onPullRefresh,
        color: AppColors.brand,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 100),
            AppStatusPanel(title: '该学期暂无已发布的考试轮次'),
          ],
        ),
      );
    }

    if (_reportLoading && _report == null) {
      return const AppStatusPanel(title: '正在查询考试安排', loading: true);
    }

    final report = _report;
    if (report == null) {
      return AppStatusPanel(
        title: '未能加载考试安排',
        onRetry: () => _loadReport(
          semesterCode: _selectedSemesterCode!,
          roundCode: _selectedRoundCode!,
        ),
      );
    }

    // 空态 3：有学期、有轮次，但考试列表为空
    if (report.isEmpty || report.exams.isEmpty) {
      final roundMsg = report.message.trim().isNotEmpty
          ? report.message.trim()
          : (report.roundName != null ? '${report.roundName} 暂无考试课程记录' : null);
      return RefreshIndicator(
        onRefresh: _onPullRefresh,
        color: AppColors.brand,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
          children: [
            const SizedBox(height: 60),
            AppStatusPanel(title: '当前轮次暂无考试安排', message: roundMsg),
            const SizedBox(height: 16),
            Center(
              child: Text(
                '最近同步：${formatJwSyncedAt(report.syncedAt)}',
                style: const TextStyle(
                  fontSize: AppTypography.metaSize,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _onPullRefresh,
      color: AppColors.brand,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pageHorizontal,
          12,
          AppSpacing.pageHorizontal,
          28,
        ),
        itemCount: report.exams.length + 2,
        separatorBuilder: (_, index) =>
            SizedBox(height: index == 0 ? 8 : AppSpacing.cardGap),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Text(
              '共 ${report.totalCount} 场考试',
              style: const TextStyle(
                fontSize: AppTypography.itemTitleSize,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            );
          }
          if (index == report.exams.length + 1) {
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Center(
                child: Text(
                  '最近同步：${formatJwSyncedAt(report.syncedAt)}',
                  style: const TextStyle(
                    fontSize: AppTypography.metaSize,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            );
          }
          final exam = report.exams[index - 1];
          return _buildExamCard(exam, index - 1, report);
        },
      ),
    );
  }

  Widget _buildExamCard(StudyExamView exam, int index, StudyExamList report) {
    final dateAndTime = <String>[
      if (exam.examDate != null && exam.examDate!.trim().isNotEmpty)
        exam.examDate!.trim(),
      if (exam.examTime != null && exam.examTime!.trim().isNotEmpty)
        exam.examTime!.trim(),
    ].join('  ');

    return Material(
      key: ValueKey('exam-card-$index'),
      color: AppColors.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) =>
                  ExamDetailPage(examId: exam.id, initialStudyExam: exam),
            ),
          );
          if (mounted) await _onPullRefresh();
        },
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.cardPadding),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.feedDivider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      exam.courseName,
                      style: const TextStyle(
                        fontSize: AppTypography.cardTitleSize,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                        height: AppTypography.titleLineHeight,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.brandSoft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      exam.displayExamType,
                      style: const TextStyle(
                        fontSize: AppTypography.metaSize,
                        fontWeight: FontWeight.w600,
                        color: AppColors.brand,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                dateAndTime.isNotEmpty ? dateAndTime : '—',
                style: const TextStyle(
                  fontSize: AppTypography.itemTitleSize,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textBody,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  Text(
                    '考试地点：${exam.displayLocation}',
                    style: const TextStyle(
                      fontSize: AppTypography.feedSummarySize,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    '座位号：${exam.displaySeatNo}',
                    style: const TextStyle(
                      fontSize: AppTypography.feedSummarySize,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 考试详情页
/// 展示课程名称、课程编号、学期、轮次、日期、时间、地点、座位和考试类型。
class ExamDetailPage extends StatefulWidget {
  final String examId;
  final StudyExamView? initialStudyExam;

  const ExamDetailPage({
    super.key,
    required this.examId,
    this.initialStudyExam,
  });

  @override
  State<ExamDetailPage> createState() => _ExamDetailPageState();
}

class _ExamDetailPageState extends State<ExamDetailPage> {
  StudyExamView? _exam;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _exam = widget.initialStudyExam;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final exam = await StudyApi.fetchExam(widget.examId);
      if (mounted) {
        setState(() {
          _exam = exam;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e is ApiException ? e.message : '考试详情加载失败';
        });
      }
    }
  }

  Future<void> _openPlan() async {
    final exam = _exam;
    if (exam == null || _loading || _error != null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => exam.hasPlan
            ? StudyPlanDetailPage(planId: exam.planId!)
            : StudyPlanFormPage(exam: exam),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final exam = _exam;
    final semesterName = exam?.semesterName;
    final roundName = exam?.roundName;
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
          '考试详情',
          style: TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: exam == null
          ? AppStatusPanel(
              title: _error ?? '正在加载考试详情',
              loading: _loading,
              onRetry: _error == null ? null : _load,
            )
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.pageHorizontal),
              children: [
                if (_error != null)
                  AppStatusPanel(title: _error!, onRetry: _load),
                if (_loading) const LinearProgressIndicator(),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.cardPadding),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.feedDivider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        exam.courseName,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                          height: AppTypography.titleLineHeight,
                        ),
                      ),
                      const Divider(height: 24, color: AppColors.feedDivider),
                      _detailRow('课程编号', exam.displayCourseCode),
                      _detailRow(
                        '考试学期',
                        (semesterName != null && semesterName.trim().isNotEmpty)
                            ? semesterName.trim()
                            : '—',
                      ),
                      _detailRow(
                        '考试轮次',
                        (roundName != null && roundName.trim().isNotEmpty)
                            ? roundName.trim()
                            : '—',
                      ),
                      _detailRow('考试日期', exam.displayDate),
                      _detailRow('考试时间', exam.displayTime),
                      _detailRow('考试地点', exam.displayLocation),
                      _detailRow('座位号', exam.displaySeatNo),
                      _detailRow('考试类型', exam.displayExamType, isLast: true),
                      const SizedBox(height: 16),
                      Text(
                        exam.countdownOrStatusText(),
                        style: const TextStyle(
                          color: AppColors.brand,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (exam.isSourceMissing)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('学校当前列表未返回该考试，请确认最新安排。'),
                        ),
                      if (exam.hasPlan || exam.canCreatePlan) ...[
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const ValueKey('exam-plan-action'),
                            onPressed: _loading || _error != null
                                ? null
                                : _openPlan,
                            child: Text(exam.hasPlan ? '查看复习计划' : '加入复习计划'),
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

  Widget _detailRow(String label, String value, {bool isLast = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: AppTypography.feedSummarySize,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(
                fontSize: AppTypography.itemTitleSize,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
