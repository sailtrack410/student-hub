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

class JwOption {
  final String code;
  final String name;

  const JwOption({required this.code, required this.name});

  factory JwOption.fromJson(Map<String, dynamic> json) {
    return JwOption(
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
    );
  }
}

class ExamFilters {
  final String? semesterCode;
  final String? semesterName;
  final List<JwOption> availableSemesters;
  final List<JwOption> availableRounds;
  final String source;
  final String? syncedAt;

  const ExamFilters({
    this.semesterCode,
    this.semesterName,
    this.availableSemesters = const [],
    this.availableRounds = const [],
    this.source = 'KINGOSOFT',
    this.syncedAt,
  });

  factory ExamFilters.fromJson(Map<String, dynamic> json) {
    List<JwOption> parseOptions(dynamic raw) {
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => JwOption.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.code.isNotEmpty)
            .toList();
      }
      return const [];
    }

    return ExamFilters(
      semesterCode: json['semesterCode']?.toString(),
      semesterName: json['semesterName']?.toString(),
      availableSemesters: parseOptions(json['availableSemesters']),
      availableRounds: parseOptions(json['availableRounds']),
      source: json['source']?.toString() ?? 'KINGOSOFT',
      syncedAt: json['syncedAt']?.toString(),
    );
  }
}

class ExamItem {
  final String? courseCode;
  final String courseName;
  final String? examDate;
  final String? examTime;
  final String? location;
  final String? seatNo;
  final String? examType;

  const ExamItem({
    this.courseCode,
    required this.courseName,
    this.examDate,
    this.examTime,
    this.location,
    this.seatNo,
    this.examType,
  });

  String get displayDate =>
      (examDate != null && examDate!.trim().isNotEmpty) ? examDate!.trim() : '—';
  String get displayTime =>
      (examTime != null && examTime!.trim().isNotEmpty) ? examTime!.trim() : '—';
  String get displayLocation =>
      (location != null && location!.trim().isNotEmpty) ? location!.trim() : '—';
  String get displaySeatNo =>
      (seatNo != null && seatNo!.trim().isNotEmpty) ? seatNo!.trim() : '—';
  String get displayExamType =>
      (examType != null && examType!.trim().isNotEmpty) ? examType!.trim() : '—';
  String get displayCourseCode =>
      (courseCode != null && courseCode!.trim().isNotEmpty)
          ? courseCode!.trim()
          : '—';

  factory ExamItem.fromJson(Map<String, dynamic> json) {
    return ExamItem(
      courseCode: json['courseCode']?.toString(),
      courseName: json['courseName']?.toString() ?? '',
      examDate: json['examDate']?.toString(),
      examTime: json['examTime']?.toString(),
      location: json['location']?.toString(),
      // 作为字符串展示，不转成数字，保留前导零
      seatNo: json['seatNo']?.toString(),
      examType: json['examType']?.toString(),
    );
  }
}

class ExamReport {
  final String? semesterCode;
  final String? semesterName;
  final String? round;
  final String? roundName;
  final bool isEmpty;
  final int totalCount;
  final List<ExamItem> exams;
  final String role;
  final String message;
  final String source;
  final String? syncedAt;

  const ExamReport({
    this.semesterCode,
    this.semesterName,
    this.round,
    this.roundName,
    this.isEmpty = true,
    this.totalCount = 0,
    this.exams = const [],
    this.role = 'STUDENT',
    this.message = '',
    this.source = 'KINGOSOFT',
    this.syncedAt,
  });

