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

double? _parseDoubleOrNull(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim());
}

class PdmDataEnvelope<T> {
  final String source;
  final String? syncedAt;
  final T content;

  const PdmDataEnvelope({
    this.source = 'PDM',
    this.syncedAt,
    required this.content,
  });

  factory PdmDataEnvelope.fromJson(
    Map<String, dynamic> json,
    T Function(dynamic raw) parseContent,
  ) {
    return PdmDataEnvelope<T>(
      source: json['source']?.toString() ?? 'PDM',
      syncedAt: json['syncedAt']?.toString(),
      content: parseContent(json['content']),
    );
  }
}

class PdmProfile {
  final String pdmUserId;
  final String studentNo;
  final String? name;
  final String? className;
  final String? gradeNo;
  final String? academicYear;
  final String? academicYearName;
  final String? term;
  final bool graduated;

  const PdmProfile({
    required this.pdmUserId,
    required this.studentNo,
    this.name,
    this.className,
    this.gradeNo,
    this.academicYear,
    this.academicYearName,
    this.term,
    this.graduated = false,
  });

  factory PdmProfile.fromJson(Map<String, dynamic> json) {
    return PdmProfile(
      pdmUserId: json['pdmUserId']?.toString() ?? '',
      studentNo: json['studentNo']?.toString() ?? '',
      name: json['name']?.toString(),
      className: json['className']?.toString(),
      gradeNo: json['gradeNo']?.toString(),
      academicYear: json['academicYear']?.toString(),
      academicYearName: json['academicYearName']?.toString(),
      term: json['term']?.toString(),
      graduated: json['graduated'] == true,
    );
  }

  String get displayLabel {
    final parts = <String>[
      if (name != null && name!.trim().isNotEmpty) name!.trim(),
      if (studentNo.trim().isNotEmpty) studentNo.trim(),
      if (className != null && className!.trim().isNotEmpty) className!.trim(),
    ];
    return parts.isEmpty ? pdmUserId : parts.join(' · ');
  }

  /// 优先直接展示学校返回的 academicYearName；如已包含“学期”不再重复拼接
  String get termDisplayText {
    final rawName = academicYearName?.trim() ?? '';
    if (rawName.isNotEmpty) {
      if (rawName.contains('学期')) return rawName;
      final t = term?.trim() ?? '';
      if (t.isEmpty) return rawName;
      return '$rawName · ${_termCodeLabel(t)}';
    }
    final y = academicYear?.trim() ?? '';
    final t = term?.trim() ?? '';
    if (y.isEmpty && t.isEmpty) return '当前学期';
    if (t.isEmpty) return '$y学年';
    return '$y学年 ${_termCodeLabel(t)}';
  }

  static String _termCodeLabel(String code) {
    return switch (code) {
      '1' => '第一学期',
      '2' => '第二学期',
      '3' => '第三学期',
      _ => '第$code学期',
    };
  }
}

/// 优先使用学校返回的 `label`；无 `label` 时回退到学年名称，不猜测或颠倒学期编码
String formatPdmTermOptionLabel(Map<String, dynamic> opt) {
  final label = opt['label']?.toString().trim() ?? '';
  if (label.isNotEmpty) return label;
  final yearName = opt['academicYearName']?.toString().trim() ?? '';
  if (yearName.isNotEmpty) return yearName;
  final y = opt['academicYear']?.toString().trim() ?? '';
  final t = (opt['termType'] ?? opt['term'])?.toString().trim() ?? '';
  if (y.isEmpty && t.isEmpty) return '当前学期';
  if (t.isEmpty) return '$y学年';
  final termLabel = switch (t) {
    '1' => '第一学期',
    '2' => '第二学期',
    '3' => '第三学期',
    _ => '学期($t)',
  };
  return y.isEmpty ? termLabel : '$y学年$termLabel';
}

