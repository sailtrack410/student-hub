import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/api_client.dart';
import '../../api/study_api.dart';
import '../../models/study_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import '../schedule/exam_schedule_page.dart';
import '../profile/jw_auth_page.dart';
import 'study_plan_detail_page.dart';

/// 办事 → 教务服务 → 复习计划
/// 分页查询当前教务账号的复习计划（进行中 ACTIVE / 已完成 COMPLETED / 已取消 CANCELLED）。
class StudyPlanListPage extends StatefulWidget {
  final String initialStateFilter;

  const StudyPlanListPage({super.key, this.initialStateFilter = 'ACTIVE'});

  @override
  State<StudyPlanListPage> createState() => _StudyPlanListPageState();
}

class _StudyPlanListPageState extends State<StudyPlanListPage> {
  static const List<(String, String)> _stateTabs = [
    ('ACTIVE', '进行中'),
    ('COMPLETED', '已完成'),
    ('CANCELLED', '已取消'),
  ];

  late String _selectedState;
  StudyPage<StudyPlanView> _pageData = const StudyPage();
  List<StudyPlanView> _items = const [];
  bool _loading = true;
  bool _loadingMore = false;
  String? _errorMessage;
  String? _errorCode;
  int _generation = 0;
  RequestCancellation? _activeCancel;

  @override
  void initState() {
    super.initState();
    _selectedState = _stateTabs.any((e) => e.$1 == widget.initialStateFilter)
        ? widget.initialStateFilter
        : 'ACTIVE';
    _load(page: 1, append: false);
  }

  @override
  void dispose() {
    _activeCancel?.cancel();
    super.dispose();
  }

  Future<void> _load({required int page, required bool append}) async {
    final gen = ++_generation;
    _activeCancel?.cancel();
    final cancel = RequestCancellation();
    _activeCancel = cancel;

    setState(() {
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
        _errorMessage = null;
      }
    });

