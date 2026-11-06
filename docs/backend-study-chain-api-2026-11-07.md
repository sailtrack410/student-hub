# 考试 → 复习计划 → 自习教室 → 考后复盘：后端接口文档

日期：2026-11-07。供 App 前端开发和后续联调使用。

本批新增 `/api/app/study` 下 15 个操作、12 条路径，保存考试快照、复习计划、学习时段和复盘。复用原有教务考试、空教室适配器；仅查询学校，不向学校提交学习计划、复盘或教室预约。

现有考试、空教室筛选接口继续使用，详见 [教务查询 API](backend-jw-read-api-2026-11-06.md) 和 [前端展示说明](frontend-jw-query-ui-2026-11-07.md)。本批不修改 App 页面，不接后台推送，不进行 PDM 本人验证或写回。成绩自动关联、实际成绩与目标差距、导师材料属于后续能力，本批的 `targetScore` 仅为个人设置的百分制目标分。

## 1. 认证、时间与数据范围

- 根地址不含 `/api`，使用平台 `Authorization: Bearer TOKEN`。全部路径要求平台登录。
- 学校查询复用当前用户的学生教务会话；前端不提交学校 Cookie、账号或密码。
- 本地计划绑定“平台用户＋教务绑定记录＋教务账号”。切换教务账号后，旧账号的计划不混入新列表；其他用户访问 ID 返回 `STUDY_404_01`。PDM 关联账号不参与这条数据链。
- 教务会话过期但绑定未删除或换号时，本地计划、学习待办和复盘仍可读写；重新读取学校考试或教室仍需有效教务会话。填写了校区/教室学期的学习时段保存也会校验学校筛选项，可能要求重新教务认证。
- ID、`planId`、`sessionId` 等 Long 字段按项目规则返回字符串，前端保留字符串，不转 JavaScript Number。分页 `total` 也是 Long 字符串；分页判断前需按项目模型安全解析。
- 通用返回沿用 `Result<T>`：`success/code/message/data/timestamp`。下文只列业务 `data` 或请求体。
- 考试原文保留；仅明确可解析的日期和起止时间转换为 `startsAt/endsAt`。学校时区固定 `Asia/Shanghai`，Instant 返回 UTC，前端按本地时区显示。
- 学习时段 `date/startTime/endTime` 是中国学校当地日期、时刻；时间精确到分钟，不跨日。`createdAt/updatedAt/completedAt/dueAt` 为 UTC Instant。

## 2. 接口总表

以下省略公共前缀 `/api/app/study`；方法和路径共同确定操作。

| 方法 | 路径 | 用途 |
| --- | --- | --- |
| GET | `/exams?semesterCode=20260&round=1` | 读取学校考试，保存快照并返回可关联 ID |
| GET | `/exams/{id}` | 读取已保存考试快照 |
| POST | `/plans` | 从考试创建复习计划 |
| GET | `/plans?state=ACTIVE&page=1&pageSize=20` | 分页查询当前教务账号计划 |
| GET | `/plans/{id}` | 计划、时段与复盘详情 |
| PUT | `/plans/{id}` | 编辑、完成或取消计划 |
| POST | `/plans/{id}/sync-exam` | 重读该计划对应学校考试轮次 |
| POST | `/plans/{id}/sessions` | 增加一个学习时段 |
| PUT | `/plans/{id}/sessions/{sessionId}` | 修改待执行时段和教室查询参数 |
| PUT | `/plans/{id}/sessions/{sessionId}/state` | 完成、取消或恢复时段 |
| GET | `/plans/{id}/sessions/{sessionId}/classroom-context` | 获取“去自习”预填参数和缺失字段 |
| GET | `/plans/{id}/sessions/{sessionId}/classrooms` | 按已确认参数查询空教室 |
| GET | `/plans/{id}/review` | 获取复盘，未填写为 `data=null` |
| PUT | `/plans/{id}/review` | 新增或修改考后复盘 |
| GET | `/todos?page=1&pageSize=20` | 学习时段待办与考后复盘待办 |

