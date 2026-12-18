# 后端实现规格：6 个查询类模块（考试 / 空教室 / 评教 / 到梦空间 / 实习考勤 / 校园邮箱）

> 用途：交给编码模型（GPT）按本文件直接写后端代码。
> 依据：2026-11-06 对竞品 `com.mycc.helper`（绵城助手）v1.0.27 的逆向实测 + 本项目现有代码约定。
> 结论先行：**只把竞品返回结构当参照，不要接竞品 API**（第三方 token、随时失效、且它把教务 JSESSIONID 下发给客户端，不能学）。

---

## 0. 项目上下文（必须先读）

- 技术栈：Spring Boot 3 + MyBatis + Flyway + Lombok + Swagger(OpenAPI)。
- 包结构：`com.studenthub.modules.<module>/{controller,service,service/impl,controller/dto,job,mapper}`；上游对接放 `com.studenthub.integration.<系统名>`。
- 统一响应：`com.studenthub.common.Result<T>`，成功 `Result.success(data)`。
- 错误码：`com.studenthub.common.ErrorCode` 枚举（`CODE("字符串码","中文文案",HttpStatus)`），新增模块按 `<模块>_<http>_<序号>` 命名，例如 `EXAM_404_01`。
- 鉴权：`currentUserProvider.requireCurrentUser()` 取当前登录用户，禁止从请求参数取 userId。
- 迁移：`src/main/resources/db/migration/V<下一个号>__snake_case.sql`（当前最大 V99，从 V100 起；注意与并行开发者的版本号冲突，提交前先 rebase 检查）。
- 凭据加密：`com.studenthub.modules.jwauth.security.JwSessionCipher`（AES，密钥由配置提供）——**所有上游账号/密码/会话必须加密入库，禁止明文、禁止下发客户端**。
- 定时任务：`modules/<m>/job/XxxSyncTimer.java` + `@Scheduled`，要求幂等 + 分布式锁（复用现有 Redis 锁写法）。
- 教务会话：现有 `integration/jw/KingosoftJwClient` 已实现"用 `jw_binding` 里绑定的凭据登录青果并维持会话"，查询类接口直接复用它，**不要重新实现登录**；会话失效统一抛 `JW_401_02`。
- 已有可复用件：`KingosoftGradesClient`（成绩）、`KingosoftScheduleClient`（课表）、`KingosoftAdjustmentClient`（调课）。

### 三条铁律

1. **不复用竞品 API**（`api-mycc.5iwy.com`），逆向结果只用于对照字段与空态文案。
2. **不把上游会话 cookie 下发给客户端**（竞品在响应里塞 `JSESSIONID=...`，是缺陷）。
3. **不存明文密码**；日志里学号/姓名/邮箱/成绩必须脱敏（`2023****28`、`t***@stu.mycc.edu.cn`）。

---

## 1. 数据源分类（决定实现方式）

| 模块 | 上游 | 我们的取数方式 |
|---|---|---|
| 考试安排 | 青果教务 | 复用 `KingosoftJwClient` 会话，新增 `KingosoftExamClient` |
| 空闲教室 | 青果教务（教室占用） | 同上，新增 `KingosoftClassroomClient` |
| 教务评教 | 青果教务 | 同上，新增 `KingosoftEvaluationClient` |
| 到梦空间 | 5idream（独立账号） | 新建绑定表 + 服务端代登录抓取（需先逆向登录流程） |
| 实习实训考勤 | 学校自建实习系统 | 需抓包确认域名；未确认前先做 P1 本地打卡版 |
| 校园邮箱 | Coremail（`@stu.mycc.edu.cn`） | IMAP 993 只读 + 缓存 |

### 先做的一步（所有教务同源模块共用）

青果的「考试查询 / 教室占用 / 评教」端点名尚未确认，**不要猜**。用现有 dev 探针 `GET /api/dev/jw/probe?path=...` 在真实会话下逐个验证，确认后写进 `integration/jw/KingosoftExamClient` 等类，并把探测结果补到 `docs/jw-qingguo-api-spec` 对应章节。