class PdmConnection {
  /// DISCONNECTED / CONNECTED / REAUTH_REQUIRED / UNAVAILABLE
  final String status;
  final String source;
  final PdmProfile? account;
  final bool identityVerified;
  final String? connectedAt;
  final String? lastValidatedAt;
  final String? lastSyncedAt;
  final String? expiresAt;

  const PdmConnection({
    this.status = 'DISCONNECTED',
    this.source = 'PDM',
    this.account,
    this.identityVerified = false,
    this.connectedAt,
    this.lastValidatedAt,
    this.lastSyncedAt,
    this.expiresAt,
  });

  bool get isConnected => status == 'CONNECTED';
  bool get isDisconnected => status == 'DISCONNECTED';
  bool get isReauthRequired => status == 'REAUTH_REQUIRED';
  bool get isUnavailable => status == 'UNAVAILABLE';

  String get statusLabel => switch (status) {
    'CONNECTED' => '已连接',
    'REAUTH_REQUIRED' => '需重新导入',
    'UNAVAILABLE' => '服务暂不可用',
    _ => '未连接',
  };

  factory PdmConnection.fromJson(Map<String, dynamic> json) {
    final rawAccount = json['account'];
    return PdmConnection(
      status: json['status']?.toString() ?? 'DISCONNECTED',
      source: json['source']?.toString() ?? 'PDM',
      account: rawAccount is Map
          ? PdmProfile.fromJson(Map<String, dynamic>.from(rawAccount))
          : null,
      identityVerified: json['identityVerified'] == true,
      connectedAt: json['connectedAt']?.toString(),
      lastValidatedAt: json['lastValidatedAt']?.toString(),
      lastSyncedAt: json['lastSyncedAt']?.toString(),
      expiresAt: json['expiresAt']?.toString(),
    );
  }
}

class PdmAction {
  /// PDM_TERM_GOAL / PDM_RECORDS / PDM_MENTOR / PDM_HOME / PDM_NOTIFICATION
  final String target;
  final Map<String, String> parameters;

  const PdmAction({
    this.target = 'PDM_HOME',
    this.parameters = const {},
  });

  factory PdmAction.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PdmAction();
    final rawParams = json['parameters'];
    final params = <String, String>{};
    if (rawParams is Map) {
      rawParams.forEach((k, v) {
        if (k != null && v != null) {
          params[k.toString()] = v.toString();
        }
      });
    }
    return PdmAction(
      target: json['target']?.toString() ?? 'PDM_HOME',
      parameters: params,
    );
  }
}

class PdmTask {
  final String id;
  final String? upstreamId;
  final String title;
  final String? description;
  final String? type;
  final String? businessId;
  final String status; // PENDING / COMPLETED
  final String? priority;
  final String? dueDate;
  final String? createdAt;
  final PdmAction action;

  const PdmTask({
    required this.id,
    this.upstreamId,
    required this.title,
    this.description,
    this.type,
    this.businessId,
    this.status = 'PENDING',
    this.priority,
    this.dueDate,
    this.createdAt,
    this.action = const PdmAction(),
  });

  bool get isCompleted => status == 'COMPLETED';

  /// 没有截止日期就显示“待处理”，不能自行标为“今日截止”
  String get dueLabel {
    if (isCompleted) return '已完成';
    final due = dueDate?.trim() ?? '';
    return due.isEmpty ? '待处理' : '截止：$due';
  }

  factory PdmTask.fromJson(Map<String, dynamic> json) {
    final rawAction = json['action'];
    return PdmTask(
      id: json['id']?.toString() ?? '',
      upstreamId: json['upstreamId']?.toString(),
      title: stripPdmHtmlToPlain(json['title']?.toString()),
      description: json['description']?.toString(),
      type: json['type']?.toString(),
      businessId: json['businessId']?.toString(),
      status: json['status']?.toString() ?? 'PENDING',
      priority: json['priority']?.toString(),
      dueDate: json['dueDate']?.toString(),
      createdAt: json['createdAt']?.toString(),
      action: rawAction is Map
          ? PdmAction.fromJson(Map<String, dynamic>.from(rawAction))
          : const PdmAction(),
    );
  }
}

