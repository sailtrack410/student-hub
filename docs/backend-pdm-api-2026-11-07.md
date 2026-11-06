# PDM 导入与展示接口

已实现链接导入、连接管理、成长概览、待办、通知、日/月/周目标总结、导师评价、学期目标及成果查询。接口均要求“码上办”的登录态，不核对连接的 PDM 账号是否属于本人，不修改平台身份。

本次已完成后端接口、真实学校读取验证及 App 前端页面接入（含“我的 → PDM 连接”“首页 PDM 成长与待办摘要”“办事 → 我的待办”“消息 → PDM 通知”与“PDM 成长”完整档案页），尚未部署线上。没有提供向学校提交目标、总结或已读状态的写接口。

## 前端页面入口与操作布局

| 内容 | 入口位置 | 用户操作 |
| --- | --- | --- |
| **PDM 链接导入** | **我的 → PDM 连接** (`pdm_connection_page.dart`) | 粘贴链接、查看连接账号、重新导入、跨账号替换确认、解除连接 |
| **本学期目标待提交** | **办事 → 我的待办** (`my_requests_page.dart` / `pdm_todo_list_page.dart`) | 查看待办 → 进入学期目标查看详情 → 提示前往钉钉 PDM 学生端填写提交 |
| **其他目标、总结待填写** | **办事 → 我的待办** | 查看事项状态和对应操作入口（按 `action.target` 跳转） |
| **学校公告、导师评价、审核结果** | **消息 → PDM 通知** (`notification_center_page.dart` / `pdm_notification_list_page.dart`) | 查看未读数量、纯文本通知详情、本地幂等标记已读 |
| **目标完成率、导师、学分、能力、成果、毕业进度** | **PDM 成长** (`pdm_growth_page.dart`) | 查看成长概览、学期目标、周/月/日目标总结及导师反馈、成长成果 |
| **考证、竞赛、实践、毕业材料等具体办理事项** | **办事 → 服务大厅** (`service_hall_page.dart`) | 查看指南、材料、时间和申请入口 |

首页（`home_page.dart`）只做摘要和快捷入口：
- 已连接 PDM 时展示紧凑卡片（学分摘要、导师姓名、待办提醒、未读通知入口），点击分别进入“PDM 成长”“我的待办”或“PDM 通知”；
- 消息总角标叠加平台未读数与 PDM `notifications.unreadCount`；
- 待办数量与通知未读数量分开计算，标记通知已读不会完成目标待办。

## 调用顺序

1. 登录平台，取得平台 `accessToken`。
2. `POST /api/app/pdm/import` 导入完整 PDM 学生链接，展示返回的 `account`。另一账号替换需要显式 `replace=true`。
3. `GET /api/app/pdm/overview` 展示首页摘要；`GET /todos` 接入办事待办，`GET /notifications` 接入成长通知。
4. 成长页面使用 `/records`、`/records/{recordId}`、`/term-options`、`/term-goal` 和 `/achievements`。
5. 用户刷新使用 `POST /sync`；遇到 `PDM_401_01` 引导重新导入，不要因此清除平台登录态。

请求头统一为 `Authorization: Bearer <平台accessToken>`。PDM Token 只放在导入请求正文的 URL 中，不作为平台请求头，不使用查询参数传给本系统。

## 通用响应

沿用项目 `Result<T>`：`success、code、message、data、timestamp`。成功业务码为 `OK`。下文的响应字段均位于 `data` 内。

展示数据通常再包一层：

```json
{
  "source": "PDM",
  "syncedAt": "2026-11-07T00:00:00Z",
  "content": {}
}
```

`source` 固定 `PDM`；时间戳为 ISO 8601 UTC，前端按用户时区显示。日期、原始状态、完成率保留学校语义；总结的 `finishRate=0.9` 表示 90%，不要再次当作 0.9%。学校返回 `null` 时保留 null，不冒充数据读取失败或已完成。

## 连接管理

| 方法 | 路径 | 作用 |
| --- | --- | --- |
| POST | `/api/app/pdm/import` | 解析并校验链接、加密保存凭证 |
| GET | `/api/app/pdm/connection` | 查询本地连接状态和连接账号，不触发学校请求 |
| DELETE | `/api/app/pdm/connection` | 删除本地连接、凭证、通知已读及记录引用，不退出学校会话 |
| POST | `/api/app/pdm/sync` | 强制更新概览基础数据，返回与 overview 相同结构 |

导入 JSON：

```json
{
  "url": "https://pdm.mycc.edu.cn/pdm/pdmui/student/mb/index.html?Authorization=TOKEN#/home",
  "replace": false
}
```