已知青果侧可用锚点（来自本项目既有实现）：
- 课表：`POST showLessonScheduleDetail`（周视图）
- 成绩：学业成绩页解析（`KingosoftGradesClient#report`）
- 统一认证：`jwauth` 已处理 CAS 跳转

---

## 2. 模块一：考试安排

### 2.1 上游与解析
- 目标页：青果「考试查询」（学生）/「监考安排」（教师）。两者同一查询接口不同 role。
- 解析出：考试轮次列表、学期列表、每题（课程/时间/地点/座位/考核方式）。
- `role` 字段从 `jw_binding.identity_kind` 判定（已有 STUDENT/TEACHER）。

### 2.2 表

```sql
-- V100__jw_exam_plan.sql
CREATE TABLE jw_exam_plan (
  id BIGINT NOT NULL PRIMARY KEY,
  user_id BIGINT NOT NULL,
  semester_code VARCHAR(16) NOT NULL,      -- 如 20260
  semester_name VARCHAR(64) NOT NULL,      -- 2026-2027学年第一学期
  round_code VARCHAR(16) NOT NULL,         -- 1
  round_name VARCHAR(64) NOT NULL,         -- 2026-2027学年第一学期开学补考
  course_code VARCHAR(32),
  course_name VARCHAR(128),
  exam_date DATE,
  exam_time VARCHAR(64),                   -- 12:30-14:00（教务原文）
  location VARCHAR(128),                   -- 待定教室 原样保留
  seat_no VARCHAR(32),
  exam_type VARCHAR(32),                   -- 考查/考试/补考
  role VARCHAR(16) NOT NULL,               -- STUDENT / TEACHER
  raw_json JSON,                            -- 原文留档，便于改版适配
  synced_at TIMESTAMP NOT NULL,
  created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL,
  deleted TINYINT NOT NULL DEFAULT 0, version INT NOT NULL DEFAULT 0
);
CREATE INDEX idx_exam_user_term ON jw_exam_plan(user_id, semester_code, round_code);
```

### 2.3 接口

```
GET /api/app/exams?semesterCode=20260&round=1
GET /api/app/exams/filters        -- 供前端下拉：学期 + 轮次
```

响应（`Result<ExamScheduleResponse>`，字段与竞品对齐，便于我们双端复用）：

```json
{
  "semesterCode": "20260", "semesterName": "2026-2027学年第一学期",
  "round": "1", "roundName": "2026-2027学年第一学期开学补考",
  "availableSemesters": [{"code":"20260","name":"2026-2027学年第一学期"}],
  "availableRounds": [{"code":"1","name":"2026-2027学年第一学期开学补考"}],
  "isEmpty": false, "totalCount": 3,
  "exams": [{
    "courseCode":"M05H1023","courseName":"Web程序设计",
    "examDate":"2026-11-12","examTime":"14:00-16:00",
    "location":"博明楼-302","seatNo":"27","examType":"考试","roundName":"…"
  }],
  "role": "STUDENT",
  "syncedAt": "2026-11-06T21:40:00+08:00"
}
```

行为：
- 无数据：`isEmpty=true, totalCount=0, exams=[]`，**message 用"`{轮次名}` 暂无考试课程记录"**（教务原文语义），前端据此显示空态。
- 教务会话失效：抛 `JW_401_02`。
- 缓存：Redis key `exam:{userId}:{semester}:{round}` TTL 30 分钟；写接口后主动失效。

### 2.4 同步任务
`ExamSyncTimer`：每日 06:10 同步"当前学期 + 当前轮次"；考前 14 天内改为每 2 小时。幂等键 `(user_id, semester_code, round_code, course_code)`，整体 replace（先逻辑删旧、再插新）。

### 2.5 测试
单测：解析器（教务 HTML/JSON 变体）、空数据、轮次切换；集成：401、会话过期、上游 500、并发同步只落一份。

---

## 3. 模块二：空闲教室

### 3.1 上游
青果「教室使用情况/空闲教室」查询。若教务没有该页，**退化方案**：用现有课表数据聚合（course → classroom + week + weekday + section），在服务端算占用。

### 3.2 表

