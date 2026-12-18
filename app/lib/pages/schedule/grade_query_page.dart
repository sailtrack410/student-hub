import 'package:flutter/material.dart';

import '../../api/grade_api.dart';
import '../../models/grade_models.dart';
import '../profile/jw_auth_page.dart';

class GradeQueryPage extends StatefulWidget {
  const GradeQueryPage({super.key, this.loadReport});
  final Future<GradeReport> Function()? loadReport;
  @override
  State<GradeQueryPage> createState() => _GradeQueryPageState();
}

class _GradeQueryPageState extends State<GradeQueryPage> {
  GradeReport? _report;
  int _termIndex = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _report = null;
    });
    try {
      final report =
          await (widget.loadReport?.call() ?? GradeApi.fetchReport());
      if (mounted) {
        setState(() {
          _report = report;
          _termIndex = 0;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _authenticate() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const JwAuthPage(isReauth: true)));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final terms = _report?.terms ?? const <GradeTerm>[];
    final term = terms.isEmpty ? null : terms[_termIndex];
    final overallGpa = _report?.summary?.averageGradePoint;
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(title: const Text('学期成绩与GPA')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    TextButton(onPressed: _load, child: const Text('重试')),
                    TextButton(
                      onPressed: _authenticate,
                      child: const Text('教务认证'),
                    ),
                  ],
                ),
              ),
            )
          : term == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('暂无成绩'),
                  TextButton(onPressed: _load, child: const Text('刷新')),
                ],
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: DropdownButtonFormField<int>(
                    initialValue: _termIndex,
                    isExpanded: true,
                    items: [
                      for (int i = 0; i < terms.length; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text(terms[i].termName, maxLines: 2),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _termIndex = value);
                    },
                  ),
                ),
                Container(
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _summary(
                        '入学以来GPA',
                        overallGpa?.toStringAsFixed(2) ?? '—',
                      ),
                      _summary('学期学分', term.credits.toStringAsFixed(1)),
                      _summary(
                        '挂科科目',
                        '${term.courses.where((c) => !c.passed).length}',
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      itemCount: term.courses.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final course = term.courses[index];
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 48,
                                  child: Text(
                                    course.score.isEmpty ? '—' : course.score,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        course.courseName,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        '${course.credit} 学分 · ${course.category.isNotEmpty ? course.category : course.courseType}',
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '绩点 ${course.gradePoint?.toStringAsFixed(1) ?? '—'}',
                                    ),
                                    Text(
                                      course.passed ? '通过' : '未通过',
                                      style: TextStyle(
                                        color: course.passed
                                            ? Colors.green
                                            : Colors.red,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _summary(String label, String value) => Column(
    children: [
      Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      const SizedBox(height: 8),
      Text(
        value,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.bold,
        ),
      ),
    ],
  );
}