`TOKEN` 是接口格式说明，不是可登录凭证。只接受 HTTPS、指定域名、学生端路径和唯一的 Authorization 查询参数；只向后端配置的固定学校地址请求，不跟随用户提供的任意 URL 或上游重定向。解码 JWT 只检查格式，身份来自学校资料接口验证，不根据 JWT 声明自行绑定。

导入和 connection 的返回字段：

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `status` | string | `DISCONNECTED / CONNECTED / REAUTH_REQUIRED / UNAVAILABLE` |
| `source` | string | PDM |
| `account` | object/null | `pdmUserId, studentNo, name, className, gradeNo, academicYear, academicYearName, term, graduated` |
| `identityVerified` | boolean | 当前固定 false：未做与平台用户的本人身份核验 |
| `connectedAt` | timestamp/null | 本次导入时间 |
| `lastValidatedAt` | timestamp/null | 最近一次成功导入或完整概览同步的验证时间 |
| `lastSyncedAt` | timestamp/null | 最近一次完整概览基础数据同步时间，不代表所有历史与成果均已刷新 |
| `expiresAt` | timestamp/null | 当前无法确定，返回 null，不代表永不过期 |

同账号重新导入可直接刷新凭证；不同账号缺少 `replace=true` 返回 409，保留旧连接。新凭证无效或上游故障也不会破坏旧连接。跨账号替换会清理旧记录引用和本地已读；同账号重新导入保留该账号的本地已读。

## 首页概览和办事待办

### GET `/api/app/pdm/overview`

可选 `refresh=false`；true 强制向学校刷新。`content`：

| 字段 | 内容 |
| --- | --- |
| `connection` | 上述连接状态 |
| `mentor` | `tutorNo, name, avatar`；无导师或导师查询不可用时为 null |
| `mentorStatus` | `BOUND` 已绑定、`UNBOUND` 未绑定、`UNAVAILABLE` 导师查询暂不可用 |
| `todos` | `pendingCount, completedCount, items` |
| `notifications` | `unreadCount, readScope, items` |
| `credits` | 学校学分对象：`pdmCredit`、`second`、`third` |

概览成功需要资料、待办通知、学分三个核心请求均成功；导师是独立可降级模块。导师接口成功返回 null、空对象或导师字段全空时，`mentor=null, mentorStatus=UNBOUND`；有完整导师编号和姓名时为 `BOUND`。导师接口超时、非成功响应或异常结构（含不完整导师资料）时，`mentor=null, mentorStatus=UNAVAILABLE`，不使用上次的导师资料冒充当前结果。其他内容仍正常返回，连接保持 CONNECTED；`/todos`、通知列表/详情/已读与 `/sync` 同样不会被导师模块故障阻断。

导师接口 HTTP 401 或业务 code=401 不降级：整个请求返回 PDM_401_01，并清理凭证和缓存，转为 REAUTH_REQUIRED。核心请求失败仍返回 502 并标记连接 UNAVAILABLE。

概览基础数据（含导师状态）缓存默认 60 秒，按平台用户和每次导入版本隔离；`refresh=true` 或显式同步绕过缓存，可重试暂不可用的导师信息。上游超时仍需等待配置的请求超时（默认 12 秒），降级不等于立即返回。

### GET `/api/app/pdm/todos`

可选 `refresh=false`。`content`：

```json
{
  "pendingCount": 1,
  "completedCount": 0,
  "items": [
    {
      "id": "稳定的SHA256标识",
      "upstreamId": null,
      "title": "本学期目标待提交",
      "description": "本学期目标待提交",
      "type": "96",
      "businessId": null,
      "status": "PENDING",
      "priority": null,
      "dueDate": null,
      "createdAt": null,
      "action": {"target": "PDM_TERM_GOAL", "parameters": {}}
    }
  ]
}
```

学校当前存在 `id=null` 的学期待办，因此不能直接用上游 id 作页面 key。适配层提供稳定字符串 id 并去重；只有学校 `completedFlag=1` 才算完成，其余为 PENDING。没有截止日期就显示“待处理”，不能自行标为“今日截止”。

`action` 是应用导航提示，不带凭证或可直接登录的链接：

| target | parameters | 前端行为 |
| --- | --- | --- |
| `PDM_TERM_GOAL` | 空 | 打开学期目标，调用 `/term-goal` |
| `PDM_RECORDS` | `period=MONTH, kind=PLAN/SUMMARY` | 打开月目标或总结列表 |
| `PDM_MENTOR` | 空 | 打开成长页导师区域 |
| `PDM_HOME` | 空 | 未识别类型回到成长概览，不猜测提交地址 |
| `PDM_NOTIFICATION` | `id` | 打开通知详情 |