class PdmTasks {
  final int pendingCount;
  final int completedCount;
  final List<PdmTask> items;

  const PdmTasks({
    this.pendingCount = 0,
    this.completedCount = 0,
    this.items = const [],
  });

  factory PdmTasks.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PdmTasks();
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map((e) => PdmTask.fromJson(Map<String, dynamic>.from(e)))
              .where((e) => e.id.isNotEmpty)
              .toList()
        : const <PdmTask>[];
    return PdmTasks(
      pendingCount: _parseInt(json['pendingCount']),
      completedCount: _parseInt(json['completedCount']),
      items: items,
    );
  }
}

class PdmCleanHtmlContent {
  final String plainText;
  final String summary;
  final List<PdmExtractedLink> links;

  const PdmCleanHtmlContent({
    required this.plainText,
    required this.summary,
    this.links = const [],
  });
}

class PdmExtractedLink {
  final String label;
  final String url;

  const PdmExtractedLink({required this.label, required this.url});
}

/// 将上游可能包含 `<p>`、`<br>`、`<a>`、`<img>`、`&nbsp;` 的 HTML 清洗为安全纯文本并提取安全链接
PdmCleanHtmlContent parsePdmNoticeHtml(String? rawHtml) {
  if (rawHtml == null || rawHtml.trim().isEmpty) {
    return const PdmCleanHtmlContent(plainText: '', summary: '');
  }

  final links = <PdmExtractedLink>[];
  final seenUrls = <String>{};

  // 提取 <a href="...">label</a>
  final anchorRegex = RegExp(
    r'<a\b[^>]*?\bhref\s*=\s*["\x27]([^"\x27]+)["\x27][^>]*>(.*?)</a>',
    caseSensitive: false,
    dotAll: true,
  );
  for (final match in anchorRegex.allMatches(rawHtml)) {
    final href = _decodeHtmlEntities(match.group(1)?.trim() ?? '');
    final inner = stripPdmHtmlToPlain(match.group(2) ?? '');
    if (_isSafeDisplayUrl(href) && seenUrls.add(href)) {
      links.add(
        PdmExtractedLink(
          label: inner.isNotEmpty ? inner : href,
          url: href,
        ),
      );
    }
  }

  // 提取纯文本中的 https://... 链接
  final plain = stripPdmHtmlToPlain(rawHtml);
  final urlRegex = RegExp(r'https?://[^\s<>"\x27）)】]+', caseSensitive: false);
  for (final match in urlRegex.allMatches(plain)) {
    final url = match.group(0)?.trim() ?? '';
    if (_isSafeDisplayUrl(url) && seenUrls.add(url)) {
      links.add(PdmExtractedLink(label: url, url: url));
    }
  }

  final singleLine = plain
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .join(' ');
  return PdmCleanHtmlContent(
    plainText: plain,
    summary: singleLine,
    links: links,
  );
}

bool _isSafeDisplayUrl(String url) {
  if (url.isEmpty) return false;
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return false;
  }
  final lower = url.toLowerCase();
  if (lower.contains('authorization=') ||
      lower.contains('token=') ||
      lower.contains('[redacted]')) {
    return false;
  }
  return true;
}

String stripPdmHtmlToPlain(String? raw) {
  if (raw == null || raw.trim().isEmpty) return '';
  var text = raw;
  // 移除 script / style 块
  text = text.replaceAll(
    RegExp(r'<(script|style)\b[^>]*>.*?</\1>', caseSensitive: false, dotAll: true),
    '',
  );
  // 块级结束与换行标签转为 \n
  text = text.replaceAll(
    RegExp(r'<\s*br\s*/?\s*>', caseSensitive: false),
    '\n',
  );
  text = text.replaceAll(
    RegExp(r'</\s*(p|div|li|tr|h[1-6])\s*>', caseSensitive: false),
    '\n',
  );
  text = text.replaceAll(
    RegExp(r'<\s*li\b[^>]*>', caseSensitive: false),
    '• ',
  );
  // 剥离剩余所有 HTML 标签
  text = text.replaceAll(RegExp(r'<[^>]+>', dotAll: true), '');
  text = _decodeHtmlEntities(text);
  // 规整空白与多余空行
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t\u00A0]+'), ' ').trim())
      .toList();
  final buffer = <String>[];
  var lastEmpty = true;
  for (final line in lines) {
    if (line.isEmpty) {
      if (!lastEmpty) {
        buffer.add('');
        lastEmpty = true;
      }
    } else {
      buffer.add(line);
      lastEmpty = false;
    }
  }
  while (buffer.isNotEmpty && buffer.last.isEmpty) {
    buffer.removeLast();
  }
  return buffer.join('\n');
}