所有业务成功返回 HTTP 200。`plans` 的 `state` 可省略以查询全部；分页默认 1/20，页码范围 1–100000，每页 1–100。

## 3. 查看考试并取得关联 ID

### 3.1 筛选与考试列表

先调用已有 `GET /api/app/exams/filters` 获得学校学期、轮次，再请求：

```http
GET /api/app/study/exams?semesterCode=20260&round=1
```

两个参数可选，缺省规则与原考试列表一致。`data` 示例仅说明结构，非真实账号数据：

```json
{
  "semesterCode": "20260",
  "semesterName": "2026-2027学年第一学期",
  "round": "1",
  "roundName": "期末考试",
  "message": "查询成功",
  "syncedAt": "2026-11-07T02:00:00Z",
  "exams": [{
    "id": "90001",
    "semesterCode": "20260",
    "semesterName": "2026-2027学年第一学期",
    "round": "1",
    "roundName": "期末考试",
    "courseCode": "C01",
    "courseName": "高等数学",
    "examDate": "2026-11-12",
    "examTime": "14:00-16:00",
    "location": "一教101",
    "seatNo": "027",
    "examType": "考试",
    "startsAt": "2026-11-12T06:00:00Z",
    "endsAt": "2026-11-12T08:00:00Z",
    "timeStatus": "UPCOMING",
    "sourceState": "AVAILABLE",
    "syncedAt": "2026-11-07T02:00:00Z",
    "planId": null
  }]
}
```

| 字段 | 取值或含义 | 前端处理 |
| --- | --- | --- |
| `id` | 本地考试快照 ID，平台用户和教务账号隔离 | 创建计划传此 ID，不传课程名冒充 ID |
| `timeStatus` | `UPCOMING/IN_PROGRESS/ENDED/UNKNOWN` | 对应未开始、进行中、已结束、时间待定；每次读取按当前时间计算 |
| `startsAt/endsAt` | 可空 | 可计算倒计时；为空时只展示原文，不猜测 |
| `sourceState` | `AVAILABLE/SOURCE_MISSING` | 上次成功同步可见／上次成功同步未再返回；不等于实时状态 |
| `planId` | 已有计划 ID 或 null | 有值时显示“查看复习计划”，避免再次创建 |
| `seatNo` | 可空字符串 | 保留 `027` 等前导零 |

列表读取会持久化快照，成功空列表会将该用户、账号、学期、轮次下旧快照标为 `SOURCE_MISSING`，但保留既有计划。上游 401/502 等失败不会抹掉旧数据。首次查询只返回本次学校列表，不把历史缺失考试插回当前列表。

同一学期轮次内，课程编号、名称、考试类型一致且只有一条时，重新安排日期、时间、地点或座位仍复用 ID，以更新既有计划。若同课程同轮次存在多个不同考试行，加入原始行摘要区分；完全重复的行去重。由于学校未提供永久考试 ID，多条考试行变更后不能保证自动定位原行，旧计划保留并提示确认，不盲目合并。

学校查询可能命中原有 5 分钟缓存；`syncedAt` 表示学校数据取得时间。无标准时间、异常日期或结束不晚于开始时统一 `UNKNOWN`，不假造结束时刻。

### 3.2 快照详情与重新同步

- `GET /api/app/study/exams/{id}`：读取当前账号已有快照，不请求学校。
- `POST /api/app/study/plans/{id}/sync-exam`：重新查询计划对应学期轮次，返回最新 `PlanDetail`；可能命中缓存。考试消失则保留计划及旧原文，`sourceState=SOURCE_MISSING`。
- 学校选项失效、会话失效或上游异常仍返回相应错误，不以旧快照冒充本次同步成功。离线读取时必须展示快照同步时间。

## 4. 制定复习计划

### 4.1 创建

