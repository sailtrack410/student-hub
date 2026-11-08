import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/api_client.dart';
import '../../api/study_api.dart';
import '../../models/study_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import '../profile/jw_auth_page.dart';

/// 考后复盘查看与填写/编辑页面
/// 首次保存 expectedVersion=0；后续编辑使用 review.version（不是 plan.version）。
/// UNKNOWN / NEEDS_CONFIRMATION 状态须用户显式勾选确认已考完；本地保存不显示“已提交学校 PDM”。
class StudyReviewPage extends StatefulWidget {
  final String planId;
  final StudyPlanView? initialPlan;

  const StudyReviewPage({super.key, required this.planId, this.initialPlan});

  @override
  State<StudyReviewPage> createState() => _StudyReviewPageState();
}

class _StudyReviewPageState extends State<StudyReviewPage> {
  final TextEditingController _summaryController = TextEditingController();
  final TextEditingController _strengthsController = TextEditingController();
  final TextEditingController _weaknessesController = TextEditingController();
  final TextEditingController _nextActionsController = TextEditingController();
  final TextEditingController _ratingController = TextEditingController();

  StudyPlanView? _plan;
  StudyReviewView? _review;
  bool _loading = true;
  bool _submitting = false;
  bool _editingMode = false;
  bool _examEndedConfirmed = false;
  String? _errorCode;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _plan = widget.initialPlan;
    _load();
  }

  @override
  void dispose() {
    _summaryController.dispose();
    _strengthsController.dispose();
    _weaknessesController.dispose();
    _nextActionsController.dispose();
    _ratingController.dispose();
    super.dispose();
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorCode = null;
      _errorMessage = null;
    });
    try {
      final detail = await StudyApi.fetchPlanDetail(widget.planId);
      final review = await StudyApi.fetchReview(widget.planId);
      if (!mounted) return;
      _populateControllers(review);
      setState(() {
        _plan = detail.plan;
        _review = review;
        _editingMode = review == null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'STUDY_404_01') {
        _showToast('该复习计划不存在或不属于当前教务账号');
        Navigator.of(context).pop();
        return;
      }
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
        _errorMessage = '加载考后复盘失败，请稍后重试';
      });
    }
  }

  void _populateControllers(StudyReviewView? r) {
    _summaryController.text = r?.summary ?? '';
    _strengthsController.text = r?.strengths ?? '';
    _weaknessesController.text = r?.weaknesses ?? '';
    _nextActionsController.text = r?.nextActions ?? '';
    _ratingController.text = r?.selfRating != null ? '${r!.selfRating}' : '';
    _examEndedConfirmed = r?.endEvidence == 'USER_CONFIRMED';
  }

  bool get _needsManualEndConfirmation {
    final p = _plan;
    if (p == null) return false;
    final exam = p.exam;
    return !exam.isSourceAvailable || exam.endsAt == null;
  }

  bool get _isExamNotYetEnded {
    final p = _plan;
    if (p == null) return false;
    return p.reviewStatus == 'NOT_DUE';
  }

  Future<void> _handleSave() async {
    if (_submitting) return;
    final plan = _plan;
    if (plan == null) return;
    if (plan.isCancelled) {
      _showToast('已取消计划不能填写复盘');
      return;
    }
    if (_isExamNotYetEnded) {
      _showToast('考试尚未结束，不能填写考后复盘');
      return;
    }

    final summary = _summaryController.text.trim();
    final strengths = _strengthsController.text.trim();
    final weaknesses = _weaknessesController.text.trim();
    final nextActions = _nextActionsController.text.trim();
    final ratingText = _ratingController.text.trim();

    if (summary.isEmpty) {
      _showToast('请填写复盘总结');
      return;
    }
    if (weaknesses.isEmpty) {
      _showToast('请填写薄弱点分析');
      return;
    }
    if (nextActions.isEmpty) {
      _showToast('请填写下一步改进计划');
      return;
    }

    if ([
      summary,
      strengths,
      weaknesses,
      nextActions,
    ].any((text) => text.length > 4000)) {
      _showToast('每项复盘内容最多 4000 个字符');
      return;
    }
    int? selfRating;
    if (ratingText.isNotEmpty) {
      final parsed = int.tryParse(ratingText);
      if (parsed == null || parsed < 0 || parsed > 100) {
        _showToast('复盘自评需为 0–100 之间的整数');
        return;
      }
      selfRating = parsed;
    }

    if (_needsManualEndConfirmation && !_examEndedConfirmed) {
      _showToast('请先勾选“我确认该场考试已实际结束”');
      return;
    }

    setState(() => _submitting = true);
    try {
      final saved = await StudyApi.saveReview(
        planId: widget.planId,
        expectedVersion: _review?.version ?? 0,
        summary: summary,
        strengths: strengths.isEmpty ? null : strengths,
        weaknesses: weaknesses,
        nextActions: nextActions,
        selfRating: selfRating,
        examEndedConfirmed: _needsManualEndConfirmation
            ? _examEndedConfirmed
            : false,
      );
      if (!mounted) return;
      setState(() {
        _review = saved;
        _submitting = false;
        _editingMode = false;
      });
      _showToast('考后复盘已保存');
      Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.code == 'STUDY_409_02' || e.code == 'STUDY_409_01') {
        _showToast(e.message);
        await _load();
        return;
      }
      _showToast(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showToast('保存复盘失败，请稍后重试');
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
          '考后复盘',
          style: TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          if (_review != null && !_editingMode && _plan?.isCancelled != true)
            TextButton(
              key: const ValueKey('study-review-edit-toggle'),
              onPressed: () => setState(() => _editingMode = true),
              child: const Text('编辑'),
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const AppStatusPanel(title: '正在加载考后复盘', loading: true);
    }
    if (_errorCode != null) {
      return AppStatusPanel(title: _errorMessage ?? '加载失败', onRetry: _retry);
    }

    final plan = _plan;
    if (plan == null) {
      return AppStatusPanel(title: '计划不存在', onRetry: _retry);
    }

    if (plan.isCancelled && _review == null) {
      return const AppStatusPanel(
        title: '计划已取消',
        message: '已取消的复习计划不再填写新的考后复盘',
      );
    }

    if (_isExamNotYetEnded && _review == null) {
      return AppStatusPanel(
        title: '考试尚未结束',
        message:
            '课程「${plan.exam.courseName}」考试结束后即可填写复盘（${plan.exam.displayDate} ${plan.exam.displayTime}）。',
      );
    }

    if (!_editingMode && _review != null) {
      return _buildReadView(plan, _review!);
    }

    return _buildFormView(plan);
  }

  Widget _buildReadView(StudyPlanView plan, StudyReviewView r) {
    return ListView(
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      plan.exam.courseName,
                      style: const TextStyle(
                        fontSize: AppTypography.cardTitleSize,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (r.selfRating != null)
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
                        '复盘自评 ${r.selfRating}',
                        style: const TextStyle(
                          fontSize: AppTypography.metaSize,
                          fontWeight: FontWeight.w600,
                          color: AppColors.brand,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                '本地个人学习复盘记录（不会自动提交至学校 PDM）',
                style: TextStyle(
                  fontSize: AppTypography.metaSize,
                  color: AppColors.textSecondary,
                ),
              ),
              const Divider(height: 24, color: AppColors.feedDivider),
              _readSection('复盘总结', r.summary),
              if (r.strengths != null && r.strengths!.trim().isNotEmpty)
                _readSection('发挥优势', r.strengths!),
              _readSection('薄弱点分析', r.weaknesses),
              _readSection('下一步计划', r.nextActions, isLast: true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _readSection(String label, String content, {bool isLast = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: AppTypography.metaSize,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            content,
            style: const TextStyle(
              fontSize: AppTypography.itemTitleSize,
              color: AppColors.textPrimary,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormView(StudyPlanView plan) {
    final isMissingSource = plan.exam.isSourceMissing;
    return ListView(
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
                '${plan.exam.courseName} · 考后复盘',
                style: const TextStyle(
                  fontSize: AppTypography.cardTitleSize,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '仅保存在您的个人学习记录中，自评分不代表实际考试成绩。',
                style: TextStyle(
                  fontSize: AppTypography.metaSize,
                  color: AppColors.textSecondary,
                ),
              ),
              if (_needsManualEndConfirmation) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.warningSoftBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isMissingSource
                            ? '学校当前列表未返回该场考试，提交复盘前请确认您已实际参加完考试。'
                            : '该场考试在教务系统中未标注标准结束时刻，请在实际考完后勾选确认。',
                        style: const TextStyle(
                          fontSize: AppTypography.metaSize,
                          color: Color(0xFFB45309),
                        ),
                      ),
                      Material(
                        type: MaterialType.transparency,
                        child: CheckboxListTile(
                          key: const ValueKey(
                            'study-review-confirm-ended-checkbox',
                          ),
                          value: _examEndedConfirmed,
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          onChanged: _submitting
                              ? null
                              : (v) => setState(
                                  () => _examEndedConfirmed = v == true,
                                ),
                          title: const Text(
                            '我确认考试已结束',
                            style: TextStyle(
                              fontSize: AppTypography.feedSummarySize,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const Divider(height: 22, color: AppColors.feedDivider),
              _formLabel('整体总结 *'),
              TextField(
                key: const ValueKey('study-review-summary-input'),
                controller: _summaryController,
                enabled: !_submitting,
                minLines: 2,
                maxLines: 4,
                maxLength: 4000,
                decoration: const InputDecoration(
                  hintText: '回顾本次备考与考试整体表现...',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              _formLabel('发挥优势 (选填)'),
              TextField(
                key: const ValueKey('study-review-strengths-input'),
                controller: _strengthsController,
                enabled: !_submitting,
                minLines: 2,
                maxLines: 3,
                maxLength: 4000,
                decoration: const InputDecoration(
                  hintText: '掌握较好或复习到位的部分...',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              _formLabel('薄弱点分析 *'),
              TextField(
                key: const ValueKey('study-review-weaknesses-input'),
                controller: _weaknessesController,
                enabled: !_submitting,
                minLines: 2,
                maxLines: 4,
                maxLength: 4000,
                decoration: const InputDecoration(
                  hintText: '暴露出的知识盲区、解题速度或审题问题...',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              _formLabel('下一步行动 *'),
              TextField(
                key: const ValueKey('study-review-next-actions-input'),
                controller: _nextActionsController,
                enabled: !_submitting,
                minLines: 2,
                maxLines: 4,
                maxLength: 4000,
                decoration: const InputDecoration(
                  hintText: '后续课程或下一轮学习的具体改进安排...',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              _formLabel('复盘自评 (0—100 整数，选填)'),
              TextField(
                key: const ValueKey('study-review-rating-input'),
                controller: _ratingController,
                enabled: !_submitting,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  hintText: '对本次备考执行度的自我评分（非考试成绩）',
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const ValueKey('study-review-submit-btn'),
                  onPressed: _submitting ? null : _handleSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.brand,
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  child: Text(_submitting ? '正在保存...' : '保存考后复盘'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _formLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: AppTypography.feedSummarySize,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}