学校的“今日待办”是上游待办集合名称，不代表所有记录都在今天截止。

## 消息通知

| 方法 | 路径 | 作用 |
| --- | --- | --- |
| GET | `/api/app/pdm/notifications?refresh=false` | 返回 `Data<Notices>` |
| GET | `/api/app/pdm/notifications/{notificationId}` | 返回单个 Notice，不自动标已读 |
| POST | `/api/app/pdm/notifications/{notificationId}/read` | 本地幂等标已读，成功 data=null |

Notices 包含 `unreadCount、readScope、items`。Notice 包含 `id、upstreamId、title、description、type、businessId、read、upstreamReadState、priority、createdAt、action`。

`readScope=LOCAL_WITH_UPSTREAM_STATE`：学校 readState=1 或本地已读均算已读。本地记录按“平台用户＋PDM账号＋通知id”隔离，不会向 PDM 写回。点击通知与完成待办是两回事，标记已读不改变待办数量。

通知内容是外部文本；前端按纯文本展示，不能直接通过 WebView/HTML 注入渲染。第一版详情使用学校待办聚合接口提供的标题和描述，未宣称取得所有公告的附件或富文本详情。

## 目标、总结、导师反馈

### GET `/api/app/pdm/records`

| 参数 | 默认 | 规则 |
| --- | --- | --- |
| `period` | WEEK | DAY/WEEK/MONTH；学校枚举分别为 1/2/3 |
| `page` | 1 | 1..10000 |
| `pageSize` | 20 | 1..100 |
| `startDate` | 无 | 可选 YYYY-MM-DD |
| `endDate` | 无 | 可选 YYYY-MM-DD，不能早于 startDate |

返回 `Data<Records>`，content 为 `period、page、pageSize、total、items`。items 保留学校列表字段：`id、startDate、endDate、finishRate、state、reviewState、planState、planStateName、weekPlanState、weekSummaryState、plans、submitTime` 等。学校分页原结构为 rows/total，本接口统一映射为 items/total。

### GET `/api/app/pdm/records/{recordId}`

`period` 默认 WEEK；`kind` 默认 SUMMARY，只允许 PLAN 或 SUMMARY。须先加载该账号当前连接的列表，再使用列表返回的 id；不接受任意外部记录 id，也不让客户端指定其他学生学号。替换/重新导入后需重新加载列表。

返回 `Data<JsonNode>`：

```json
{
  "period": "WEEK",
  "kind": "SUMMARY",
  "detail": {"id": "学校记录id", "finishRate": 0.9, "summary": "总结正文"},
  "mentorReviews": [],
  "mentorReviewsStatus": "EMPTY"
}
```

PLAN 详情包含项目与目标内容；SUMMARY 包含完成率、总结、成绩、成果、细项和状态。导师反馈返回 `tutorNo、tutorName、summaryMonth、guideFlag、guideFlagName、summary、state、recordKind、recordKindName、createTime` 等。

周计划评价类型为 2、周总结为 5；月计划为 3、月总结为 6。新增 `mentorReviewsStatus`，原 `detail` 和 `mentorReviews` 字段不变：

| 状态 | 含义与页面处理 |
| --- | --- |
| `AVAILABLE` | 已读取到导师评价，按原数组展示 |
| `EMPTY` | 评价接口成功返回 null 或空数组；显示“暂无导师评价” |
| `UNAVAILABLE` | 评价接口故障、超时或结构异常；数组为空，但详情正常展示，评价区域可重试 |
| `NOT_SUPPORTED` | 日记录暂不调用未经确认的导师评价类型，数组为空；隐藏评价入口 |

当前未绑定导师也继续查询周/月记录的历史评价，不丢弃已有反馈。导师评价接口 HTTP 401 或业务 code=401 仍令整个请求返回 PDM_401_01；记录详情自身故障仍返回错误，不伪装为空详情。

前端可将 `mentorStatus=UNBOUND` 显示为“暂未绑定导师”，隐藏依赖当前导师的联系入口，保留目标、总结、学分、待办和通知；`UNAVAILABLE` 显示“导师信息暂不可用”并提供刷新，不引导重新绑定。无导师不代表待办完成，学校返回的导师相关待办/通知仍保留。上游字段不完全统一，前端按 kind 区分展示，不将只读标记理解为本系统已支持写入。

### 学期目标

- `GET /api/app/pdm/term-options`：返回学校学年学期选项原始结构，统一 Data 包装。
- `GET /api/app/pdm/term-goal?academicYear=2026&termType=0`：参数可选，缺省使用导入时验证的当前学年学期；返回 Data 包装的目标对象，未填写为 `content=null`。