`POST /api/app/study/plans`，请求体：

```json
{
  "clientRequestId": "exam-90001-plan-1",
  "examId": "90001",
  "title": "高等数学期末复习",
  "targetScore": 85,
  "note": "重点复习积分与微分"
}
```

- `clientRequestId`：必填，1–64 个字母、数字、下划线或连字符。客户端一次创建生成一个值，网络重试复用，用户新建操作重新生成。
- `examId`：必填，必须是当前平台用户、当前教务账号通过学习考试接口取得的 ID。
- `title`：必填，最多 200 字符；`targetScore` 可空，0–100，最多两位小数；`note` 可空，最多 4000 字符。
- 同一请求标识、相同内容重试返回已有计划；同一标识内容不同返回 409。同一用户、同一考试最多一份计划，即使已取消也不重复创建。
- 已结束或来源已缺失的考试不能新建计划；未知考试时间可以创建。

成功返回 `PlanDetail`：

```json
{
  "plan": {
    "id": "91001",
    "title": "高等数学期末复习",
    "targetScore": 85,
    "note": "重点复习积分与微分",
    "state": "ACTIVE",
    "version": 0,
    "exam": {},
    "sessionCount": 0,
    "completedSessionCount": 0,
    "cancelledSessionCount": 0,
    "completionPercent": 0,
    "actualMinutes": 0,
    "reviewStatus": "NOT_DUE",
    "createdAt": "2026-11-07T02:00:00Z",
    "updatedAt": "2026-11-07T02:00:00Z"
  },
  "sessions": [],
  "review": null
}
```

示例中的 `exam` 为省篇幅省略内部字段，真实响应包含第 3 节完整 `ExamView`，不会是空对象。

### 4.2 列表、详情与编辑

- `GET /plans` 返回 `{page,pageSize,total,items:[PlanView]}`。
- `GET /plans/{id}` 返回 `{plan:PlanView,sessions:[SessionView],review:ReviewView|null}`。
- `PUT /plans/{id}` 为完整可编辑字段更新；省略可空的 `targetScore/note` 会清空对应字段。请求示例：

```json
{
  "expectedVersion": 1,
  "title": "高等数学期末复习",
  "targetScore": 90,
  "note": "增加综合题训练",
  "state": "ACTIVE"
}
```

`expectedVersion` 必填，使用最近详情返回的 `plan.version`。增加、编辑、完成学习时段或保存复盘也会增加父计划版本，因此提交计划编辑前应使用最新详情；冲突返回 409，前端刷新并让用户确认，不能自动覆盖。

计划状态：

| 状态 | 含义 | 操作规则 |
| --- | --- | --- |
| `ACTIVE` | 进行中 | 可编辑、增加/执行时段、完成或取消 |
| `COMPLETED` | 复习已完成 | 必须先完成或取消所有待执行时段；可填写考后复盘；不能再恢复为 ACTIVE |
| `CANCELLED` | 已取消 | 自动取消其待执行时段；不再产生待办；不能恢复或填写新复盘，历史已完成记录保留 |

已完成或取消的计划仍可修改标题、目标分和备注，但不允许换到另一状态。状态完成与“考试结束”“复盘完成”相互独立。

完成率为已完成时段数 ÷ 非取消时段数，取整为 0–100；没有有效时段时为 0。`actualMinutes` 仅汇总已完成时段的自报学习分钟，不代表定位签到或自动检测学习行为。

## 5. 安排学习并找自习教室

### 5.1 新增学习时段

`POST /plans/{id}/sessions`：

```json
{
  "clientRequestId": "study-session-1",
  "schedule": {
    "title": "积分综合题练习",
    "date": "2026-11-07",
    "startTime": "14:10",
    "endTime": "15:45",
    "campusId": "01",
    "classroomSemesterCode": "20260",
    "teachingWeek": 10,
    "sections": "5-6"
  }
}
```