```sql
-- V101__jw_classroom.sql
CREATE TABLE jw_classroom (
  id BIGINT PRIMARY KEY, campus_id VARCHAR(16), campus_name VARCHAR(64),
  building_id VARCHAR(16), building_name VARCHAR(64),
  room_no VARCHAR(32), room_name VARCHAR(128), room_type VARCHAR(32),
  capacity INT, external_key VARCHAR(64), deleted TINYINT DEFAULT 0
);
CREATE TABLE jw_classroom_occupancy (
  id BIGINT PRIMARY KEY, classroom_id BIGINT NOT NULL,
  semester_code VARCHAR(16) NOT NULL, week_no INT NOT NULL,
  weekday TINYINT NOT NULL,               -- 1-7
  start_section TINYINT NOT NULL, end_section TINYINT NOT NULL,
  course_name VARCHAR(128), class_name VARCHAR(128),
  synced_at TIMESTAMP NOT NULL
);
CREATE UNIQUE INDEX uk_occ ON jw_classroom_occupancy(classroom_id, semester_code, week_no, weekday, start_section);
```

### 3.3 接口（服务端算空闲，不把 342 间矩阵扔给客户端）

```
GET /api/app/classrooms/filters                 -- 校区、楼栋
GET /api/app/classrooms/empty?campusId=&buildingId=&week=&weekday=&sections=1-2,3-4
```

```json
{"campus":{"id":"2","name":"安州校区"},"building":{"id":"203","name":"博明楼"},
 "week":8,"weekday":3,"sections":[{"start":1,"end":2},{"start":3,"end":4}],
 "total":16,
 "rooms":[{"roomNo":"302","roomName":"博明楼-302","type":"普通教室","capacity":60,
           "freeSections":[1,2,3,4],"allDayFree":false}],
 "syncedAt":"2026-11-06T21:40:00+08:00"}
```

- `sections` 参数缺省 = 全天空闲（`allDayFree`）。
- 二次过滤（容量/类型）由 query 参数可选支持。
- 缓存：`classrooms:{semester}:{week}:{campus}:{building}` TTL 30 分钟。占用数据变动低频，允许 30 分钟不一致。

### 3.4 同步
`ClassroomSyncTimer`：每日 02:30 同步本学期全周占用（一次拉整学期，按周入库）。

### 3.5 测试
跨校区/楼栋过滤、跨周、sections 组合、空结果、缓存命中与穿透、学期切换。

---

## 4. 模块三：教务评教

### 4.1 产品边界（重要）
只做 **"查任务 → 预填 → 用户确认提交"**：
- 提供任务列表、问卷结构、标签库；
- 提供"按推荐模板预填"（用户可逐项改）；
- 提交必须带 `confirm=true`，且写审计日志（谁、何时、哪门课、哪套答案）；
- **不做**后台批量代提交/无人值守刷评教：学校有风控与教学诚信约束，出问题封的是学生账号。

### 4.2 表

```sql
-- V102__jw_eval.sql
CREATE TABLE jw_eval_task (
  id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL,
  task_id VARCHAR(32) NOT NULL, questionnaire_id VARCHAR(32),
  questionnaire_name VARCHAR(128), eva_type INT, eva_type_name VARCHAR(64),
  semester VARCHAR(32), start_time TIMESTAMP, end_time TIMESTAMP,
  status INT, answered_count INT, total_answer_count INT,
  is_anonymous TINYINT, raw_json JSON, synced_at TIMESTAMP NOT NULL
);
CREATE TABLE jw_eval_answer (
  id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL,
  task_id VARCHAR(32) NOT NULL, course_code VARCHAR(64) NOT NULL,
  detail_id VARCHAR(64), payload_json JSON NOT NULL,
  score DECIMAL(5,2), submitted_at TIMESTAMP NOT NULL, idempotency_key VARCHAR(64) NOT NULL
);
CREATE UNIQUE INDEX uk_eval_answer ON jw_eval_answer(user_id, task_id, course_code);
```

### 4.3 接口