    try {
      final res = await StudyApi.fetchPlans(
        state: _selectedState,
        page: page,
        pageSize: 20,
        cancellation: cancel,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _pageData = res;
        _loading = false;
        _loadingMore = false;
        _errorMessage = null;
        if (append) {
          final seen = _items.map((e) => e.id).toSet();
          _items = [..._items, ...res.items.where((e) => seen.add(e.id))];
        } else {
          _items = List<StudyPlanView>.of(res.items);
        }
      });
    } on ApiException catch (e) {
      if (!mounted || gen != _generation || e.code == 'CANCELLED') return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _errorMessage = e.message;
        _errorCode = e.code;
      });
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _errorMessage = '加载复习计划失败，请稍后重试';
      });
    }
  }

  void _onStateTabSelected(String state) {
    if (_selectedState == state) return;
    setState(() {
      _selectedState = state;
      _items = const [];
      _pageData = const StudyPage();
    });
    _load(page: 1, append: false);
  }

  Future<void> _openPlanDetail(String planId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => StudyPlanDetailPage(planId: planId)),
    );
    if (mounted) {
      await _load(page: 1, append: false);
    }
  }

  Future<void> _openExamSchedule() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ExamSchedulePage()));
    if (mounted) {
      await _load(page: 1, append: false);
    }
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
          '复习计划',
          style: TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('study-plan-list-open-exams'),
            onPressed: _openExamSchedule,
            child: const Text(
              '考试安排',
              style: TextStyle(
                fontSize: AppTypography.feedSummarySize,
                fontWeight: FontWeight.w600,
                color: AppColors.brand,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildStateFilterBar(),
          const Divider(height: 1, color: AppColors.feedDivider),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildStateFilterBar() {
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pageHorizontal,
        8,
        AppSpacing.pageHorizontal,
        10,
      ),
      child: Row(
        children: [
          for (var i = 0; i < _stateTabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                key: ValueKey('study-plan-filter-${_stateTabs[i].$1}'),
                onTap: () => _onStateTabSelected(_stateTabs[i].$1),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: _selectedState == _stateTabs[i].$1
                        ? AppColors.brand
                        : AppColors.chipBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _stateTabs[i].$2,
                    style: TextStyle(
                      fontSize: AppTypography.feedSummarySize,
                      fontWeight: FontWeight.w600,
                      color: _selectedState == _stateTabs[i].$1
                          ? Colors.white
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const AppStatusPanel(title: '正在加载复习计划', loading: true);
    }
    if (_errorMessage != null) {
      return AppStatusPanel(
        title: _errorMessage!,
        retryLabel: _errorCode == 'JW_401_02' ? '去教务认证' : '重试',
        onRetry: () async {
          if (_errorCode == 'JW_401_02') {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const JwAuthPage(isReauth: true),
              ),
            );
            if (!mounted) return;
          }
          await _load(page: 1, append: false);
        },
      );
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _load(page: 1, append: false),
        color: AppColors.brand,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 100),
            AppStatusPanel(
              title: '暂无复习计划',
              message: '可在考试安排中选择对应科目加入复习计划',
              onRetry: _openExamSchedule,
              retryLabel: '查看考试安排',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(page: 1, append: false),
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
        itemCount: _items.length + (_pageData.hasNextPage ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.cardGap),
        itemBuilder: (context, index) {
          if (index >= _items.length) {
            return Center(
              child: OutlinedButton(
                key: const ValueKey('study-plan-load-more-btn'),
                onPressed: _loadingMore
                    ? null
                    : () => _load(page: _pageData.page + 1, append: true),
                child: Text(_loadingMore ? '加载中...' : '加载更多'),
              ),
            );
          }
          return _buildPlanCard(_items[index]);
        },
      ),
    );
  }

  Widget _buildPlanCard(StudyPlanView item) {
    final exam = item.exam;
    final examLine = <String>[
      if (exam.courseName.isNotEmpty) exam.courseName,
      if (exam.examDate != null && exam.examDate!.trim().isNotEmpty)
        exam.examDate!.trim(),
    ].join(' · ');

    return Material(
      key: ValueKey('study-plan-card-${item.id}'),
      color: AppColors.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openPlanDetail(item.id),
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
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppTypography.cardTitleSize,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: item.isActive
                          ? AppColors.brandSoft
                          : AppColors.chipBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      item.stateLabel,
                      style: TextStyle(
                        fontSize: AppTypography.metaSize,
                        fontWeight: FontWeight.w600,
                        color: item.isActive
                            ? AppColors.brand
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              if (examLine.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  examLine,
                  style: const TextStyle(
                    fontSize: AppTypography.feedSummarySize,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (item.completionPercent / 100.0).clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: AppColors.chipBg,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.brand,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    '进度 ${item.completionPercent}%',
                    style: const TextStyle(
                      fontSize: AppTypography.metaSize,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '累计学习 ${item.actualMinutes} 分钟',
                    style: const TextStyle(
                      fontSize: AppTypography.metaSize,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    item.reviewStatusLabel,
                    style: TextStyle(
                      fontSize: AppTypography.metaSize,
                      fontWeight: item.reviewStatus == 'PENDING'
                          ? FontWeight.w600
                          : FontWeight.normal,
                      color: item.reviewStatus == 'PENDING'
                          ? const Color(0xFFD97706)
                          : AppColors.textSecondary,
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

/// 新建或编辑复习计划表单页
/// 新建时固定 `clientRequestId` 以保证超时重试幂等；编辑时携带 `expectedVersion` 全量提交。
class StudyPlanFormPage extends StatefulWidget {
  /// 新建计划时传入考试快照
  final StudyExamView? exam;

  /// 编辑计划时传入现有计划
  final StudyPlanView? existingPlan;

  const StudyPlanFormPage({super.key, this.exam, this.existingPlan})
    : assert(exam != null || existingPlan != null);

  @override
  State<StudyPlanFormPage> createState() => _StudyPlanFormPageState();
}

class _StudyPlanFormPageState extends State<StudyPlanFormPage> {
  late final TextEditingController _titleController;
  late final TextEditingController _scoreController;
  late final TextEditingController _noteController;

  late String _clientRequestId;
  StudyPlanView? _latestPlan;
  String? _lastSubmittedPayloadKey;
  bool _submitting = false;
  bool _uncertainAfterTimeout = false;

  bool get _isEditing => widget.existingPlan != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingPlan;
    _latestPlan = existing;
    final exam = widget.exam ?? existing!.exam;
    final defaultTitle = existing != null
        ? existing.title
        : '${exam.courseName}${exam.roundName != null ? exam.roundName! : ''}复习计划';

    _titleController = TextEditingController(text: defaultTitle);
    _scoreController = TextEditingController(
      text: existing?.targetScore != null
          ? (existing!.targetScore == existing.targetScore!.roundToDouble()
                ? '${existing.targetScore!.toInt()}'
                : '${existing.targetScore}')
          : '',
    );
    _noteController = TextEditingController(text: existing?.note ?? '');
    _clientRequestId = _generateClientRequestId(exam.id);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _scoreController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String _generateClientRequestId(String examId) {
    final rand = Random();
    final suffix = List.generate(
      8,
      (_) => rand.nextInt(36).toRadixString(36),
    ).join();
    final cleanExam = examId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    final prefix = cleanExam.isEmpty ? 'plan' : 'exam-$cleanExam';
    final raw = '$prefix-$suffix';
    return raw.length > 64 ? raw.substring(0, 64) : raw;
  }

  double? _parseScore() {
    final text = _scoreController.text.trim();
    if (text.isEmpty) return null;
    final val = double.tryParse(text);
    if (val == null || !val.isFinite || val < 0 || val > 100) return -1;
    final parts = text.split('.');
    if (parts.length == 2 && parts[1].length > 2) return -1;
    return val;
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      _showToast('请输入复习计划标题');
      return;
    }
    if (title.length > 200) {
      _showToast('标题最多 200 个字符');
      return;
    }
    final score = _parseScore();
    if (score == -1) {
      _showToast('个人目标分需为 0–100 之间的数字（最多两位小数）');
      return;
    }
    final note = _noteController.text.trim();
    if (note.length > 4000) {
      _showToast('备注最多 4000 个字符');
      return;
    }

    if (!_isEditing) {
      final payloadKey = '$title|$score|$note';
      if (_lastSubmittedPayloadKey != null &&
          _lastSubmittedPayloadKey != payloadKey &&
          !_uncertainAfterTimeout) {
        _clientRequestId = _generateClientRequestId(widget.exam!.id);
      }
      _lastSubmittedPayloadKey = payloadKey;
    }

    setState(() => _submitting = true);
    try {
      if (_isEditing) {
        final existing = _latestPlan!;
        final updated = await StudyApi.updatePlan(
          planId: existing.id,
          expectedVersion: existing.version,
          title: title,
          targetScore: score,
          note: note.isEmpty ? null : note,
          state: existing.state,
        );
        if (!mounted) return;
        Navigator.of(context).pop(updated);
      } else {
        final created = await StudyApi.createPlan(
          clientRequestId: _clientRequestId,
          examId: widget.exam!.id,
          title: title,
          targetScore: score,
          note: note.isEmpty ? null : note,
        );
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => StudyPlanDetailPage(
              planId: created.plan.id,
              initialDetail: created,
            ),
          ),
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        if (e.kind == ApiErrorKind.timeout ||
            e.kind == ApiErrorKind.network ||
            e.kind == ApiErrorKind.server) {
          _uncertainAfterTimeout = true;
        }
      });
      if (_isEditing && e.code == 'STUDY_409_02') {
        try {
          final latest = await StudyApi.fetchPlanDetail(_latestPlan!.id);
          if (!mounted) return;
          setState(() {
            _latestPlan = latest.plan;
            _titleController.text = latest.plan.title;
            _scoreController.text = latest.plan.targetScore?.toString() ?? '';
            _noteController.text = latest.plan.note ?? '';
            _uncertainAfterTimeout = false;
          });
          _showToast('版本已更新，已载入最新内容，请重新编辑');
        } catch (_) {
          _showToast('最新版本读取失败，请返回详情刷新后编辑');
        }
        return;
      }
      if (!_isEditing && e.code == 'STUDY_409_02') {
        await _recoverExistingPlanOnConflict();
        return;
      }
      _showToast(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _uncertainAfterTimeout = true;
      });
      _showToast('提交失败，请重试（重试将复用原请求标识避免重复创建）');
    }
  }

  Future<void> _recoverExistingPlanOnConflict() async {
    try {
      final latestExam = await StudyApi.fetchExam(widget.exam!.id);
      if (!mounted) return;
      if (latestExam.hasPlan) {
        _showToast('该考试已有复习计划，正在为您打开');
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => StudyPlanDetailPage(planId: latestExam.planId!),
          ),
        );
        return;
      }
    } catch (_) {}
    _showToast('该考试已存在计划或请求冲突，请返回刷新查看');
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
    final exam = widget.exam ?? widget.existingPlan!.exam;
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
        title: Text(
          _isEditing ? '编辑复习计划' : '加入复习计划',
          style: const TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.pageHorizontal),
        children: [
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
                  '关联考试：${exam.courseName}',
                  style: const TextStyle(
                    fontSize: AppTypography.itemTitleSize,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${exam.displayDate} ${exam.displayTime} · 地点：${exam.displayLocation}',
                  style: const TextStyle(
                    fontSize: AppTypography.metaSize,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Divider(height: 24, color: AppColors.feedDivider),
                const Text(
                  '计划标题 *',
                  style: TextStyle(
                    fontSize: AppTypography.feedSummarySize,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const ValueKey('study-plan-title-input'),
                  controller: _titleController,
                  enabled: !_submitting && !_uncertainAfterTimeout,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    hintText: '例如：高等数学期末复习',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  '个人目标分 (0—100，选填)',
                  style: TextStyle(
                    fontSize: AppTypography.feedSummarySize,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const ValueKey('study-plan-target-score-input'),
                  controller: _scoreController,
                  enabled: !_submitting && !_uncertainAfterTimeout,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  decoration: const InputDecoration(
                    hintText: '仅作为个人学习目标分，不代表实际成绩',
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  '复习备注 (选填)',
                  style: TextStyle(
                    fontSize: AppTypography.feedSummarySize,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const ValueKey('study-plan-note-input'),
                  controller: _noteController,
                  enabled: !_submitting && !_uncertainAfterTimeout,
                  minLines: 3,
                  maxLines: 5,
                  maxLength: 4000,
                  decoration: const InputDecoration(
                    hintText: '记录重点章节、题型或复习安排...',
                  ),
                ),
                if (_uncertainAfterTimeout) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.warningSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '保存结果尚未确认，请重试原请求；也可返回列表刷新确认后再编辑。',
                            style: TextStyle(
                              fontSize: AppTypography.metaSize,
                              color: Color(0xFFB45309),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    key: const ValueKey('study-plan-submit-btn'),
                    onPressed: _submitting ? null : _handleSubmit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.brand,
                      foregroundColor: Colors.white,
                      elevation: 0,
                    ),
                    child: Text(
                      _submitting
                          ? '正在保存...'
                          : (_isEditing ? '保存修改' : '创建复习计划'),
                    ),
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