| 字段 | 要求 |
| --- | --- |
| `clientRequestId` | 必填，同一计划内幂等；规则与计划创建一致 |
| `schedule.title` | 必填，最多 200 字符 |
| `date/startTime/endTime` | 必填；中国学校当地日期时刻；结束晚于开始；精确到分钟且不跨日 |
| `campusId` | 可省略；学校校区 code，不是平台校区 ID |
| `classroomSemesterCode` | 可省略；教室筛选返回的学期 code，不直接套用考试学期 |
| `teachingWeek` | 可省略；填写时 1–53，学生确认的教学周 |
| `sections` | 可省略；填写时为 1–12 小节表达式，如 `5-6`、`1,2,5` |

日期不能早于当前中国学校当地日期；已知考试开始时间时，学习结束不能晚于考试开始。创建后 `state=PLANNED`、`version=0`。

可先只填标题、日期和时刻保存，再补教室参数。提供校区或教室学期时会通过学校筛选接口校验编码。教学周、小节为用户确认值；本批不把现有估算校历当作学校权威校历，也不声称用户提供的日期与教学周已经被学校校历核实。

`SessionView` 包含：`id,planId,title,date,startTime,endTime,campusId,classroomSemesterCode,teachingWeek,sections,state,actualMinutes,version,completedAt,createdAt,updatedAt`。响应 `sections` 为去重排序后的数字数组，例如 `[5,6]`；缺失为 `[]`。

### 5.2 编辑时段

`PUT /plans/{id}/sessions/{sessionId}`：

```json
{
  "expectedVersion": 0,
  "schedule": {
    "title": "积分综合题练习",
    "date": "2026-11-07",
    "startTime": "14:10",
    "endTime": "15:45",
    "campusId": "01",
    "classroomSemesterCode": "20260",
    "teachingWeek": 10,
    "sections": "5-6"
  }
}
```

仅 ACTIVE 计划下的 PLANNED 时段可编辑；`schedule` 为完整替换，省略可选教室字段会清空。保存成功返回新版本 `SessionView`，父计划版本也增加。

### 5.3 “去自习”预填

`GET /plans/{id}/sessions/{sessionId}/classroom-context`，参数齐全时返回：

```json
{
  "planId": "91001",
  "sessionId": "92001",
  "date": "2026-11-07",
  "startTime": "14:10:00",
  "endTime": "15:45:00",
  "semesterCode": "20260",
  "campusId": "01",
  "week": 10,
  "weekday": 6,
  "sections": [5, 6],
  "queryReady": true,
  "requiredFields": [],
  "mappingSource": "USER_CONFIRMED"
}
```

`weekday` 从计划日期计算，1=周一、7=周日。`mappingSource=USER_CONFIRMED` 表示学期、校区、教学周、小节来自用户确认。

缺少参数时仍返回 HTTP 200、`queryReady=false`，`requiredFields` 列出需补充的请求字段名：`classroomSemesterCode/campusId/teachingWeek/sections`。前端展示预填日期、时刻，使用已有 `/api/app/classrooms/filters` 加载学校选项，让学生补齐后通过时段编辑接口保存。

此处“找自习教室”的第一版是按已确认教学周和小节查询；日期到教学周、时刻到小节的可靠自动转换待权威校历与校区作息就绪后补充。不会缺少小节时默认查全日。

### 5.4 查询教室

```http
GET /api/app/study/plans/91001/sessions/92001/classrooms?buildingId=B1&roomType=T1&minCapacity=50&page=1&pageSize=20
```

可选参数：`buildingId/roomType/minCapacity/page/pageSize`，含义与已有空教室接口一致。学期、校区、教学周、星期、小节均来自该时段，不接受 URL 覆盖。地点过滤固定排除场地与虚拟地点。

返回 `{context:RoomContext,result:ClassroomReport}`；`result` 与已有空教室响应一致，包括 `total/page/pageSize/rooms/syncedAt`。查询只支持 ACTIVE 计划的 PLANNED 时段。缺少必需映射参数返回 `STUDY_409_03`，不请求学校。

