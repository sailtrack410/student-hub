import 'jw_query_models.dart';

int _parseInt(dynamic value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  if (value != null) {
    final parsed = int.tryParse(value.toString().trim());
    if (parsed != null) return parsed;
    final parsedDouble = double.tryParse(value.toString().trim());
    if (parsedDouble != null) return parsedDouble.toInt();
  }
  return fallback;
}

int? _parseIntOrNull(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toInt();
  final s = value.toString().trim();
  if (s.isEmpty) return null;
  return int.tryParse(s) ?? double.tryParse(s)?.toInt();
}

double? _parseDoubleOrNull(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  final s = value.toString().trim();
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

/// 兼容 `HH:mm` 与 `HH:mm:00`；若收到非零秒（如 `14:10:15`），保留原值不截断掩盖异常。
String normalizeStudyTime(String? raw) {
  if (raw == null) return '';
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final match = RegExp(r'^(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?$')
      .firstMatch(trimmed);
  if (match == null) return trimmed;
  final hh = match.group(1)!;
  final mm = match.group(2)!;
  final ss = match.group(3);
  final nanos = match.group(4);
  if ((ss == null || ss == '00') &&
      (nanos == null || RegExp(r'^0+$').hasMatch(nanos))) {
    return '$hh:$mm';
  }
  return trimmed;
}

class StudyPage<T> {
  final int page;
  final int pageSize;
  final int total;
  final List<T> items;

  const StudyPage({
    this.page = 1,
    this.pageSize = 20,
    this.total = 0,
    this.items = const [],
  });

  bool get hasNextPage => page * pageSize < total;

  factory StudyPage.fromJson(
    Map<String, dynamic>? json,
    T Function(Map<String, dynamic>) itemParser,
  ) {
    if (json == null) return const StudyPage();
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map((e) => itemParser(Map<String, dynamic>.from(e)))
              .toList()
        : <T>[];
    return StudyPage<T>(
      page: _parseInt(json['page'], 1),
      pageSize: _parseInt(json['pageSize'], 20),
      total: _parseInt(json['total'], items.length),
      items: items,
    );
  }
}

class StudyExamView {
  final String id;
  final String? semesterCode;
  final String? semesterName;
  final String? round;
  final String? roundName;
  final String? courseCode;
  final String courseName;
  final String? examDate;
  final String? examTime;
  final String? location;
  final String? seatNo;
  final String? examType;
  final String? startsAt;
  final String? endsAt;

  /// UPCOMING / IN_PROGRESS / ENDED / UNKNOWN
  final String timeStatus;

  /// AVAILABLE / SOURCE_MISSING
  final String sourceState;
  final String? syncedAt;
  final String? planId;

  const StudyExamView({
    required this.id,
    this.semesterCode,
    this.semesterName,
    this.round,
    this.roundName,
    this.courseCode,
    required this.courseName,
    this.examDate,
    this.examTime,
    this.location,
    this.seatNo,
    this.examType,
    this.startsAt,
    this.endsAt,
    this.timeStatus = 'UNKNOWN',
    this.sourceState = 'AVAILABLE',
    this.syncedAt,
    this.planId,
  });

  bool get isSourceAvailable => sourceState == 'AVAILABLE';
  bool get isSourceMissing => sourceState == 'SOURCE_MISSING';
  bool get hasPlan => planId != null && planId!.trim().isNotEmpty;
  bool get canCreatePlan =>
      !hasPlan && isSourceAvailable && timeStatus != 'ENDED';

  String get displayDate => (examDate != null && examDate!.trim().isNotEmpty)
      ? examDate!.trim()
      : '—';
  String get displayTime => (examTime != null && examTime!.trim().isNotEmpty)
      ? examTime!.trim()
      : '—';
  String get displayLocation =>
      (location != null && location!.trim().isNotEmpty)
      ? location!.trim()
      : '—';
  String get displaySeatNo =>
      (seatNo != null && seatNo!.trim().isNotEmpty) ? seatNo!.trim() : '—';
  String get displayExamType =>
      (examType != null && examType!.trim().isNotEmpty)
      ? examType!.trim()
      : '—';
  String get displayCourseCode =>
      (courseCode != null && courseCode!.trim().isNotEmpty)
      ? courseCode!.trim()
      : '—';

  String get timeStatusLabel => switch (timeStatus) {
    'UPCOMING' => '未开始',
    'IN_PROGRESS' => '考试中',
    'ENDED' => '已结束',
    _ => '时间待定',
  };

  /// 根据标准化的 startsAt/endsAt 计算倒计时或状态提示；UNKNOWN 只返回时间待定
  String countdownOrStatusText({DateTime? now}) {
    final current = (now ?? DateTime.now()).toUtc();
    if (timeStatus == 'ENDED') return '已结束';
    if (timeStatus == 'IN_PROGRESS') return '正在考试';
    if (timeStatus == 'UPCOMING' && startsAt != null) {
      final start = DateTime.tryParse(startsAt!);
      if (start != null) {
        final diff = start.toUtc().difference(current);
        if (diff.isNegative) return '即将开始';
        if (diff.inDays >= 1) {
          final hours = diff.inHours % 24;
          return hours > 0
              ? '距开考 ${diff.inDays} 天 $hours 小时'
              : '距开考 ${diff.inDays} 天';
        }
        if (diff.inHours >= 1) {
          final mins = diff.inMinutes % 60;
          return '距开考 ${diff.inHours} 小时 $mins 分';
        }
        return '距开考 ${diff.inMinutes <= 1 ? 1 : diff.inMinutes} 分钟';
      }
    }
    return '时间待定';
  }

  factory StudyExamView.fromJson(Map<String, dynamic> json) {
    final rawPlanId = json['planId']?.toString().trim();
    return StudyExamView(
      id: json['id']?.toString() ?? '',
      semesterCode: json['semesterCode']?.toString(),
      semesterName: json['semesterName']?.toString(),
      round: json['round']?.toString(),
      roundName: json['roundName']?.toString(),
      courseCode: json['courseCode']?.toString(),
      courseName: json['courseName']?.toString() ?? '',
      examDate: json['examDate']?.toString(),
      examTime: json['examTime']?.toString(),
      location: json['location']?.toString(),
      seatNo: json['seatNo']?.toString(),
      examType: json['examType']?.toString(),
      startsAt: json['startsAt']?.toString(),
      endsAt: json['endsAt']?.toString(),
      timeStatus: json['timeStatus']?.toString() ?? 'UNKNOWN',
      sourceState: json['sourceState']?.toString() ?? 'AVAILABLE',
      syncedAt: json['syncedAt']?.toString(),
      planId: (rawPlanId != null && rawPlanId.isNotEmpty) ? rawPlanId : null,
    );
  }
}

class StudyExamList {
  final String? semesterCode;
  final String? semesterName;
  final String? round;
  final String? roundName;
  final String message;
  final String? syncedAt;
  final List<StudyExamView> exams;

  const StudyExamList({
    this.semesterCode,
    this.semesterName,
    this.round,
    this.roundName,
    this.message = '',
    this.syncedAt,
    this.exams = const [],
  });

  bool get isEmpty => exams.isEmpty;
  int get totalCount => exams.length;

  factory StudyExamList.fromJson(Map<String, dynamic> json) {
    final rawExams = json['exams'];
    final exams = rawExams is List
        ? rawExams
              .whereType<Map>()
              .map((e) => StudyExamView.fromJson(Map<String, dynamic>.from(e)))
              .toList()
        : const <StudyExamView>[];
    return StudyExamList(
      semesterCode: json['semesterCode']?.toString(),
      semesterName: json['semesterName']?.toString(),
      round: json['round']?.toString(),
      roundName: json['roundName']?.toString(),
      message: json['message']?.toString() ?? '',
      syncedAt: json['syncedAt']?.toString(),
      exams: exams,
    );
  }
}

class StudyPlanView {
  final String id;
  final String title;
  final double? targetScore;
  final String? note;

  /// ACTIVE / COMPLETED / CANCELLED
  final String state;
  final int version;
  final StudyExamView exam;
  final int sessionCount;
  final int completedSessionCount;
  final int cancelledSessionCount;
  final int completionPercent;
  final int actualMinutes;

  /// NOT_DUE / PENDING / COMPLETED / UNKNOWN / NEEDS_CONFIRMATION / DISABLED
  final String reviewStatus;
  final String? createdAt;
  final String? updatedAt;

  const StudyPlanView({
    required this.id,
    required this.title,
    this.targetScore,
    this.note,
    this.state = 'ACTIVE',
    this.version = 0,
    required this.exam,
    this.sessionCount = 0,
    this.completedSessionCount = 0,
    this.cancelledSessionCount = 0,
    this.completionPercent = 0,
    this.actualMinutes = 0,
    this.reviewStatus = 'NOT_DUE',
    this.createdAt,
    this.updatedAt,
  });

  bool get isActive => state == 'ACTIVE';
  bool get isCompleted => state == 'COMPLETED';
  bool get isCancelled => state == 'CANCELLED';

  int get plannedSessionCount =>
      (sessionCount - completedSessionCount - cancelledSessionCount).clamp(
        0,
        sessionCount,
      );

  String get stateLabel => switch (state) {
    'ACTIVE' => '进行中',
    'COMPLETED' => '已完成',
    'CANCELLED' => '已取消',
    _ => state,
  };

  String get reviewStatusLabel => switch (reviewStatus) {
    'NOT_DUE' => '考试结束后可复盘',
    'PENDING' => '待填写考后复盘',
    'COMPLETED' => '已复盘',
    'UNKNOWN' => '考试时间待定（考后可确认复盘）',
    'NEEDS_CONFIRMATION' => '考试安排需确认（考后可确认复盘）',
    'DISABLED' => '已取消计划',
    _ => reviewStatus,
  };

  String get formattedTargetScore {
    final s = targetScore;
    if (s == null) return '未设置';
    return s == s.roundToDouble()
        ? '${s.toInt()} 分'
        : '${s.toStringAsFixed(2).replaceFirst(RegExp(r"0$"), "")} 分';
  }

  factory StudyPlanView.fromJson(Map<String, dynamic> json) {
    final rawExam = json['exam'];
    return StudyPlanView(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      targetScore: _parseDoubleOrNull(json['targetScore']),
      note: json['note']?.toString(),
      state: json['state']?.toString() ?? 'ACTIVE',
      version: _parseInt(json['version']),
      exam: rawExam is Map
          ? StudyExamView.fromJson(Map<String, dynamic>.from(rawExam))
          : const StudyExamView(id: '', courseName: ''),
      sessionCount: _parseInt(json['sessionCount']),
      completedSessionCount: _parseInt(json['completedSessionCount']),
      cancelledSessionCount: _parseInt(json['cancelledSessionCount']),
      completionPercent: _parseInt(json['completionPercent']),
      actualMinutes: _parseInt(json['actualMinutes']),
      reviewStatus: json['reviewStatus']?.toString() ?? 'NOT_DUE',
      createdAt: json['createdAt']?.toString(),
      updatedAt: json['updatedAt']?.toString(),
    );
  }
}

class StudySessionView {
  final String id;
  final String planId;
  final String title;
  final String date; // YYYY-MM-DD
  final String startTime; // normalized HH:mm
  final String endTime; // normalized HH:mm
  final String? campusId;
  final String? classroomSemesterCode;
  final int? teachingWeek;
  final List<int> sections;

  /// PLANNED / COMPLETED / CANCELLED
  final String state;
  final int? actualMinutes;
  final int version;
  final String? completedAt;
  final String? createdAt;
  final String? updatedAt;

  const StudySessionView({
    required this.id,
    required this.planId,
    required this.title,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.campusId,
    this.classroomSemesterCode,
    this.teachingWeek,
    this.sections = const [],
    this.state = 'PLANNED',
    this.actualMinutes,
    this.version = 0,
    this.completedAt,
    this.createdAt,
    this.updatedAt,
  });

  bool get isPlanned => state == 'PLANNED';
  bool get isCompleted => state == 'COMPLETED';
  bool get isCancelled => state == 'CANCELLED';

  String get stateLabel => switch (state) {
    'PLANNED' => '待执行',
    'COMPLETED' => '已完成',
    'CANCELLED' => '已取消',
    _ => state,
  };

  factory StudySessionView.fromJson(Map<String, dynamic> json) {
    final rawSections = json['sections'];
    final sections = rawSections is List
        ? rawSections
              .map((e) => _parseInt(e))
              .where((n) => n >= 1 && n <= 12)
              .toList()
        : const <int>[];
    return StudySessionView(
      id: json['id']?.toString() ?? '',
      planId: json['planId']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      date: json['date']?.toString() ?? '',
      startTime: normalizeStudyTime(json['startTime']?.toString()),
      endTime: normalizeStudyTime(json['endTime']?.toString()),
      campusId: json['campusId']?.toString(),
      classroomSemesterCode: json['classroomSemesterCode']?.toString(),
      teachingWeek: _parseIntOrNull(json['teachingWeek']),
      sections: sections,
      state: json['state']?.toString() ?? 'PLANNED',
      actualMinutes: _parseIntOrNull(json['actualMinutes']),
      version: _parseInt(json['version']),
      completedAt: json['completedAt']?.toString(),
      createdAt: json['createdAt']?.toString(),
      updatedAt: json['updatedAt']?.toString(),
    );
  }
}

class StudyReviewView {
  final String planId;
  final String summary;
  final String? strengths;
  final String weaknesses;
  final String nextActions;
  final int? selfRating;

  /// SCHOOL_TIME / USER_CONFIRMED
  final String endEvidence;
  final int version;
  final String? createdAt;
  final String? updatedAt;

  const StudyReviewView({
    required this.planId,
    required this.summary,
    this.strengths,
    required this.weaknesses,
    required this.nextActions,
    this.selfRating,
    this.endEvidence = 'SCHOOL_TIME',
    this.version = 1,
    this.createdAt,
    this.updatedAt,
  });

  factory StudyReviewView.fromJson(Map<String, dynamic> json) {
    return StudyReviewView(
      planId: json['planId']?.toString() ?? '',
      summary: json['summary']?.toString() ?? '',
      strengths: json['strengths']?.toString(),
      weaknesses: json['weaknesses']?.toString() ?? '',
      nextActions: json['nextActions']?.toString() ?? '',
      selfRating: _parseIntOrNull(json['selfRating']),
      endEvidence: json['endEvidence']?.toString() ?? 'SCHOOL_TIME',
      version: _parseInt(json['version'], 1),
      createdAt: json['createdAt']?.toString(),
      updatedAt: json['updatedAt']?.toString(),
    );
  }
}

class StudyPlanDetail {
  final StudyPlanView plan;
  final List<StudySessionView> sessions;
  final StudyReviewView? review;

  const StudyPlanDetail({
    required this.plan,
    this.sessions = const [],
    this.review,
  });

  factory StudyPlanDetail.fromJson(Map<String, dynamic> json) {
    final rawPlan = json['plan'];
    final rawSessions = json['sessions'];
    final rawReview = json['review'];
    return StudyPlanDetail(
      plan: rawPlan is Map
          ? StudyPlanView.fromJson(Map<String, dynamic>.from(rawPlan))
          : const StudyPlanView(
              id: '',
              title: '',
              exam: StudyExamView(id: '', courseName: ''),
            ),
      sessions: rawSessions is List
          ? rawSessions
                .whereType<Map>()
                .map(
                  (e) =>
                      StudySessionView.fromJson(Map<String, dynamic>.from(e)),
                )
                .toList()
          : const <StudySessionView>[],
      review: rawReview is Map
          ? StudyReviewView.fromJson(Map<String, dynamic>.from(rawReview))
          : null,
    );
  }
}

class StudyRoomContext {
  final String planId;
  final String sessionId;
  final String date;
  final String startTime;
  final String endTime;
  final String? semesterCode;
  final String? campusId;
  final int? week;
  final int weekday;
  final List<int> sections;
  final bool queryReady;
  final List<String> requiredFields;
  final String mappingSource;

  const StudyRoomContext({
    required this.planId,
    required this.sessionId,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.semesterCode,
    this.campusId,
    this.week,
    this.weekday = 1,
    this.sections = const [],
    this.queryReady = false,
    this.requiredFields = const [],
    this.mappingSource = 'USER_CONFIRMED',
  });

  factory StudyRoomContext.fromJson(Map<String, dynamic> json) {
    final rawSections = json['sections'];
    final rawRequired = json['requiredFields'];
    return StudyRoomContext(
      planId: json['planId']?.toString() ?? '',
      sessionId: json['sessionId']?.toString() ?? '',
      date: json['date']?.toString() ?? '',
      startTime: normalizeStudyTime(json['startTime']?.toString()),
      endTime: normalizeStudyTime(json['endTime']?.toString()),
      semesterCode: json['semesterCode']?.toString(),
      campusId: json['campusId']?.toString(),
      week: _parseIntOrNull(json['week']),
      weekday: _parseInt(json['weekday'], 1),
      sections: rawSections is List
          ? rawSections
                .map((e) => _parseInt(e))
                .where((n) => n >= 1 && n <= 12)
                .toList()
          : const <int>[],
      queryReady: json['queryReady'] == true,
      requiredFields: rawRequired is List
          ? rawRequired.map((e) => e.toString()).toList()
          : const <String>[],
      mappingSource: json['mappingSource']?.toString() ?? 'USER_CONFIRMED',
    );
  }
}

class StudySessionRooms {
  final StudyRoomContext context;
  final ClassroomReport result;

  const StudySessionRooms({required this.context, required this.result});

  factory StudySessionRooms.fromJson(Map<String, dynamic> json) {
    final rawContext = json['context'];
    final rawResult = json['result'];
    return StudySessionRooms(
      context: rawContext is Map
          ? StudyRoomContext.fromJson(Map<String, dynamic>.from(rawContext))
          : const StudyRoomContext(
              planId: '',
              sessionId: '',
              date: '',
              startTime: '',
              endTime: '',
            ),
      result: rawResult is Map
          ? ClassroomReport.fromJson(Map<String, dynamic>.from(rawResult))
          : const ClassroomReport(
              semesterCode: '',
              semesterName: '',
              campus: JwOption(code: '', name: ''),
              week: 1,
              weekday: 1,
            ),
    );
  }
}

class StudyTodoItem {
  /// session:时段ID 或 review:计划ID
  final String id;

  /// STUDY_SESSION / EXAM_REVIEW
  final String type;
  final String planId;
  final String? sessionId;
  final String title;
  final String? dueAt;

  /// PENDING / OVERDUE
  final String state;

  /// STUDY_SESSION / STUDY_REVIEW
  final String target;

  const StudyTodoItem({
    required this.id,
    required this.type,
    required this.planId,
    this.sessionId,
    required this.title,
    this.dueAt,
    this.state = 'PENDING',
    this.target = 'STUDY_SESSION',
  });

  bool get isOverdue => state == 'OVERDUE';
  bool get isReview => type == 'EXAM_REVIEW' || target == 'STUDY_REVIEW';

  String get stateLabel => isOverdue ? '已逾期' : (isReview ? '待复盘' : '待执行');

  factory StudyTodoItem.fromJson(Map<String, dynamic> json) {
    final rawSessionId = json['sessionId']?.toString().trim();
    return StudyTodoItem(
      id: json['id']?.toString() ?? '',
      type: json['type']?.toString() ?? 'STUDY_SESSION',
      planId: json['planId']?.toString() ?? '',
      sessionId: (rawSessionId != null && rawSessionId.isNotEmpty)
          ? rawSessionId
          : null,
      title: json['title']?.toString() ?? '',
      dueAt: json['dueAt']?.toString(),
      state: json['state']?.toString() ?? 'PENDING',
      target: json['target']?.toString() ?? 'STUDY_SESSION',
    );
  }
}

class StudySessionDraft {
  final String title;
  final String date; // YYYY-MM-DD
  final String startTime; // HH:mm
  final String endTime; // HH:mm
  final String? campusId;
  final String? classroomSemesterCode;
  final int? teachingWeek;
  final String? sections;

  const StudySessionDraft({
    required this.title,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.campusId,
    this.classroomSemesterCode,
    this.teachingWeek,
    this.sections,
  });

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'title': title.trim(),
      'date': date.trim(),
      'startTime': normalizeStudyTime(startTime),
      'endTime': normalizeStudyTime(endTime),
      if (campusId != null && campusId!.trim().isNotEmpty)
        'campusId': campusId!.trim(),
      if (classroomSemesterCode != null &&
          classroomSemesterCode!.trim().isNotEmpty)
        'classroomSemesterCode': classroomSemesterCode!.trim(),
      if (teachingWeek != null) 'teachingWeek': teachingWeek,
      if (sections != null && sections!.trim().isNotEmpty)
        'sections': sections!.trim(),
    };
  }
}