```
GET  /api/app/evaluations/tasks
GET  /api/app/evaluations/courses?taskId=
GET  /api/app/evaluations/questionnaire?taskId=&courseCode=&detailId=
GET  /api/app/evaluations/tags?taskId=
POST /api/app/evaluations/submit        { taskId, courseCode, detailId, answers[], confirm:true }
GET  /api/app/evaluations/history?semester=
```

任务列表字段照实测：`TaskId/QuestionnaireId/QuestionnaireName/EvaType/EvaTypeName/OwnerName/StartTime/EndTime/Status/AnsweredCount/TotalAnswerCount/IsAnonymous/Semester/TaskStatus`，外加 `counts[]`（`EvaTypeCount/EvaCourseCount`）。
问卷：`questionnaireId + detailId|courseCode` 必带，缺参返回 `400 "缺少 questionnaireId 或 detailId/courseCode 参数"`（保留该文案便于对齐）。
标签：`[{tagName,textTagName,isNegative}]`。

异常与幂等：
- 已提交 → `EVALUATION_409_02`（同一 task+course 唯一键兜底）。
- 任务过期（`now > end_time`）→ `EVALUATION_409_03`。
- 重复请求同一 `idempotencyKey` 返回上次结果。

### 4.4 测试
任务列表空/有、课程为空（`EvaCourseCount=0`）、问卷解析、重复提交 409、过期任务、审计日志落库。

---

## 5. 模块四：到梦空间（学时/学分认定）

### 5.1 上游
到梦空间（5idream）学生端。必须先解决**登录**：大概率带验证码/风控，优先走"WebView 授权拿 cookie → 服务端保存会话"，退而求其次用账号+密码+人工验证码绑定。

### 5.2 表

```sql
-- V103__daomeng.sql
CREATE TABLE dm_binding (
  id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL,
  account VARCHAR(64) NOT NULL, session_cipher TEXT,       -- JwSessionCipher 加密
  auth_status VARCHAR(32) NOT NULL,                        -- BOUND / EXPIRED / UNBOUND
  last_auth_at TIMESTAMP, expires_at TIMESTAMP,
  created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL, deleted TINYINT DEFAULT 0
);
CREATE UNIQUE INDEX uk_dm_user ON dm_binding(user_id);
CREATE TABLE dm_credit_record (
  id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL,
  record_type VARCHAR(32),                                  -- CREDIT / HOUR
  activity_name VARCHAR(255), activity_id VARCHAR(64),
  credit DECIMAL(6,2), hours DECIMAL(6,2),
  category VARCHAR(64), audit_status VARCHAR(32), occurred_at DATE,
  raw_json JSON, synced_at TIMESTAMP NOT NULL
);
CREATE TABLE dm_activity (
  id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, activity_id VARCHAR(64),
  title VARCHAR(255), start_time TIMESTAMP, end_time TIMESTAMP,
  signup_status VARCHAR(32), credit_value DECIMAL(6,2), synced_at TIMESTAMP NOT NULL
);
```

### 5.3 接口

```
GET  /api/app/daomeng/summary        -- 总学时/已获学分/待认定
GET  /api/app/daomeng/credits?page=&pageSize=
GET  /api/app/daomeng/scores         -- 学分认定记录
GET  /api/app/daomeng/activities?status=
GET  /api/app/daomeng/binding        -- {status:"bound|expired|unbound"}
POST /api/app/daomeng/binding        -- 绑定/换绑
DELETE /api/app/daomeng/binding
```

未绑定时**所有数据接口统一返回**：HTTP 409 + `Result` 错误码 `DAOMENG_409_01 / UNBOUND / "请先登录到梦空间账号。"`（与竞品语义一致，前端分支好写）。

### 5.4 同步与风控
每日 03:00 增量同步；单账号 QPS ≤ 1，失败指数退避，连续 3 次失败标记 `EXPIRED` 并推送提醒。禁止把到梦空间 cookie 下发客户端。

### 5.5 测试
未绑定 409、绑定后 summary 汇总正确、增量同步不重复、过期态迁移、上游超时降级读缓存。

---

## 6. 模块五：实习实训考勤

