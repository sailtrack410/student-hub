import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/api_client.dart';
import '../../api/jw_query_api.dart';
import '../../api/study_api.dart';
import '../../models/jw_query_models.dart';
import '../../models/study_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_status_panel.dart';
import '../profile/jw_auth_page.dart';

/// 保存学校查询上下文后，使用时段专属接口查询；不提供预约或占座。
class StudyClassroomPage extends StatefulWidget {
  const StudyClassroomPage({
    super.key,
    required this.planId,
    required this.sessionId,
  });
  final String planId;
  final String sessionId;
  @override
  State<StudyClassroomPage> createState() => _StudyClassroomPageState();
}

class _StudyClassroomPageState extends State<StudyClassroomPage> {
  StudySessionView? _session;
  StudyRoomContext? _context;
  ClassroomFilters? _filters;
  ClassroomReport? _report;
  final _capacity = TextEditingController();
  List<EmptyClassroomItem> _rooms = [];
  String? _building;
  String? _roomType;
  ApiException? _error;
  String? _pageError;
  bool _loading = true;
  bool _querying = false;
  int _generation = 0;
  RequestCancellation? _cancel;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _capacity.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _invalidate();
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
      _report = null;
      _rooms = [];
    });
    try {
      final detail = await StudyApi.fetchPlanDetail(widget.planId);
      final session = detail.sessions
          .where((s) => s.id == widget.sessionId)
          .firstOrNull;
      if (session == null) {
        throw const ApiException(code: 'STUDY_404_01', message: '学习时段不存在');
      }
      final ctx = await StudyApi.fetchClassroomContext(
        planId: widget.planId,
        sessionId: widget.sessionId,
      );
      final filters = await JwQueryApi.fetchClassroomFilters(
        semesterCode: ctx.semesterCode,
        campusId: ctx.campusId,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _session = session;
        _context = ctx;
        _filters = filters;
        _loading = false;
        _building = null;
        _roomType = null;
      });
      if (ctx.queryReady) await _query();
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _error = _asError(e);
        });
      }
    }
  }

  ApiException _asError(Object e) => e is ApiException
      ? e
      : const ApiException(code: 'ERROR', message: '教室查询失败，请重试');
  void _invalidate() {
    ++_generation;
    _cancel?.cancel();
    _querying = false;
  }

  void _changeFilters(VoidCallback change) {
    setState(() {
      _invalidate();
      change();
      _report = null;
      _rooms = [];
      _pageError = null;
    });
  }

  Future<void> _query({bool more = false}) async {
    if (_querying || _context?.queryReady != true) return;
    final capacity = _capacity.text.trim();
    final min = capacity.isEmpty ? null : int.tryParse(capacity);
    if (capacity.isNotEmpty && (min == null || min < 1 || min > 10000)) {
      setState(() => _pageError = '最小容量请输入 1–10000 之间的整数');
      return;
    }
    final page = more ? (_report?.page ?? 0) + 1 : 1;
    final gen = ++_generation;
    _cancel?.cancel();
    final cancel = RequestCancellation();
    _cancel = cancel;
    setState(() {
      _querying = true;
      _error = null;
      _pageError = null;
      if (!more) {
        _rooms = [];
        _report = null;
      }
    });
    try {
      final response = await StudyApi.fetchSessionClassrooms(
        planId: widget.planId,
        sessionId: widget.sessionId,
        buildingId: _building,
        roomType: _roomType,
        minCapacity: min,
        page: page,
        cancellation: cancel,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _context = response.context;
        _report = response.result;
        final seen = _rooms.map((r) => r.tempKey).toSet();
        _rooms = [
          ..._rooms,
          ...response.result.rooms.where((r) => seen.add(r.tempKey)),
        ];
        _querying = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _querying = false;
        if (more) {
          _pageError = _asError(e).message;
        } else {
          _error = _asError(e);
        }
      });
    }
  }

  Future<void> _editContext() async {
    if (_session == null || _filters == null) return;
    _invalidate();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ContextSheet(
        planId: widget.planId,
        session: _session!,
        filters: _filters!,
      ),
    );
    if (mounted && saved == true) await _load();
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
  Widget build(BuildContext context) {
    final ctx = _context;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('空教室 · 计划模式')),
      body: _loading
          ? const AppStatusPanel(title: '正在加载自习时段', loading: true)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (ctx != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _session?.title ?? '当前自习时段',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${ctx.date}  ${ctx.startTime}–${ctx.endTime}',
                            ),
                            const SizedBox(height: 8),
                            Text(
                              ctx.queryReady
                                  ? '${_filters?.semesterName ?? ctx.semesterCode} · ${_filters?.campus?.name ?? ctx.campusId} · 第${ctx.week}周 · 第${ctx.sections.join("、")}节'
                                  : '请确认学期、校区、教学周和节次',
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                key: const ValueKey(
                                  'study-classroom-edit-context',
                                ),
                                onPressed: _querying ? null : _editContext,
                                child: const Text('修改时段/校区'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (ctx?.queryReady == true && _filters != null) ...[
                    _dropdown(
                      '楼栋',
                      _building,
                      _filters!.buildings,
                      (v) => _changeFilters(() => _building = v),
                    ),
                    _dropdown(
                      '教室类型',
                      _roomType,
                      _filters!.roomTypes,
                      (v) => _changeFilters(() => _roomType = v),
                    ),
                    TextField(
                      controller: _capacity,
                      decoration: const InputDecoration(labelText: '最小容量'),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (_) => _changeFilters(() {}),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const ValueKey('study-classroom-query'),
                      onPressed: _querying ? null : () => _query(),
                      child: Text(_querying ? '正在查询…' : '查询空教室'),
                    ),
                  ],
                  if (_error != null)
                    AppStatusPanel(
                      title: _error!.message,
                      onRetry: _retry,
                      retryLabel: _error!.code == 'JW_401_02' ? '去教务认证' : '重试',
                    ),
                  if (_report != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      '找到 ${_report!.total} 间空教室',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '该时段无排课，实际开放情况以现场为准',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (_rooms.isEmpty)
                      const AppStatusPanel(title: '该时段暂无符合条件的空教室'),
                    for (final room in _rooms)
                      Card(
                        child: ListTile(
                          title: Text(room.roomName),
                          subtitle: Text('${room.campusName} · ${room.type}'),
                          trailing: Text('${room.capacity} 人'),
                        ),
                      ),
                    if (_report!.hasNextPage)
                      TextButton(
                        key: const ValueKey('study-classroom-more'),
                        onPressed: _querying ? null : () => _query(more: true),
                        child: Text(_querying ? '正在加载…' : '加载更多'),
                      ),
                  ],
                  if (_pageError != null)
                    Text(
                      _pageError!,
                      style: const TextStyle(color: AppColors.danger),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _dropdown(
    String label,
    String? value,
    List<JwOption> items,
    ValueChanged<String?> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem(value: '', child: Text('全部')),
        ...items.map(
          (o) => DropdownMenuItem(value: o.code, child: Text(o.name)),
        ),
      ],
      onChanged: (v) => onChanged(v == '' ? null : v),
    ),
  );
}