  factory ExamReport.fromJson(Map<String, dynamic> json) {
    final rawExams = json['exams'];
    final exams = rawExams is List
        ? rawExams
              .whereType<Map>()
              .map((e) => ExamItem.fromJson(Map<String, dynamic>.from(e)))
              .toList()
        : const <ExamItem>[];
    return ExamReport(
      semesterCode: json['semesterCode']?.toString(),
      semesterName: json['semesterName']?.toString(),
      round: json['round']?.toString(),
      roundName: json['roundName']?.toString(),
      isEmpty: json['isEmpty'] == true || exams.isEmpty,
      totalCount: _parseInt(json['totalCount'], exams.length),
      exams: exams,
      role: json['role']?.toString() ?? 'STUDENT',
      message: json['message']?.toString() ?? '',
      source: json['source']?.toString() ?? 'KINGOSOFT',
      syncedAt: json['syncedAt']?.toString(),
    );
  }
}

class ClassroomFilters {
  final String? semesterCode;
  final String? semesterName;
  final List<JwOption> availableSemesters;
  final JwOption? campus;
  final List<JwOption> campuses;
  final List<JwOption> buildings;
  final List<JwOption> roomTypes;
  final List<int> sectionNumbers;
  final String source;
  final String? syncedAt;

  const ClassroomFilters({
    this.semesterCode,
    this.semesterName,
    this.availableSemesters = const [],
    this.campus,
    this.campuses = const [],
    this.buildings = const [],
    this.roomTypes = const [],
    this.sectionNumbers = const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
    this.source = 'KINGOSOFT',
    this.syncedAt,
  });

  bool get canQuery =>
      semesterCode != null &&
      semesterCode!.isNotEmpty &&
      campus != null &&
      campus!.code.isNotEmpty;

  factory ClassroomFilters.fromJson(Map<String, dynamic> json) {
    List<JwOption> parseOptions(dynamic raw) {
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => JwOption.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.code.isNotEmpty)
            .toList();
      }
      return const [];
    }

    final rawCampus = json['campus'];
    final rawSections = json['sectionNumbers'];
    final sections = rawSections is List
        ? rawSections.map((e) => _parseInt(e)).where((n) => n >= 1 && n <= 12).toList()
        : const <int>[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];

    return ClassroomFilters(
      semesterCode: json['semesterCode']?.toString(),
      semesterName: json['semesterName']?.toString(),
      availableSemesters: parseOptions(json['availableSemesters']),
      campus: rawCampus is Map
          ? JwOption.fromJson(Map<String, dynamic>.from(rawCampus))
          : null,
      campuses: parseOptions(json['campuses']),
      buildings: parseOptions(json['buildings']),
      roomTypes: parseOptions(json['roomTypes']),
      sectionNumbers: sections.isEmpty
          ? const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
          : sections,
      source: json['source']?.toString() ?? 'KINGOSOFT',
      syncedAt: json['syncedAt']?.toString(),
    );
  }
}

class EmptyClassroomItem {
  final String roomName;
  final String campusName;
  final String type;
  final int capacity;
  final bool physicalRoom;

  const EmptyClassroomItem({
    required this.roomName,
    required this.campusName,
    required this.type,
    required this.capacity,
    this.physicalRoom = true,
  });

  /// 同一组筛选内可用“校区名 + 类型名 + 教室名”作为临时列表 key
  String get tempKey => '$campusName|$type|$roomName';

  factory EmptyClassroomItem.fromJson(Map<String, dynamic> json) {
    return EmptyClassroomItem(
      roomName: json['roomName']?.toString() ?? '',
      campusName: json['campusName']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      capacity: _parseInt(json['capacity']),
      physicalRoom: json['physicalRoom'] != false,
    );
  }
}

class ClassroomReport {
  final String semesterCode;
  final String semesterName;
  final JwOption campus;
  final JwOption? building;
  final int week;
  final int weekday;
  final List<int> sections;
  final bool allDayFree;
  final int upstreamTotal;
  final int excludedNonClassrooms;
  final int total;
  final int page;
  final int pageSize;
  final List<EmptyClassroomItem> rooms;
  final String source;
  final String? syncedAt;