### 6.1 分两阶段
- **P1（先做，不依赖外部系统）**：本地打卡闭环——学生按实习单位配置（公司、经纬度、半径、上下班时间）打卡，管理端可导出考勤表。学校系统未对接也能上线。
- **P2**：抓包确认学校实习系统（竞品里 `schoolId=2389`）的登录与打卡接口后，改为服务端代打卡/同步。

### 6.2 表

```sql
-- V104__intern.sql
CREATE TABLE intern_site (
  id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL,
  company_name VARCHAR(255), teacher_name VARCHAR(64),
  address VARCHAR(255), latitude DECIMAL(10,7), longitude DECIMAL(10,7),
  radius_m INT DEFAULT 300, internship_status VARCHAR(32),
  sign_type TINYINT, auto_checkin TINYINT,
  morning_enabled TINYINT, morning_time VARCHAR(8),
  evening_enabled TINYINT, evening_time VARCHAR(8),
  source VARCHAR(16) NOT NULL,          -- LOCAL / SCHOOL
  deleted TINYINT DEFAULT 0
);
CREATE TABLE intern_checkin (
  id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL,
  kind VARCHAR(16) NOT NULL,            -- MORNING / EVENING
  checkin_at TIMESTAMP NOT NULL, status VARCHAR(16) NOT NULL, -- NORMAL/LATE/EARLY/MISSING
  latitude DECIMAL(10,7), longitude DECIMAL(10,7), address VARCHAR(255),
  distance_m INT, device_fingerprint VARCHAR(64), photo_file_id BIGINT,
  source VARCHAR(16) NOT NULL, remark VARCHAR(255),
  created_at TIMESTAMP NOT NULL
);
CREATE UNIQUE INDEX uk_intern_day ON intern_checkin(user_id, kind, DATE(checkin_at));
```

### 6.3 接口

```
GET  /api/app/intern/config               -- 隐私脱敏：只回自己的配置
POST /api/app/intern/bind                 -- 绑定单位（P1 手工填，P2 从学校系统拉）
DELETE /api/app/intern/bind
POST /api/app/intern/checkin              { kind, lat, lng, accuracy, deviceId, photoFileId? }
GET  /api/app/intern/logs?from=&to=
GET  /api/admin/intern/logs              -- 管理端导出（CSV）
```

防作弊：时间窗（允许提前/延后 30 分钟，超时记 LATE）、定位半径校验（超出 → `INTERN_422_01 不在打卡范围内`）、同设备多账号打卡告警、GPS 精度 > 200m 拒绝。

### 6.4 测试
正常/迟到/超范围/重复打卡（唯一键 409）/无定位权限/跨天。

---

## 7. 模块六：校园邮箱

### 7.1 上游
学校 Coremail（`<学号>@stu.mycc.edu.cn`）。优先 **IMAP 993 (SSL) 只读**，用 `jakarta.mail`（`spring-boot-starter-mail` 已含）。发送（SMTP 465）留到二期，避免被判垃圾邮件。

### 7.2 表

```sql
-- V105__campus_mail.sql
CREATE TABLE mail_account (
  id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL,
  address VARCHAR(128) NOT NULL, account VARCHAR(128) NOT NULL,
  password_cipher TEXT NOT NULL,          -- JwSessionCipher
  imap_host VARCHAR(128) NOT NULL, imap_port INT NOT NULL,
  auth_status VARCHAR(32) NOT NULL, last_sync_at TIMESTAMP, unread_count INT DEFAULT 0,
  created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL, deleted TINYINT DEFAULT 0
);
CREATE UNIQUE INDEX uk_mail_user ON mail_account(user_id);
CREATE TABLE mail_message (
  id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL,
  uid VARCHAR(128) NOT NULL, folder VARCHAR(32) NOT NULL DEFAULT 'INBOX',
  subject VARCHAR(512), from_addr VARCHAR(255), from_name VARCHAR(128),
  to_addr VARCHAR(512), sent_at TIMESTAMP, size_bytes INT,
  is_read TINYINT, has_attachments TINYINT,
  body_text MEDIUMTEXT, body_loaded TINYINT DEFAULT 0, fetched_at TIMESTAMP
);
CREATE UNIQUE INDEX uk_mail_uid ON mail_message(user_id, folder, uid);
```

