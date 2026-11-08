import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/api_client.dart';
import '../../api/study_api.dart';
import '../../models/jw_query_models.dart';
import '../../models/study_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import '../profile/jw_auth_page.dart';
import '../schedule/empty_classroom_page.dart';
import '../schedule/exam_schedule_page.dart';
import 'study_plan_list_page.dart';
import 'study_review_page.dart';

/// 复习计划详情页
/// 从上到下：考试摘要 → 目标分和备注 → 学习进度 → 学习时段 → 考后复盘。
/// 严格维护 plan.version / session.version / review.version 三个独立乐观锁版本。
class StudyPlanDetailPage extends StatefulWidget {
  final String planId;
  final String? highlightSessionId;
  final StudyPlanDetail? initialDetail;

  const StudyPlanDetailPage({
    super.key,
    required this.planId,
    this.highlightSessionId,
    this.initialDetail,
  });

  @override
  State<StudyPlanDetailPage> createState() => _StudyPlanDetailPageState();
}

class _StudyPlanDetailPageState extends State<StudyPlanDetailPage> {
  StudyPlanDetail? _detail;
  bool _loading = true;
  bool _syncingExam = false;
  bool _operating = false;
  String? _errorCode;
  String? _errorMessage;
  int _loadGeneration = 0;
  bool get _busy =>
      _loading || _operating || _syncingExam || _errorCode != null;

  @override
  void initState() {
    super.initState();
    if (widget.initialDetail != null) {
      _detail = widget.initialDetail;
      _loading = false;
    } else {
      _load();
    }
  }

