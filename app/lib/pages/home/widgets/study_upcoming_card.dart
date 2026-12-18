import 'dart:async';

import 'package:flutter/material.dart';

import '../../../api/study_api.dart';
import '../../../models/study_models.dart';
import '../../../theme/app_theme.dart';
import '../../schedule/exam_schedule_page.dart';
import '../../service/my_requests_page.dart';
import '../../study/study_plan_detail_page.dart';
import '../../study/study_review_page.dart';
import '../../study/study_todos_body.dart';

/// 教务会话不可用时，学习待办仍独立加载。
class StudyUpcomingCard extends StatefulWidget {
  const StudyUpcomingCard({super.key});
  @override
  State<StudyUpcomingCard> createState() => _StudyUpcomingCardState();
}

class _StudyUpcomingCardState extends State<StudyUpcomingCard> {
  List<StudyExamView> _exams = [];
  List<StudyTodoItem> _todos = [];
  StreamSubscription<void>? _events;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _events = StudyStateEvents.changes.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final gen = ++_generation;
    await Future.wait([
      () async {
        try {
          final r = await StudyApi.fetchExams();
          if (mounted && gen == _generation) {
            setState(
              () => _exams =
                  r.exams
                      .where(
                        (e) => e.isSourceAvailable && e.timeStatus != 'ENDED',
                      )
                      .toList()
                    ..sort(
                      (a, b) => (a.startsAt ?? '9999').compareTo(
                        b.startsAt ?? '9999',
                      ),
                    ),
            );
          }
        } catch (_) {
          if (mounted && gen == _generation) setState(() => _exams = []);
        }
      }(),
      () async {
        try {
          final r = await StudyApi.fetchTodos(pageSize: 3);
          if (mounted && gen == _generation) setState(() => _todos = r.items);
        } catch (_) {
          if (mounted && gen == _generation) setState(() => _todos = []);
        }
      }(),
    ]);
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_exams.isEmpty && _todos.isEmpty) return const SizedBox.shrink();
    // 学习待办优先，同时在有考试时保留一个近期考试入口，总计最多三条。
    final todos = _todos.take(_exams.isEmpty ? 3 : 2).toList();
    final exams = _exams.take(3 - todos.length);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Card(
        child: Column(
          children: [
            ListTile(
              title: const Text(
                '近期安排',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              trailing: TextButton(
                onPressed: () =>
                    _open(const MyRequestsPage(initialShowStudyTodos: true)),
                child: const Text('学习待办'),
              ),
            ),
            for (final todo in todos)
              ListTile(
                dense: true,
                leading: Icon(
                  todo.isReview
                      ? Icons.rate_review_outlined
                      : Icons.menu_book_outlined,
                  color: AppColors.brand,
                ),
                title: Text(
                  todo.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  todo.dueAt == null
                      ? todo.stateLabel
                      : '${formatStudyDueAt(todo.dueAt!)} · ${todo.stateLabel}',
                ),
                onTap: () => _open(
                  todo.isReview
                      ? StudyReviewPage(planId: todo.planId)
                      : StudyPlanDetailPage(
                          planId: todo.planId,
                          highlightSessionId: todo.sessionId,
                        ),
                ),
              ),
            for (final exam in exams)
              ListTile(
                dense: true,
                leading: const Icon(
                  Icons.event_note_outlined,
                  color: AppColors.brand,
                ),
                title: Text(
                  exam.courseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(exam.countdownOrStatusText()),
                onTap: () => _open(
                  ExamDetailPage(examId: exam.id, initialStudyExam: exam),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