  const ClassroomReport({
    required this.semesterCode,
    required this.semesterName,
    required this.campus,
    this.building,
    required this.week,
    required this.weekday,
    this.sections = const [],
    this.allDayFree = false,
    this.upstreamTotal = 0,
    this.excludedNonClassrooms = 0,
    this.total = 0,
    this.page = 1,
    this.pageSize = 20,
    this.rooms = const [],
    this.source = 'KINGOSOFT',
    this.syncedAt,
  });

  bool get hasNextPage => page * pageSize < total;

  factory ClassroomReport.fromJson(Map<String, dynamic> json) {
    final rawCampus = json['campus'];
    final rawBuilding = json['building'];
    final rawSections = json['sections'];
    final rawRooms = json['rooms'];
    final rooms = rawRooms is List
        ? rawRooms
              .whereType<Map>()
              .map(
                (e) =>
                    EmptyClassroomItem.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList()
        : const <EmptyClassroomItem>[];
    final sections = rawSections is List
        ? rawSections.map((e) => _parseInt(e)).where((n) => n >= 1 && n <= 12).toList()
        : const <int>[];

    return ClassroomReport(
      semesterCode: json['semesterCode']?.toString() ?? '',
      semesterName: json['semesterName']?.toString() ?? '',
      campus: rawCampus is Map
          ? JwOption.fromJson(Map<String, dynamic>.from(rawCampus))
          : const JwOption(code: '', name: ''),
      building: rawBuilding is Map
          ? JwOption.fromJson(Map<String, dynamic>.from(rawBuilding))
          : null,
      week: _parseInt(json['week'], 1),
      weekday: _parseInt(json['weekday'], 1),
      sections: sections,
      allDayFree: json['allDayFree'] == true,
      upstreamTotal: _parseInt(json['upstreamTotal']),
      excludedNonClassrooms: _parseInt(json['excludedNonClassrooms']),
      total: _parseInt(json['total'], rooms.length),
      page: _parseInt(json['page'], 1),
      pageSize: _parseInt(json['pageSize'], 20),
      rooms: rooms,
      source: json['source']?.toString() ?? 'KINGOSOFT',
      syncedAt: json['syncedAt']?.toString(),
    );
  }
}

/// 将小节数组编码为紧凑请求字符串，例如 [1,2,5,6] -> "1-2,5-6"
String encodeSectionParam(Iterable<int> sections) {
  final sorted = sections.where((n) => n >= 1 && n <= 12).toSet().toList()
    ..sort();
  if (sorted.isEmpty) return '';
  final parts = <String>[];
  var start = sorted.first;
  var prev = start;
  for (var i = 1; i < sorted.length; i++) {
    final cur = sorted[i];
    if (cur == prev + 1) {
      prev = cur;
    } else {
      parts.add(start == prev ? '$start' : '$start-$prev');
      start = cur;
      prev = cur;
    }
  }
  parts.add(start == prev ? '$start' : '$start-$prev');
  return parts.join(',');
}

/// 将小节数组格式化为用户易读文本，例如 "第1—2节" 或 "全部节次 (1—12节)"
String formatSectionSummary(List<int> sections, {bool allDayFree = false}) {
  if (allDayFree || sections.length >= 12) {
    return '全部节次 (1—12节)';
  }
  if (sections.isEmpty) return '未选节次';
  final encoded = encodeSectionParam(sections).replaceAll('-', '—');
  return '第$encoded节';
}

String formatWeekdayLabel(int weekday) {
  return switch (weekday) {
    1 => '周一',
    2 => '周二',
    3 => '周三',
    4 => '周四',
    5 => '周五',
    6 => '周六',
    7 => '周日',
    _ => '周$weekday',
  };
}

/// 将 ISO 8601 UTC 字符串转换为客户端本地时间展示
String formatJwSyncedAt(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '—';
  final parsed = DateTime.tryParse(iso.trim());
  if (parsed == null) return iso;
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.month}月${local.day}日 ${two(local.hour)}:${two(local.minute)}';
}