String _decodeHtmlEntities(String input) {
  return input
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&#160;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&ldquo;', '“')
      .replaceAll('&rdquo;', '”')
      .replaceAll('&mdash;', '—');
}

class PdmNotice {
  final String id;
  final String? upstreamId;
  final String title;
  final String? description;
  final String? type;
  final String? businessId;
  final bool read;
  final String? upstreamReadState;
  final String? priority;
  final String? createdAt;
  final PdmAction action;

  const PdmNotice({
    required this.id,
    this.upstreamId,
    required this.title,
    this.description,
    this.type,
    this.businessId,
    this.read = false,
    this.upstreamReadState,
    this.priority,
    this.createdAt,
    this.action = const PdmAction(target: 'PDM_NOTIFICATION'),
  });

  String get cleanTitle {
    final cleaned = stripPdmHtmlToPlain(title);
    return cleaned.isNotEmpty ? cleaned : 'PDM 成长通知';
  }

  PdmCleanHtmlContent get parsedBody => parsePdmNoticeHtml(description);

  String get plainSummary {
    final s = parsedBody.summary;
    if (s.isEmpty || s == cleanTitle) return '';
    return s;
  }

  PdmNotice copyWith({bool? read}) {
    return PdmNotice(
      id: id,
      upstreamId: upstreamId,
      title: title,
      description: description,
      type: type,
      businessId: businessId,
      read: read ?? this.read,
      upstreamReadState: upstreamReadState,
      priority: priority,
      createdAt: createdAt,
      action: action,
    );
  }

  factory PdmNotice.fromJson(Map<String, dynamic> json) {
    final rawAction = json['action'];
    return PdmNotice(
      id: json['id']?.toString() ?? '',
      upstreamId: json['upstreamId']?.toString(),
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString(),
      type: json['type']?.toString(),
      businessId: json['businessId']?.toString(),
      read: json['read'] == true,
      upstreamReadState: json['upstreamReadState']?.toString(),
      priority: json['priority']?.toString(),
      createdAt: json['createdAt']?.toString(),
      action: rawAction is Map
          ? PdmAction.fromJson(Map<String, dynamic>.from(rawAction))
          : const PdmAction(target: 'PDM_NOTIFICATION'),
    );
  }
}

class PdmNotices {
  final int unreadCount;
  final String readScope;
  final List<PdmNotice> items;

  const PdmNotices({
    this.unreadCount = 0,
    this.readScope = 'LOCAL_WITH_UPSTREAM_STATE',
    this.items = const [],
  });

  factory PdmNotices.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PdmNotices();
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map((e) => PdmNotice.fromJson(Map<String, dynamic>.from(e)))
              .where((e) => e.id.isNotEmpty)
              .toList()
        : const <PdmNotice>[];
    return PdmNotices(
      unreadCount: _parseInt(json['unreadCount']),
      readScope: json['readScope']?.toString() ?? 'LOCAL_WITH_UPSTREAM_STATE',
      items: items,
    );
  }
}

class PdmMentor {
  final String? tutorNo;
  final String? name;
  final String? avatar;

  const PdmMentor({this.tutorNo, this.name, this.avatar});

  factory PdmMentor.fromJson(Map<String, dynamic> json) {
    return PdmMentor(
      tutorNo: json['tutorNo']?.toString(),
      name: json['name']?.toString(),
      avatar: json['avatar']?.toString(),
    );
  }
}