学校学期代码直接取选项或账号资料，不由本地日期推算。当前未提供独立的学期总结接口。

## 成长成果

### GET `/api/app/pdm/achievements`

返回 `Data<Achievements>`：

| 字段 | 学校内容 |
| --- | --- |
| `credits` | `pdmCredit.required/completed/remaining`、二三课堂学分 |
| `abilities` | 五维能力 `category/categoryName/score/sortOrder` |
| `statistics` | 成果分类、数量、名称、图标 |
| `assessment` | 综合评价、等级、评价说明和维度 |
| `graduation` | 开题、初稿、终稿进度及记录 |
| `employment` | 就业信息；当前真实账号为空 |
| `capProjects` | `assistantList/foundingList/experimentalClassList`；当前真实账号为空列表 |

该接口实时读取多个学校接口，不使用 overview 的缓存。所有请求成功才返回；就业 null、空成果数组属于正常学校空态。

## 错误与状态

| HTTP | code | 处理 |
| --- | --- | --- |
| 401 | AUTH_401 | 平台未登录 |
| 400 | COMMON_400 / PDM_400_01 | 导入格式、日期、分页、period/kind等参数不合法 |
| 409 | PDM_409_01 | 未导入；展示连接入口 |
| 409 | PDM_409_02 | 替换需明确确认或并发连接已变化 |
| 401 | PDM_401_01 | 学校凭证失效；状态 REAUTH_REQUIRED，清理密文和缓存，保留连接账号资料；重新导入 |
| 502 | PDM_502_01 | 核心学校请求故障、超时、异常结构、非成功业务码或重定向；连接状态 UNAVAILABLE，保留凭证；导师信息/评价的同类错误仅使对应模块 UNAVAILABLE |
| 503 | PDM_503_01 | CONFIG_SECRET_KEY 未配置，不能加密托管凭证 |
| 404 | PDM_404_01 | 非当前账号列表记录或通知不存在 |

学校可能 HTTP=200、业务 code=401；适配层同时校验两层状态。无效新链接不覆盖旧连接。暂时故障后完整概览同步成功可恢复 CONNECTED。

## 配置、存储与运行

使用现有 `CONFIG_SECRET_KEY` 加密能力，AES-GCM 且 AAD 绑定用户与连接版本；不新增明文 Token 字段。测试环境已有测试密钥，开发/生产需配置自己的有效密钥。

可覆盖的 Spring 配置：

| 配置 | 默认 |
| --- | --- |
| `studenthub.pdm.base-url` | `https://pdm.mycc.edu.cn` |
| `studenthub.pdm.connect-timeout-seconds` | 5 |
| `studenthub.pdm.read-timeout-seconds` | 12 |
| `studenthub.pdm.cache-seconds` | 60，生效范围 0..300 |

base-url 只允许由服务端配置；生产使用学校 HTTPS 地址，HTTP 仅允许本机测试替身。禁止重定向、限制单响应 2 MiB，不记录 PDM Token、请求 URL 或原始个人响应。

Flyway 新增 V107：`pdm_connection、pdm_notification_read、pdm_record_ref`。平台用户只保留一个当前连接；不限制不同平台用户导入同一个 PDM 账号。历史详情用当前连接已返回的列表引用约束访问范围，不修改账号身份认证和学校官方数据。

## 验证与复现

离线自动化：

```sh
./mvnw -q -Dtest='PdmIntegrationTest,PdmLinkParserTest,PdmRouteProbeTest' test
```

真实学校联调（隔离 H2，读取调用，不启动现有开发后端）：将完整用户授权链接存入权限 0600 的临时文件后执行：

```sh
./mvnw -q -Dtest=PdmLiveIntegrationTest -Dpdm.live.url-file=/absolute/path/to/private-link-file test
```

该测试用 test profile 登录本地测试用户，经过实际 Controller/Service/数据库/加密/HTTP 客户端完成导入和读取；已读标记只写隔离 H2，末尾解除本地连接。默认不启用真实测试，不把 Token 写进仓库、报告或响应日志。

证据：`artifacts/pdm-api-20261107/VERIFICATION.txt` 保存命令、原样 stdout/stderr、退出状态、哈希及基线/修改/回滚结果。真实学校内容不写测试快照，日志仅保留 HTTP/业务码、数量和布尔结果。

Evidence → Finding → Path：基线探针证明原路由 404；隔离学校替身验证输入、加密、状态机和隔离；真实测试经本系统导入接口取得成功连接，再逐项调用展示接口；据此确认后端导入到数据返回链路可用，不据此宣称 App 页面或生产已上线。