前端显示“该时段无排课，实际开放情况以现场为准”。本批不保存选座或预约、不提供预约成功状态。

### 5.5 完成或取消学习

`PUT /plans/{id}/sessions/{sessionId}/state`：

```json
{
  "expectedVersion": 0,
  "state": "COMPLETED",
  "actualMinutes": 90
}
```

- 状态支持 `PLANNED/COMPLETED/CANCELLED`；ACTIVE 计划内可切回 PLANNED，以撤销误操作。
- 标记完成须实际到达学习开始时间，且 `actualMinutes` 为 1–1440 的整数。其他状态不得携带该字段。
- 切回 PLANNED 或 CANCELLED 时清除实际分钟和完成时间。
- 成功返回新 `SessionView`，其版本和父计划版本均增加。完成后对应学习待办立即从查询结果消失。

## 6. 考后复盘

### 6.1 保存与读取

`PUT /plans/{id}/review`：

```json
{
  "expectedVersion": 0,
  "summary": "按计划完成考试，基础题完成较好",
  "strengths": "概念理解和基础计算较熟练",
  "weaknesses": "综合题解题速度偏慢",
  "nextActions": "每周安排两次限时综合题训练",
  "selfRating": 80,
  "examEndedConfirmed": false
}
```

| 字段 | 规则 |
| --- | --- |
| `expectedVersion` | 首次为 0；后续修改使用返回的复盘版本，首个保存版本为 1 |
| `summary` | 必填，最多 4000 字符 |
| `strengths` | 可空，最多 4000 字符 |
| `weaknesses` | 必填，最多 4000 字符 |
| `nextActions` | 必填，最多 4000 字符 |
| `selfRating` | 可空，0–100 整数，表示复盘自评，不是实际考试成绩 |
| `examEndedConfirmed` | 默认 false；仅时间未知或学校列表已缺失时需要显式确认 |

已知且来源可见的考试，只有当前时间达到或超过 `endsAt` 才能保存；即使客户端设置 `examEndedConfirmed=true` 也不能提前绕过。

未知时间或考试已不在学校列表时，必须用户主动确认已经考完，成功记录 `endEvidence=USER_CONFIRMED`，不伪装成学校时间证明；已知学校时间正常通过时为 `SCHOOL_TIME`。已取消计划不能填写。

`GET /plans/{id}/review` 返回当前 `ReviewView` 或 `data=null`。`ReviewView` 包含：`planId,summary,strengths,weaknesses,nextActions,selfRating,endEvidence,version,createdAt,updatedAt`。同一计划只有一份复盘，后续保存更新原记录；版本冲突返回 409。

### 6.2 计划详情中的复盘状态

| `reviewStatus` | 展示 |
| --- | --- |
| `NOT_DUE` | 考试尚未结束 |
| `PENDING` | 待填写考后复盘 |
| `COMPLETED` | 已有复盘，可查看或编辑 |
| `UNKNOWN` | 考试时间待定，可在实际考完后主动确认并复盘 |
| `NEEDS_CONFIRMATION` | 学校当前列表未返回该考试，需确认实际情况 |
| `DISABLED` | 计划已取消且无既有复盘 |

状态基于上次成功获取的考试快照，并不后台轮询学校。考试安排可能变化时，前端提供“更新考试安排”，调用 `sync-exam`。

## 7. 学习待办

`GET /api/app/study/todos?page=1&pageSize=20` 返回 `{page,pageSize,total,items:[Todo]}`，按到期时间、稳定 ID 排序。