class PdmOverview {
  final PdmConnection connection;
  final PdmMentor? mentor;
  /// BOUND / UNBOUND / UNAVAILABLE
  final String mentorStatus;
  final PdmTasks todos;
  final PdmNotices notifications;
  final Map<String, dynamic>? credits;

  const PdmOverview({
    required this.connection,
    this.mentor,
    this.mentorStatus = 'UNBOUND',
    this.todos = const PdmTasks(),
    this.notifications = const PdmNotices(),
    this.credits,
  });

  bool get isMentorBound =>
      mentorStatus == 'BOUND' && (mentor?.name?.trim().isNotEmpty == true);
  bool get isMentorUnavailable => mentorStatus == 'UNAVAILABLE';
  bool get isMentorUnbound => !isMentorBound && !isMentorUnavailable;

  double? get pdmCreditRequired => _creditNum('required');
  double? get pdmCreditCompleted => _creditNum('completed');
  double? get pdmCreditRemaining => _creditNum('remaining');

  double? _creditNum(String field) {
    final pdm = credits?['pdmCredit'];
    if (pdm is Map) {
      return _parseDoubleOrNull(pdm[field]);
    }
    return null;
  }

  double get creditProgressRatio {
    final completed = pdmCreditCompleted ?? 0;
    final required = pdmCreditRequired ?? 0;
    if (required <= 0) return 0;
    return (completed / required).clamp(0.0, 1.0);
  }

  String get creditSummaryText {
    final completed = pdmCreditCompleted;
    final required = pdmCreditRequired;
    if (completed == null && required == null) return '学分待同步';
    return '${formatPdmNumber(completed)} / ${formatPdmNumber(required)} 学分';
  }

  factory PdmOverview.fromJson(Map<String, dynamic> json) {
    final rawConn = json['connection'];
    final rawMentor = json['mentor'];
    final rawTodos = json['todos'];
    final rawNotices = json['notifications'];
    final rawCredits = json['credits'];
    final parsedMentor = rawMentor is Map
        ? PdmMentor.fromJson(Map<String, dynamic>.from(rawMentor))
        : null;
    final rawMentorStatus = json['mentorStatus']?.toString().trim();
    final effectiveStatus =
        (rawMentorStatus != null && rawMentorStatus.isNotEmpty)
        ? rawMentorStatus
        : (parsedMentor?.name?.trim().isNotEmpty == true
              ? 'BOUND'
              : 'UNBOUND');
    return PdmOverview(
      connection: rawConn is Map
          ? PdmConnection.fromJson(Map<String, dynamic>.from(rawConn))
          : const PdmConnection(status: 'CONNECTED'),
      mentor: parsedMentor,
      mentorStatus: effectiveStatus,
      todos: rawTodos is Map
          ? PdmTasks.fromJson(Map<String, dynamic>.from(rawTodos))
          : const PdmTasks(),
      notifications: rawNotices is Map
          ? PdmNotices.fromJson(Map<String, dynamic>.from(rawNotices))
          : const PdmNotices(),
      credits: rawCredits is Map
          ? Map<String, dynamic>.from(rawCredits)
          : null,
    );
  }
}

class PdmRecordsPage {
  final String period;
  final int page;
  final int pageSize;
  final int total;
  final List<Map<String, dynamic>> items;

  const PdmRecordsPage({
    this.period = 'WEEK',
    this.page = 1,
    this.pageSize = 20,
    this.total = 0,
    this.items = const [],
  });

  /// 兼容后端 Long 序列化为字符串（如 `"total": "10"`）、数字或 null
  factory PdmRecordsPage.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PdmRecordsPage();
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : const <Map<String, dynamic>>[];
    return PdmRecordsPage(
      period: json['period']?.toString() ?? 'WEEK',
      page: _parseInt(json['page'], 1),
      pageSize: _parseInt(json['pageSize'], 20),
      total: _parseInt(json['total'], items.length),
      items: items,
    );
  }
}