### 7.3 接口

```
POST /api/app/mail/binding         { address, password }   -- 先 IMAP 试连，成功才落库
GET  /api/app/mail/messages?folder=INBOX&page=1&pageSize=20&keyword=
GET  /api/app/mail/messages/{id}                            -- 正文懒加载，拉完回写 body_text
GET  /api/app/mail/messages/{id}/attachments/{partIndex}    -- 限流 + 类型白名单
GET  /api/app/mail/unread-count
```

列表字段：`id,subject,fromName,fromAddr,toAddr,sentAt,sizeBytes,isRead,hasAttachments`。

安全：
- 密码只加密入库；日志与响应永不回显（只回 `address`）。
- 附件下载：大小上限（20MB）、扩展名白名单、`Content-Disposition: attachment`、按用户限流。
- 正文 HTML 清洗（去 script/iframe）或只回纯文本。
- 防 SSRF：IMAP/SMTP host 固定白名单（学校域名），不允许用户自定义。

### 7.4 同步
`MailSyncTimer`：绑定后 5 分钟一次增量（按 UID 拉取），首次同步只拉最近 50 封；`body_loaded=0` 表示正文未拉。

### 7.5 测试
绑定失败（密码错）→ `MAIL_401_01`、列表分页、正文懒加载、附件类型拒绝、断网降级读缓存、解绑清理。

---

## 8. 实施顺序与工作量

| 阶段 | 内容 | 预估 |
|---|---|---|
| P0 | 青果端点探测（考试/空教室/评教）+ `KingosoftExamClient/ClassroomClient` | 1 天 |
| P0 | 考试安排模块（表+接口+同步+测试） | 2 天 |
| P0 | 空闲教室模块（表+聚合+缓存+测试） | 2 天 |
| P1 | 校园邮箱 IMAP 只读（绑定/列表/详情/附件） | 2 天 |
| P2 | 评教查询 + 预填 + 确认提交 + 审计 | 3 天 |
| P3 | 到梦空间绑定与同步 | 3–5 天（依赖登录逆向） |
| P4 | 实习实训 P1 本地打卡 + 管理端导出 | 3 天 |
| P5 | 实习学校系统对接（P2，待抓包） | 待定 |

## 9. 全局验收清单

每个模块必须覆盖：
- 正常返回、空数据、未绑定（409 + 专用码）、鉴权失效（`JW_401_02`/`AUTH_401`）、上游超时（502 + 降级读缓存）、限流（429）。
- 响应里**不得出现**：上游 cookie、密码、完整学号、完整姓名、完整邮箱。
- 所有列表接口分页；所有同步任务幂等；所有跨用户查询按 `user_id` 强制过滤（含管理端）。
- Swagger 注解齐全（`@Operation`、`@Tag`）。
- Flyway 迁移可重复在空库执行；`mvn -q -DskipTests package` 通过；新增单测覆盖率覆盖解析器与状态机分支。

## 10. 直接给编码模型的指令（可整段粘贴）

> 你在 `student-hub` 仓库写后端。严格遵守 `docs/backend-spec-jw-query-2026-11-06.md`：
> 1) 只按本仓库约定实现（`Result<T>`、`ErrorCode`、`modules/<m>` 分层、Flyway 从 V100 起、`JwSessionCipher` 加密凭据、`@Scheduled` + Redis 锁）。
> 2) 不复用 `api-mycc.5iwy.com`，不把上游 cookie 下发客户端，不存明文密码。
> 3) 先做 P0：`KingosoftExamClient` + 考试安排接口/表/同步；再做空闲教室（服务端算空闲，不下发全量矩阵）。
> 4) 每模块交付：迁移 SQL、Entity/Mapper、Service/Impl、Controller、DTO、ErrorCode 新增项、单测（解析器+空态+鉴权失效）、Swagger 注解。
> 5) 不确定的青果端点先写到 `integration/jw/` 的空实现 + TODO，并在 PR 说明里列出探测命令，不要编造端点名。