| 字段 | 含义 |
| --- | --- |
| `id` | 稳定字符串，`session:时段ID` 或 `review:计划ID` |
| `type` | `STUDY_SESSION/EXAM_REVIEW` |
| `planId/sessionId` | 跳转参数；复盘待办 `sessionId=null` |
| `title` | 学习时段标题或“课程名：考后复盘” |
| `dueAt` | 学习时段开始时间，或考试结束时间 |
| `state` | `PENDING/OVERDUE`；未完成时段到结束时间后为 OVERDUE |
| `target` | `STUDY_SESSION/STUDY_REVIEW`，前端据此打开对应详情 |

生成规则：

1. ACTIVE 计划下所有 PLANNED 时段作为学习待办，包括未来时段；完成、取消后消失。
2. 非取消计划，考试来源可见、已到结束时间且尚无复盘时，出现一条复盘待办。计划即使 COMPLETED，仍可有复盘待办。
3. 未知考试时间、学校列表缺失的考试不自动生成“已考完”待办，保留详情中的确认入口。
4. 待办按数据库当前状态动态查询；重复请求不会插入重复提醒。保存复盘后对应待办立即消失。

本批提供独立学习待办 API，未自动并入现有 PDM 学校待办、AI 待办、首页角标或消息未读数量。前端汇总时分来源处理；“完成学习”“已读通知”“提交学校 PDM 目标”不是同一状态。暂不接厂商后台推送。

## 8. 错误与前端处理

| HTTP | code | 原因与处理 |
| --- | --- | --- |
| 400 | `COMMON_400` | 参数、日期、时间、节次、目标分或请求体非法；显示 message，保留表单 |
| 401 | `AUTH_401` | 平台登录失效，走平台登录 |
| 401 | `JW_401_02` | 学校读取或筛选校验需要重新教务认证；保留平台登录与本地内容 |
| 403 | `AUTH_403` | 学校查询不支持当前身份 |
| 404 | `STUDY_404_01` | 考试、计划或其子记录不存在，或不属于当前用户/教务账号 |
| 409 | `STUDY_409_01` | 当前状态不允许，如考试未结束、计划已取消、还有未处理学习时段 |
| 409 | `STUDY_409_02` | 幂等标识内容冲突、同考试重复计划、版本已更新；刷新或打开已有计划 |
| 409 | `STUDY_409_03` | 教室上下文未齐；先获取 context、补齐并保存时段 |
| 502 | `JW_502_01` | 学校不可用，保留本地数据，允许重试 |

原始请求体或日期格式解析错误返回 400。不要对所有 401 统一清平台 Token。不要把 409 自动重发为不同幂等标识，避免重复创建。

## 9. 前端调用顺序

1. 考试筛选调用原接口；考试列表改用 `/api/app/study/exams` 获取可关联 ID。
2. 点击“加入复习计划”，`planId` 已有值则打开现有计划；否则创建并进入详情。
3. 添加学习时段；可先保存日期时刻，再补校区、教室学期、教学周和节次。
4. 点击“去自习”读取 classroom-context；缺参数时让学生确认，保存后查询 classrooms。
5. 完成学习后更新时段状态，再刷新计划详情和学习待办。
6. 考试结束后，从学习待办或计划详情进入复盘；保存后刷新详情和待办。
7. 当学校会话失效时保留本地学习内容，用户重新认证后继续学校查询。

## 10. 迁移、验证和交付边界

新增 Flyway `V110__study_exam_review_chain.sql`，创建 `study_exam_snapshot/study_plan/study_session/study_review` 四表。既有学校查询接口字段不变，本批不调整 PDM 学校数据表或接口语义。

本轮使用独立 H2 MySQL 模式数据库执行完整迁移和接口测试，学校网络部分分别使用 Mock 服务边界和本地 HTTP 学校格式报表；后者实际经过教务 HTTP 传输、HTML 解析和空教室查询适配器。不能据此声称真实学校非空考试已经验收。

源码与测试落地后，运行中的本地后端需要加载新构建及 V110 才能联调；源码变更不会自动更新当前进程。生产部署、真实学校账号联调和 App 前端接入不属于本次执行结果。测试结果和构建状态见同批验收记录。