  Future<void> _retry() async {
    if (_errorCode == 'JW_401_02') {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const JwAuthPage(isReauth: true)),
      );
      if (!mounted) return;
    }
    await _load();
  }

  Future<void> _load({bool silent = false}) async {
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _errorCode = null;
      _errorMessage = null;
    });
    try {
      final res = await StudyApi.fetchPlanDetail(widget.planId);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _detail = res;
        _loading = false;
        _errorCode = null;
        _errorMessage = null;
      });
    } on ApiException catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      if (e.code == 'STUDY_404_01') {
        _showToast('该复习计划不存在或已切换教务账号');
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _loading = false;
        _errorCode = e.code;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _errorCode = 'ERROR';
        _errorMessage = '加载复习计划详情失败';
      });
    }
  }

  Future<void> _handleSyncExam() async {
    if (_busy) return;
    setState(() => _syncingExam = true);
    try {
      final updated = await StudyApi.syncPlanExam(widget.planId);
      if (!mounted) return;
      setState(() {
        _detail = updated;
        _syncingExam = false;
      });
      _showToast('已重新读取考试安排');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _syncingExam = false);
      if (e.code == 'JW_401_02') {
        _showToast('教务认证已失效，请重新认证后再更新考试安排');
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const JwAuthPage(isReauth: true)),
        );
        return;
      }
      _showToast(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _syncingExam = false);
      _showToast('更新考试安排失败，已保留本地快照');
    }
  }

  Future<void> _handleEditPlan() async {
    if (_busy) return;
    final detail = _detail;
    if (detail == null) return;
    final updated = await Navigator.of(context).push<StudyPlanDetail>(
      MaterialPageRoute(
        builder: (_) => StudyPlanFormPage(existingPlan: detail.plan),
      ),
    );
    if (!mounted) return;
    if (updated != null) {
      setState(() => _detail = updated);
    } else {
      await _load(silent: true);
    }
  }

  Future<void> _handleChangePlanState(String targetState) async {
    if (_busy) return;
    final detail = _detail;
    if (detail == null) return;
    final plan = detail.plan;

    if (targetState == 'COMPLETED' && plan.plannedSessionCount > 0) {
      _showToast('请先完成或取消剩余 ${plan.plannedSessionCount} 个待执行学习时段');
      return;
    }

    if (targetState == 'CANCELLED') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('确认取消复习计划？'),
          content: const Text(
            '取消计划后，剩余待执行的学习时段将自动取消，且无法再恢复为进行中或新填考后复盘（已完成的历史记录将保留）。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('再想想'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
              ),
              child: const Text('确认取消'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _operating = true);
    try {
      final updated = await StudyApi.updatePlan(
        planId: plan.id,
        expectedVersion: plan.version,
        title: plan.title,
        targetScore: plan.targetScore,
        note: plan.note,
        state: targetState,
      );
      if (!mounted) return;
      setState(() {
        _detail = updated;
        _operating = false;
      });
      _showToast(targetState == 'COMPLETED' ? '已标记复习计划完成' : '已取消复习计划');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _operating = false);
      _showToast(e.message);
      await _load(silent: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _operating = false);
      _showToast('操作失败，请稍后重试');
    }
  }

  Future<void> _openSessionSheet({StudySessionView? existing}) async {
    if (_busy) return;
    final detail = _detail;
    if (detail == null) return;
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _StudySessionFormSheet(
        planId: detail.plan.id,
        exam: detail.plan.exam,
        existing: existing,
      ),
    );
    if (changed == true && mounted) {
      await _load(silent: true);
    }
  }

  Future<void> _handleCompleteSession(StudySessionView session) async {
    if (_busy) return;
    final start = DateTime.tryParse(
      '${session.date}T${session.startTime}:00+08:00',
    );
    if (start == null || DateTime.now().isBefore(start)) {
      _showToast('学习时段尚未开始，暂不能完成');
      return;
    }
    final controller = TextEditingController(text: '60');
    final minutes = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('完成学习时段'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              session.title,
              style: const TextStyle(
                fontSize: AppTypography.itemTitleSize,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              '实际学习分钟数 (1—1440 整数) *',
              style: TextStyle(
                fontSize: AppTypography.metaSize,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey('study-session-actual-minutes-input'),
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(hintText: '如 90'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          ElevatedButton(
            key: const ValueKey('study-session-confirm-complete-btn'),
            onPressed: () {
              final val = int.tryParse(controller.text.trim());
              if (val == null || val < 1 || val > 1440) {
                _showToast('实际学习分钟数须为 1–1440 的整数');
                return;
              }
              Navigator.of(ctx).pop(val);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
            ),
            child: const Text('确认完成'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (minutes == null || !mounted) return;

    await _submitSessionState(
      session,
      state: 'COMPLETED',
      actualMinutes: minutes,
    );
  }

  Future<void> _submitSessionState(
    StudySessionView session, {
    required String state,
    int? actualMinutes,
  }) async {
    if (_busy) return;
    setState(() => _operating = true);
    try {
      await StudyApi.updateSessionState(
        planId: widget.planId,
        sessionId: session.id,
        expectedVersion: session.version,
        state: state,
        actualMinutes: actualMinutes,
      );
      if (!mounted) return;
      setState(() => _operating = false);
      // 子记录变更会递增父计划版本，必须刷新详情
      await _load(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _operating = false);
      _showToast(e.message);
      await _load(silent: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _operating = false);
      _showToast('更新学习时段状态失败');
    }
  }

  Future<void> _openStudyClassroom(StudySessionView session) async {
    if (_busy) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            EmptyClassroomPage(planId: widget.planId, session: session),
      ),
    );
    if (mounted) {
      // 去自习可能更新了时段的教室上下文并递增了父计划版本，返回后刷新详情
      await _load(silent: true);
    }
  }

  Future<void> _openReview() async {
    if (_busy) return;
    final detail = _detail;
    if (detail == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            StudyReviewPage(planId: widget.planId, initialPlan: detail.plan),
      ),
    );
    if (mounted) {
      await _load(silent: true);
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
    final detail = _detail;
    final plan = detail?.plan;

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
          '复习计划详情',
          style: TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          if (plan != null)
            TextButton(
              key: const ValueKey('study-plan-detail-edit-btn'),
              onPressed: _busy ? null : _handleEditPlan,
              child: const Text('编辑'),
            ),
          if (plan != null && plan.isActive)
            PopupMenuButton<String>(
              key: const ValueKey('study-plan-detail-more-menu'),
              enabled: !_busy,
              onSelected: _handleChangePlanState,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'COMPLETED', child: Text('完成复习计划')),
                PopupMenuItem(
                  value: 'CANCELLED',
                  child: Text(
                    '取消复习计划',
                    style: TextStyle(color: AppColors.danger),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading && _detail == null) {
      return const AppStatusPanel(title: '正在加载计划详情', loading: true);
    }
    if (_errorCode != null && _detail == null) {
      return AppStatusPanel(
        title: _errorMessage ?? '加载计划详情失败',
        onRetry: _retry,
      );
    }
    final detail = _detail;
    if (detail == null) {
      return AppStatusPanel(title: '暂无计划数据', onRetry: _retry);
    }

    final plan = detail.plan;
    return RefreshIndicator(
      onRefresh: () => _load(silent: false),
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
          if (_loading) const LinearProgressIndicator(),
          if (_errorCode != null)
            AppStatusPanel(
              title: _errorMessage ?? '详情刷新失败，请重试',
              onRetry: _retry,
            ),
          _buildExamSummaryCard(plan),
          const SizedBox(height: AppSpacing.cardGap),
          _buildGoalAndNoteCard(plan),
          const SizedBox(height: AppSpacing.cardGap),
          _buildProgressCard(plan),
          const SizedBox(height: AppSpacing.cardGap),
          _buildSessionsCard(plan, detail.sessions),
          const SizedBox(height: AppSpacing.cardGap),
          _buildReviewCard(plan, detail.review),
        ],
      ),
    );
  }

  Widget _buildExamSummaryCard(StudyPlanView plan) {
    final exam = plan.exam;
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
          Row(
            children: [
              Expanded(
                child: Text(
                  exam.courseName,
                  style: const TextStyle(
                    fontSize: AppTypography.cardTitleSize,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: exam.isSourceMissing
                      ? AppColors.warningSoft
                      : AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  exam.isSourceMissing ? '待核实安排' : exam.countdownOrStatusText(),
                  style: TextStyle(
                    fontSize: AppTypography.metaSize,
                    fontWeight: FontWeight.w600,
                    color: exam.isSourceMissing
                        ? const Color(0xFFB45309)
                        : AppColors.brand,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${exam.displayDate} ${exam.displayTime} · 地点：${exam.displayLocation} · 座位：${exam.displaySeatNo}',
            style: const TextStyle(
              fontSize: AppTypography.feedSummarySize,
              color: AppColors.textBody,
            ),
          ),
          if (exam.isSourceMissing) ...[
            const SizedBox(height: 8),
            const Text(
              '提示：上次同步时学校当前列表未返回该场考试，历史计划已为您保留，请核实教务最新考试安排。',
              style: TextStyle(
                fontSize: AppTypography.metaSize,
                color: Color(0xFFB45309),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '同步时间：${formatJwSyncedAt(exam.syncedAt)}',
                style: const TextStyle(
                  fontSize: AppTypography.metaSize,
                  color: AppColors.textSecondary,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ExamDetailPage(
                        examId: exam.id,
                        initialStudyExam: exam,
                      ),
                    ),
                  );
                },
                child: const Text('考试详情', style: TextStyle(fontSize: 12)),
              ),
              TextButton.icon(
                key: const ValueKey('study-plan-sync-exam-btn'),
                onPressed: _busy ? null : _handleSyncExam,
                icon: const Icon(Icons.sync_rounded, size: 15),
                label: Text(
                  _syncingExam ? '更新中...' : '更新考试安排',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGoalAndNoteCard(StudyPlanView plan) {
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
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.title,
                  style: const TextStyle(
                    fontSize: AppTypography.groupTitleSize,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: plan.isActive ? AppColors.brandSoft : AppColors.chipBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  plan.stateLabel,
                  style: TextStyle(
                    fontSize: AppTypography.metaSize,
                    fontWeight: FontWeight.w600,
                    color: plan.isActive
                        ? AppColors.brand
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '个人目标分：${plan.formattedTargetScore}',
            style: const TextStyle(
              fontSize: AppTypography.feedSummarySize,
              fontWeight: FontWeight.w600,
              color: AppColors.textBody,
            ),
          ),
          if (plan.note != null && plan.note!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              plan.note!.trim(),
              style: const TextStyle(
                fontSize: AppTypography.feedSummarySize,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProgressCard(StudyPlanView plan) {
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
          Row(
            children: [
              const Text(
                '学习进度',
                style: TextStyle(
                  fontSize: AppTypography.groupTitleSize,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '${plan.completionPercent}%',
                style: const TextStyle(
                  fontSize: AppTypography.groupTitleSize,
                  fontWeight: FontWeight.bold,
                  color: AppColors.brand,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (plan.completionPercent / 100.0).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: AppColors.chipBg,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.brand),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              Text(
                '已完成 ${plan.completedSessionCount} 段',
                style: const TextStyle(
                  fontSize: AppTypography.metaSize,
                  color: Color(0xFF059669),
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '待执行 ${plan.plannedSessionCount} 段',
                style: const TextStyle(
                  fontSize: AppTypography.metaSize,
                  color: AppColors.textSecondary,
                ),
              ),
              if (plan.cancelledSessionCount > 0)
                Text(
                  '已取消 ${plan.cancelledSessionCount} 段',
                  style: const TextStyle(
                    fontSize: AppTypography.metaSize,
                    color: AppColors.textTertiary,
                  ),
                ),
              Text(
                '累计自报时长 ${plan.actualMinutes} 分钟',
                style: const TextStyle(
                  fontSize: AppTypography.metaSize,
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSessionsCard(
    StudyPlanView plan,
    List<StudySessionView> sessions,
  ) {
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
          Row(
            children: [
              Text(
                '学习时段 (${sessions.length})',
                style: const TextStyle(
                  fontSize: AppTypography.groupTitleSize,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              if (plan.isActive)
                TextButton.icon(
                  key: const ValueKey('study-plan-add-session-btn'),
                  onPressed: _busy ? null : () => _openSessionSheet(),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('添加时段'),
                ),
            ],
          ),
          if (sessions.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '尚未安排具体复习时段，点击右上角“添加时段”安排复习时间并查找自习空教室。',
                style: TextStyle(
                  fontSize: AppTypography.feedSummarySize,
                  color: AppColors.textSecondary,
                ),
              ),
            )
          else
            for (var i = 0; i < sessions.length; i++) ...[
              if (i > 0)
                const Divider(height: 20, color: AppColors.feedDivider),
              _buildSessionRow(plan, sessions[i]),
            ],
        ],
      ),
    );
  }

  Widget _buildSessionRow(StudyPlanView plan, StudySessionView session) {
    final highlighted = widget.highlightSessionId == session.id;
    return Container(
      key: ValueKey('study-session-item-${session.id}'),
      padding: highlighted ? const EdgeInsets.all(10) : EdgeInsets.zero,
      decoration: highlighted
          ? BoxDecoration(
              color: AppColors.brandSoft,
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  session.title,
                  style: TextStyle(
                    fontSize: AppTypography.itemTitleSize,
                    fontWeight: FontWeight.bold,
                    color: session.isCancelled
                        ? AppColors.textTertiary
                        : AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                session.isCompleted && session.actualMinutes != null
                    ? '已完成 · ${session.actualMinutes}分钟'
                    : session.stateLabel,
                style: TextStyle(
                  fontSize: AppTypography.metaSize,
                  fontWeight: FontWeight.w600,
                  color: session.isCompleted
                      ? const Color(0xFF059669)
                      : (session.isCancelled
                            ? AppColors.textTertiary
                            : AppColors.brand),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${session.date}  ${session.startTime}—${session.endTime}',
            style: const TextStyle(
              fontSize: AppTypography.metaSize,
              color: AppColors.textSecondary,
            ),
          ),
          if (plan.isActive) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (session.isPlanned) ...[
                  _smallActionChip(
                    key: ValueKey('study-session-go-study-${session.id}'),
                    label: '去自习',
                    primary: true,
                    onTap: () => _openStudyClassroom(session),
                  ),
                  _smallActionChip(
                    key: ValueKey('study-session-complete-${session.id}'),
                    label: '完成学习',
                    onTap: () => _handleCompleteSession(session),
                  ),
                  _smallActionChip(
                    key: ValueKey('study-session-edit-${session.id}'),
                    label: '编辑',
                    onTap: () => _openSessionSheet(existing: session),
                  ),
                  _smallActionChip(
                    key: ValueKey('study-session-cancel-${session.id}'),
                    label: '取消',
                    onTap: () =>
                        _submitSessionState(session, state: 'CANCELLED'),
                  ),
                ] else ...[
                  _smallActionChip(
                    key: ValueKey('study-session-restore-${session.id}'),
                    label: session.isCompleted ? '撤销完成' : '恢复待执行',
                    onTap: () => _submitSessionState(session, state: 'PLANNED'),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _smallActionChip({
    required Key key,
    required String label,
    bool primary = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: _busy ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: primary ? AppColors.brand : AppColors.chipBg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppTypography.metaSize,
            fontWeight: FontWeight.w600,
            color: primary ? Colors.white : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildReviewCard(StudyPlanView plan, StudyReviewView? review) {
    final status = plan.reviewStatus;
    final canOpenReview =
        status == 'PENDING' ||
        status == 'COMPLETED' ||
        status == 'UNKNOWN' ||
        status == 'NEEDS_CONFIRMATION' ||
        review != null;

    final buttonLabel = switch (status) {
      'COMPLETED' => '查看复盘',
      'PENDING' => '填写考后复盘',
      'UNKNOWN' || 'NEEDS_CONFIRMATION' => '确认并复盘',
      _ => null,
    };

    return Container(
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.feedDivider),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '考后复盘',
                  style: TextStyle(
                    fontSize: AppTypography.groupTitleSize,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  review != null ? review.summary : plan.reviewStatusLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppTypography.feedSummarySize,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (canOpenReview && buttonLabel != null) ...[
            const SizedBox(width: 10),
            ElevatedButton(
              key: const ValueKey('study-plan-review-action-btn'),
              onPressed: _busy ? null : _openReview,
              style: ElevatedButton.styleFrom(
                backgroundColor: status == 'COMPLETED'
                    ? AppColors.brandSoft
                    : AppColors.brand,
                foregroundColor: status == 'COMPLETED'
                    ? AppColors.brand
                    : Colors.white,
                elevation: 0,
              ),
              child: Text(buttonLabel),
            ),
          ],
        ],
      ),
    );
  }
}

/// 添加 / 编辑学习时段底部表单（时间统一输出 HH:mm）
class _StudySessionFormSheet extends StatefulWidget {
  final String planId;
  final StudyExamView exam;
  final StudySessionView? existing;

  const _StudySessionFormSheet({
    required this.planId,
    required this.exam,
    this.existing,
  });

  @override
  State<_StudySessionFormSheet> createState() => _StudySessionFormSheetState();
}

class _StudySessionFormSheetState extends State<_StudySessionFormSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _dateController;
  late final TextEditingController _startController;
  late final TextEditingController _endController;
  late final String _clientRequestId;
  StudySessionDraft? _pendingDraft;
  bool _uncertain = false;
  bool get _fieldsLocked => _submitting || _uncertain;
  bool _submitting = false;
  String? _errorText;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final todayStr = '${now.year}-${two(now.month)}-${two(now.day)}';

    _titleController = TextEditingController(text: ex?.title ?? '');
    _dateController = TextEditingController(text: ex?.date ?? todayStr);
    _startController = TextEditingController(
      text: ex != null ? normalizeStudyTime(ex.startTime) : '19:00',
    );
    _endController = TextEditingController(
      text: ex != null ? normalizeStudyTime(ex.endTime) : '20:30',
    );
    final rand = Random();
    _clientRequestId =
        'sess-${List.generate(10, (_) => rand.nextInt(36).toRadixString(36)).join()}';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _dateController.dispose();
    _startController.dispose();
    _endController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(_dateController.text.trim()) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(DateTime(now.year, now.month, now.day))
          ? now
          : initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (picked != null) {
      String two(int n) => n.toString().padLeft(2, '0');
      setState(() {
        _dateController.text =
            '${picked.year}-${two(picked.month)}-${two(picked.day)}';
      });
    }
  }

  Future<void> _pickTime(TextEditingController ctrl) async {
    final parts = ctrl.text.trim().split(':');
    final initial = parts.length >= 2
        ? TimeOfDay(
            hour: int.tryParse(parts[0]) ?? 19,
            minute: int.tryParse(parts[1]) ?? 0,
          )
        : const TimeOfDay(hour: 19, minute: 0);
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null) {
      String two(int n) => n.toString().padLeft(2, '0');
      setState(() {
        ctrl.text = '${two(picked.hour)}:${two(picked.minute)}';
      });
    }
  }

  bool _isValidHhMm(String s) =>
      RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(s);

  Future<void> _submit() async {
    if (_submitting) return;
    final title = _titleController.text.trim();
    final date = _dateController.text.trim();
    final start = normalizeStudyTime(_startController.text);
    final end = normalizeStudyTime(_endController.text);

    if (title.isEmpty) {
      setState(() => _errorText = '请填写学习内容');
      return;
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      setState(() => _errorText = '日期格式须为 YYYY-MM-DD');
      return;
    }
    if (!_isValidHhMm(start) || !_isValidHhMm(end)) {
      setState(() => _errorText = '起止时间须为精确到分钟的 HH:mm 格式');
      return;
    }
    if (end.compareTo(start) <= 0) {
      setState(() => _errorText = '结束时间须晚于开始时间（同一天内）');
      return;
    }

    final day = DateTime.tryParse(date);
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    if (day == null ||
        day.year != int.parse(date.substring(0, 4)) ||
        day.month != int.parse(date.substring(5, 7)) ||
        day.day != int.parse(date.substring(8, 10)) ||
        day.isBefore(DateTime(now.year, now.month, now.day))) {
      setState(() => _errorText = '请选择有效日期，不能安排过去日期');
      return;
    }
    final ends = DateTime.tryParse('${date}T$end:00+08:00');
    final examStarts = DateTime.tryParse(widget.exam.startsAt ?? '');
    if (examStarts != null && ends != null && ends.isAfter(examStarts)) {
      setState(() => _errorText = '学习时段须在考试开始前结束');
      return;
    }
    final ex = widget.existing;
    final draft =
        _pendingDraft ??
        StudySessionDraft(
          title: title,
          date: date,
          startTime: start,
          endTime: end,
          // 编辑时完整保留已确认的教室上下文参数，避免 PUT 全量替换丢失
          campusId: ex?.campusId,
          classroomSemesterCode: ex?.classroomSemesterCode,
          teachingWeek: ex?.teachingWeek,
          sections: ex != null && ex.sections.isNotEmpty
              ? encodeSectionParam(ex.sections)
              : null,
        );

    _pendingDraft = draft;
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      if (_isEditing) {
        await StudyApi.updateSession(
          planId: widget.planId,
          sessionId: ex!.id,
          expectedVersion: ex.version,
          schedule: draft,
        );
      } else {
        await StudyApi.addSession(
          planId: widget.planId,
          clientRequestId: _clientRequestId,
          schedule: draft,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'STUDY_409_02') {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        _submitting = false;
        _uncertain =
            e.kind == ApiErrorKind.timeout ||
            e.kind == ApiErrorKind.network ||
            e.kind == ApiErrorKind.server;
        if (!_uncertain) _pendingDraft = null;
        _errorText = _uncertain ? '保存结果尚未确认，请重试原请求；也可关闭后刷新计划确认。' : e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _uncertain = true;
        _errorText = '保存结果尚未确认，请重试原请求；也可关闭后刷新计划确认。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  _isEditing ? '编辑学习时段' : '添加学习时段',
                  style: const TextStyle(
                    fontSize: AppTypography.groupTitleSize,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            if (_errorText != null) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _errorText!,
                  style: const TextStyle(
                    fontSize: AppTypography.metaSize,
                    color: AppColors.danger,
                  ),
                ),
              ),
            ],
            const Text(
              '学习内容 *',
              style: TextStyle(
                fontSize: AppTypography.feedSummarySize,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey('study-session-title-input'),
              controller: _titleController,
              enabled: !_fieldsLocked,
              decoration: const InputDecoration(hintText: '例如：第3章课后题与错题复盘'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '日期 (YYYY-MM-DD) *',
                        style: TextStyle(
                          fontSize: AppTypography.metaSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('study-session-date-input'),
                        controller: _dateController,
                        enabled: !_fieldsLocked,
                        decoration: InputDecoration(
                          suffixIcon: IconButton(
                            onPressed: _fieldsLocked ? null : _pickDate,
                            icon: const Icon(
                              Icons.calendar_today_rounded,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '开始时刻 (HH:mm) *',
                        style: TextStyle(
                          fontSize: AppTypography.metaSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('study-session-start-input'),
                        controller: _startController,
                        enabled: !_fieldsLocked,
                        decoration: InputDecoration(
                          suffixIcon: IconButton(
                            onPressed: _fieldsLocked
                                ? null
                                : () => _pickTime(_startController),
                            icon: const Icon(
                              Icons.access_time_rounded,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '结束时刻 (HH:mm) *',
                        style: TextStyle(
                          fontSize: AppTypography.metaSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('study-session-end-input'),
                        controller: _endController,
                        enabled: !_fieldsLocked,
                        decoration: InputDecoration(
                          suffixIcon: IconButton(
                            onPressed: _fieldsLocked
                                ? null
                                : () => _pickTime(_endController),
                            icon: const Icon(
                              Icons.access_time_rounded,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              '教室查询学期、校区、教学周和节次可在点击“去自习”时确认补齐。',
              style: TextStyle(
                fontSize: AppTypography.metaSize,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('study-session-save-btn'),
                onPressed: _submitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brand,
                  foregroundColor: Colors.white,
                  elevation: 0,
                ),
                child: Text(_submitting ? '正在保存...' : '保存时段'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
