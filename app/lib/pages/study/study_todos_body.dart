import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/study_api.dart';
import '../../models/study_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import '../profile/jw_auth_page.dart';
import 'study_plan_detail_page.dart';
import 'study_plan_list_page.dart';
import 'study_review_page.dart';

class StudyTodosBody extends StatefulWidget {
  const StudyTodosBody({super.key, this.onCountChanged});
  final ValueChanged<int>? onCountChanged;
  @override
  State<StudyTodosBody> createState() => _StudyTodosBodyState();
}

class _StudyTodosBodyState extends State<StudyTodosBody> {
  StudyPage<StudyTodoItem> _page = const StudyPage();
  List<StudyTodoItem> _items = [];
  ApiException? _error;
  bool _loading = true;
  bool _more = false;
  int _generation = 0;
  RequestCancellation? _cancel;
  StreamSubscription<void>? _events;
  @override
  void initState() {
    super.initState();
    _events = StudyStateEvents.changes.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _events?.cancel();
    _cancel?.cancel();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final gen = ++_generation;
    _cancel?.cancel();
    final cancel = RequestCancellation();
    _cancel = cancel;
    setState(() {
      _error = null;
      if (more) {
        _more = true;
      } else {
        _loading = true;
        _more = false;
      }
    });
    try {
      final page = await StudyApi.fetchTodos(
        page: more ? _page.page + 1 : 1,
        cancellation: cancel,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _page = page;
        final seen = _items.map((e) => e.id).toSet();
        _items = more
            ? [..._items, ...page.items.where((e) => seen.add(e.id))]
            : page.items;
        _loading = false;
        _more = false;
      });
      widget.onCountChanged?.call(page.total);
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loading = false;
        _more = false;
        _error = e is ApiException
            ? e
            : const ApiException(code: 'ERROR', message: '学习待办加载失败');
      });
    }
  }

  Future<void> _open(StudyTodoItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => item.isReview
            ? StudyReviewPage(planId: item.planId)
            : StudyPlanDetailPage(
                planId: item.planId,
                highlightSessionId: item.sessionId,
              ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _retry() async {
    if (_error?.code == 'JW_401_02') {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const JwAuthPage(isReauth: true)),
      );
      if (!mounted) return;
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const StudyPlanListPage()),
              );
              if (mounted) await _load();
            },
            child: const Text('复习计划'),
          ),
        ),
        if (_loading)
          const AppStatusPanel(title: '正在加载学习待办', loading: true)
        else ...[
          if (_error != null)
            AppStatusPanel(
              title: _error!.message,
              onRetry: _retry,
              retryLabel: _error!.code == 'JW_401_02' ? '去教务认证' : '重试',
            ),
          if (_error == null && _items.isEmpty)
            const AppStatusPanel(title: '暂无学习待办'),
          for (final item in _items)
            Card(
              key: ValueKey('study-todo-${item.id}'),
              child: ListTile(
                leading: Icon(
                  item.isReview
                      ? Icons.rate_review_outlined
                      : Icons.menu_book_outlined,
                  color: AppColors.brand,
                ),
                title: Text(item.title),
                subtitle: Text(
                  [
                    if (item.dueAt != null) formatStudyDueAt(item.dueAt!),
                    item.stateLabel,
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(item),
              ),
            ),
          if (_page.hasNextPage)
            TextButton(
              onPressed: _more ? null : () => _load(more: true),
              child: Text(_more ? '正在加载…' : '加载更多'),
            ),
        ],
      ],
    ),
  );
}

String formatStudyDueAt(String raw) {
  final date = DateTime.tryParse(raw)?.toLocal();
  if (date == null) return raw;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.month}月${date.day}日 ${two(date.hour)}:${two(date.minute)}';
}
