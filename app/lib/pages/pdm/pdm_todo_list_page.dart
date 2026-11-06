import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/pdm_api.dart';
import '../../models/pdm_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import 'pdm_connection_page.dart';
import 'pdm_growth_page.dart';
import 'pdm_notification_list_page.dart';

/// 办事 → 我的待办 (PDM 成长待办)
/// 调用 GET /api/app/pdm/todos，根据 action.target 跳转到学期目标、月计划/总结、导师区域或通知详情。
class PdmTodoListPage extends StatefulWidget {
  final PdmTasks? initialTasks;

  const PdmTodoListPage({super.key, this.initialTasks});

  @override
  State<PdmTodoListPage> createState() => _PdmTodoListPageState();
}

class _PdmTodoListPageState extends State<PdmTodoListPage> {
  PdmTasks _tasks = const PdmTasks();
  bool _loading = true;
  String? _errorCode;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialTasks != null) {
      _tasks = widget.initialTasks!;
      _loading = false;
    } else {
      _load();
    }
  }

  Future<void> _load({bool refresh = false}) async {
    setState(() {
      _loading = true;
      _errorCode = null;
      _errorMessage = null;
    });
    try {
      final res = await PdmApi.todos(refresh: refresh);
      if (!mounted) return;
      setState(() {
        _tasks = res.content;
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
        _errorMessage = '获取 PDM 待办失败，请稍后重试';
      });
    }
  }

  Future<void> _openConnection() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const PdmConnectionPage()));
    if (mounted) _load(refresh: true);
  }

  void _handleTaskAction(PdmTask task) {
    PdmActionNavigator.open(context, task.action);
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
          _tasks.pendingCount > 0
              ? 'PDM 成长待办 (${_tasks.pendingCount})'
              : 'PDM 成长待办',
          style: const TextStyle(
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: PdmTodoListBody(
        tasks: _tasks,
        loading: _loading,
        errorCode: _errorCode,
        errorMessage: _errorMessage,
        onRefresh: () => _load(refresh: true),
        onOpenConnection: _openConnection,
        onTapTask: _handleTaskAction,
      ),
    );
  }
}

/// 可嵌入到「办事 → 我的申请/我的待办」Tab 中的 PDM 待办视图组件
class PdmTodoListBody extends StatelessWidget {
  final PdmTasks tasks;
  final bool loading;
  final String? errorCode;
  final String? errorMessage;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenConnection;
  final ValueChanged<PdmTask> onTapTask;

  const PdmTodoListBody({
    super.key,
    required this.tasks,
    required this.loading,
    required this.errorCode,
    required this.errorMessage,
    required this.onRefresh,
    required this.onOpenConnection,
    required this.onTapTask,
  });

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (errorCode == 'PDM_409_01' || errorCode == 'PDM_401_01') {
      final isExpired = errorCode == 'PDM_401_01';
      return AppStatusPanel(
        title: isExpired ? 'PDM 授权已失效' : '尚未连接 PDM 账号',
        message: isExpired
            ? '请前往“我的 → PDM 连接”重新导入有效链接，不会清除当前平台登录态。'
            : '连接后即可查看本学期目标、月度计划/总结等 PDM 待办事项。',
        onRetry: onOpenConnection,
        retryLabel: isExpired ? '重新导入链接' : '去连接 PDM',
      );
    }
    if (errorCode != null) {
      return AppStatusPanel(
        title: errorMessage ?? 'PDM 服务暂时不可用',
        message: '学校服务异常时保留原凭证，可稍后重试。',
        onRetry: onRefresh,
        retryLabel: '重试',
      );
    }
    if (tasks.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        color: AppColors.brand,
        child: ListView(
          children: const [
            SizedBox(height: 110),
            AppStatusPanel(
              title: '暂无 PDM 待办事项',
              message: '当前学期目标与周期总结均已处理或暂未发布',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.brand,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        itemCount: tasks.items.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  _statBadge('待处理', '${tasks.pendingCount}', AppColors.brand),
                  const SizedBox(width: 14),
                  _statBadge(
                    '已完成',
                    '${tasks.completedCount}',
                    const Color(0xFF059669),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Text(
                      '点击事项查看对应目标或总结详情；如需填写提交请前往钉钉 PDM 学生端。',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }
          final item = tasks.items[index - 1];
          return _buildTaskCard(item);
        },
      ),
    );
  }

  Widget _statBadge(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildTaskCard(PdmTask item) {
    final completed = item.isCompleted;
    final actionText = switch (item.action.target) {
      'PDM_TERM_GOAL' => '查看学期目标',
      'PDM_RECORDS' =>
        item.action.parameters['kind'] == 'PLAN' ? '查看月目标' : '查看月总结',
      'PDM_MENTOR' => '查看导师反馈',
      'PDM_NOTIFICATION' => '查看通知',
      _ => '查看成长概览',
    };
    // 使用后端稳定生成的 SHA256 字符串 id 作为 key，不直接使用可能为 null 的 upstreamId
    return Material(
      key: ValueKey('pdm-todo-${item.id}'),
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onTapTask(item),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.feedDivider),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: completed
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  completed
                      ? Icons.check_circle_outline_rounded
                      : Icons.pending_actions_rounded,
                  size: 20,
                  color: completed
                      ? const Color(0xFF059669)
                      : const Color(0xFFD97706),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title.isNotEmpty ? item.title : 'PDM 待办事项',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: completed
                            ? AppColors.textSecondary
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: completed
                                ? const Color(0xFFECFDF5)
                                : const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            item.dueLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: completed
                                  ? const Color(0xFF059669)
                                  : const Color(0xFFB45309),
                            ),
                          ),
                        ),
                        if (item.description?.isNotEmpty == true &&
                            item.description != item.title) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.description!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                actionText,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.brand,
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.brand,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 统一处理 PDM `action.target` 应用内跳转
abstract final class PdmActionNavigator {
  static Future<void> open(BuildContext context, PdmAction action) {
    switch (action.target) {
      case 'PDM_TERM_GOAL':
        return Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const PdmGrowthPage(initialTabIndex: 1),
          ),
        );
      case 'PDM_RECORDS':
        final period = action.parameters['period'] ?? 'MONTH';
        final kind = action.parameters['kind'] ?? 'SUMMARY';
        return Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PdmGrowthPage(
              initialTabIndex: 2,
              initialRecordPeriod: period,
              initialRecordKind: kind,
            ),
          ),
        );
      case 'PDM_MENTOR':
        return Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                const PdmGrowthPage(initialTabIndex: 0, highlightMentor: true),
          ),
        );
      case 'PDM_NOTIFICATION':
        final id = action.parameters['id'] ?? '';
        if (id.isNotEmpty) {
          return Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PdmNotificationDetailPage(notificationId: id),
            ),
          );
        }
        return Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const PdmNotificationListPage()),
        );
      case 'PDM_HOME':
      default:
        return Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const PdmGrowthPage(initialTabIndex: 0),
          ),
        );
    }
  }
}