class _ContextSheet extends StatefulWidget {
  const _ContextSheet({
    required this.planId,
    required this.session,
    required this.filters,
  });
  final String planId;
  final StudySessionView session;
  final ClassroomFilters filters;
  @override
  State<_ContextSheet> createState() => _ContextSheetState();
}

class _ContextSheetState extends State<_ContextSheet> {
  late ClassroomFilters _filters;
  String? _semester;
  String? _campus;
  final _week = TextEditingController();
  final Set<int> _sections = {};
  bool _busy = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _filters = widget.filters;
    _semester = widget.session.classroomSemesterCode ?? _filters.semesterCode;
    _campus = widget.session.campusId ?? _filters.campus?.code;
    _week.text = widget.session.teachingWeek?.toString() ?? '';
    _sections.addAll(widget.session.sections);
  }

  @override
  void dispose() {
    _week.dispose();
    super.dispose();
  }

  Future<void> _change({String? semester, String? campus}) async {
    final gen = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = await JwQueryApi.fetchClassroomFilters(
        semesterCode: semester ?? _semester,
        campusId: campus ?? _campus,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _filters = f;
        _semester = f.semesterCode;
        _campus = f.campus?.code;
        _sections.removeWhere((n) => !f.sectionNumbers.contains(n));
        _busy = false;
      });
    } catch (e) {
      if (mounted && gen == _generation) {
        setState(() {
          _busy = false;
          _error = e is ApiException ? e.message : '筛选条件加载失败';
        });
      }
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final week = int.tryParse(_week.text);
    if (_semester == null ||
        _campus == null ||
        !_filters.availableSemesters.any((o) => o.code == _semester) ||
        !_filters.campuses.any((o) => o.code == _campus) ||
        !_sections.every(_filters.sectionNumbers.contains) ||
        week == null ||
        week < 1 ||
        week > 53 ||
        _sections.isEmpty ||
        !_filters.canQuery) {
      setState(() => _error = '请选择学校学期、校区、教学周（1–53）和节次');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = widget.session;
      await StudyApi.updateSession(
        planId: widget.planId,
        sessionId: s.id,
        expectedVersion: s.version,
        schedule: StudySessionDraft(
          title: s.title,
          date: s.date,
          startTime: s.startTime,
          endTime: s.endTime,
          classroomSemesterCode: _semester,
          campusId: _campus,
          teachingWeek: week,
          sections: encodeSectionParam(_sections),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.code == 'STUDY_409_02') {
        Navigator.of(
          context,
        ).pop(true); // Reload the latest session version before another edit.
      } else {
        setState(() {
          _busy = false;
          _error = e is ApiException ? e.message : '时段保存失败，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('确认时段与校区', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              '${widget.session.date}  ${widget.session.startTime}–${widget.session.endTime}',
            ),
            DropdownButtonFormField<String>(
              key: ValueKey('context-semester-$_semester'),
              initialValue:
                  _filters.availableSemesters.any((o) => o.code == _semester)
                  ? _semester
                  : null,
              decoration: const InputDecoration(labelText: '学期'),
              isExpanded: true,
              items: _filters.availableSemesters
                  .map(
                    (o) => DropdownMenuItem(value: o.code, child: Text(o.name)),
                  )
                  .toList(),
              onChanged: _busy ? null : (v) => _change(semester: v),
            ),
            DropdownButtonFormField<String>(
              key: ValueKey('context-campus-$_campus'),
              initialValue: _filters.campuses.any((o) => o.code == _campus)
                  ? _campus
                  : null,
              decoration: const InputDecoration(labelText: '校区'),
              isExpanded: true,
              items: _filters.campuses
                  .map(
                    (o) => DropdownMenuItem(value: o.code, child: Text(o.name)),
                  )
                  .toList(),
              onChanged: _busy ? null : (v) => _change(campus: v),
            ),
            TextField(
              key: const ValueKey('study-context-week'),
              controller: _week,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: '教学周'),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
            const SizedBox(height: 12),
            const Text('节次'),
            Wrap(
              spacing: 8,
              children: [
                for (final n in _filters.sectionNumbers)
                  FilterChip(
                    label: Text('第$n节'),
                    selected: _sections.contains(n),
                    onSelected: _busy
                        ? null
                        : (selected) => setState(() {
                            if (selected) {
                              _sections.add(n);
                            } else {
                              _sections.remove(n);
                            }
                          }),
                  ),
              ],
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('study-context-save'),
                onPressed: _busy ? null : _save,
                child: Text(_busy ? '正在保存…' : '保存并查询'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