class PdmRecordDetail {
  final String period;
  final String kind;
  final Map<String, dynamic> detail;
  final List<Map<String, dynamic>> mentorReviews;
  /// AVAILABLE / EMPTY / UNAVAILABLE / NOT_SUPPORTED
  final String mentorReviewsStatus;

  const PdmRecordDetail({
    required this.period,
    required this.kind,
    required this.detail,
    this.mentorReviews = const [],
    this.mentorReviewsStatus = 'EMPTY',
  });

  bool get isReviewsUnavailable => mentorReviewsStatus == 'UNAVAILABLE';
  bool get isReviewsNotSupported =>
      mentorReviewsStatus == 'NOT_SUPPORTED' || period == 'DAY';

  factory PdmRecordDetail.fromJson(Map<String, dynamic> json) {
    final rawDetail = json['detail'];
    final rawReviews = json['mentorReviews'];
    final parsedReviews = rawReviews is List
        ? rawReviews
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : const <Map<String, dynamic>>[];
    final period = json['period']?.toString() ?? 'WEEK';
    final rawStatus = json['mentorReviewsStatus']?.toString().trim();
    final effectiveStatus = (rawStatus != null && rawStatus.isNotEmpty)
        ? rawStatus
        : (period == 'DAY'
              ? 'NOT_SUPPORTED'
              : (parsedReviews.isNotEmpty ? 'AVAILABLE' : 'EMPTY'));
    return PdmRecordDetail(
      period: period,
      kind: json['kind']?.toString() ?? 'SUMMARY',
      detail: rawDetail is Map
          ? Map<String, dynamic>.from(rawDetail)
          : const <String, dynamic>{},
      mentorReviews: parsedReviews,
      mentorReviewsStatus: effectiveStatus,
    );
  }
}

class PdmAchievements {
  final Map<String, dynamic>? credits;
  final List<Map<String, dynamic>> abilities;
  final List<Map<String, dynamic>> statistics;
  final Map<String, dynamic>? assessment;
  final Map<String, dynamic>? graduation;
  final Map<String, dynamic>? employment;
  final Map<String, dynamic>? capProjects;

  const PdmAchievements({
    this.credits,
    this.abilities = const [],
    this.statistics = const [],
    this.assessment,
    this.graduation,
    this.employment,
    this.capProjects,
  });

  factory PdmAchievements.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PdmAchievements();
    List<Map<String, dynamic>> listOfMap(dynamic raw) {
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return const [];
    }

    Map<String, dynamic>? mapOrNull(dynamic raw) {
      if (raw is Map) return Map<String, dynamic>.from(raw);
      return null;
    }

    return PdmAchievements(
      credits: mapOrNull(json['credits']),
      abilities: listOfMap(json['abilities']),
      statistics: listOfMap(json['statistics']),
      assessment: mapOrNull(json['assessment']),
      graduation: mapOrNull(json['graduation']),
      employment: mapOrNull(json['employment']),
      capProjects: mapOrNull(json['capProjects']),
    );
  }
}

String formatPdmNumber(dynamic raw) {
  final n = _parseDoubleOrNull(raw);
  if (n == null) return '—';
  return n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(1);
}

/// 将 finishRate 格式化为百分比字符串：
/// 学校返回 finishRate=0.9 表示 90%，不要再次当作 0.9%；null 时返回 null。
String? formatPdmFinishRate(dynamic raw) {
  final val = _parseDoubleOrNull(raw);
  if (val == null) return null;
  final double pct = val <= 1.0 && val >= 0.0 ? val * 100.0 : val;
  if (pct == pct.roundToDouble()) {
    return '${pct.toInt()}%';
  }
  return '${pct.toStringAsFixed(1)}%';
}

/// 将 UTC ISO8601 时间转换为用户本地时区易读格式
String formatPdmTimestamp(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '—';
  final parsed = DateTime.tryParse(iso.trim());
  if (parsed == null) return iso;
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}
