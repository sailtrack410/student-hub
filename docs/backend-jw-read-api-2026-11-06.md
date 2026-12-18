# 考试安排与空教室：前端接口文档

版本：2026-11-06。供 App 前端按当前后端实现开发，前端完成后再做真实账号联调。

本文包含 4 个已实现的只读 GET 接口。后台源码及自动化测试已完成；本地运行的服务尚未重启，线上尚未部署本批接口。页面开发可先使用本文示例作为 Mock 数据，联调时再切换已更新的后端地址。

## 1. 快速接入

### 1.1 地址与认证

请求地址为“后端根地址 + 完整接口路径”。根地址不带 `/api`，例如本机开发服务 `http://127.0.0.1:9000`；Android 模拟器访问开发机通常使用 `http://10.0.2.2:9000`，实际以测试环境配置为准。

四个接口均要求平台登录，并使用当前用户已认证的学生教务会话。前端只传平台 Token，不传学校 Cookie、学校密码、学号或用户 ID。

```http
GET /api/app/exams/filters HTTP/1.1
Authorization: Bearer TOKEN
Accept: application/json
```

`TOKEN` 是当前平台登录的 accessToken。GET 请求无 JSON 请求体，所有筛选参数放在 URL query 中。可选参数未选择时直接省略，不要发送字符串 `null`、`undefined` 或 `全部`。

### 1.2 接口一览

| 页面用途 | 方法 | 路径 |
| --- | --- | --- |
| 考试学期、轮次下拉 | GET | `/api/app/exams/filters` |
| 考试安排列表 | GET | `/api/app/exams` |
| 教室学期、校区、楼栋、类型下拉 | GET | `/api/app/classrooms/filters` |
| 空教室查询及分页 | GET | `/api/app/classrooms/empty` |

### 1.3 通用响应

以下各接口的响应示例都是完整的 `Result<T>` 包装。

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `success` | boolean | 成功为 true，失败为 false |
| `code` | string | 成功固定 `OK`；失败使用错误码表 |
| `message` | string | 成功外层固定 `success`；失败时为提示信息 |
| `data` | object 或 null | 成功时为业务对象；失败时为 null |
| `timestamp` | string | 服务器响应时间，ISO 8601 UTC，如 `2026-11-06T14:00:00Z`，可能带小数秒 |

各业务对象还包含 `source` 和 `syncedAt`：

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `source` | string | 当前固定 `KINGOSOFT` |
| `syncedAt` | string | 本份业务数据取得时间，ISO 8601 UTC；命中缓存时可能早于外层 `timestamp` |

所有数组无数据时返回 `[]`。下文标记 `可空` 的字段允许 null，前端也应兼容字段未提供。日期时间显示应按客户端时区转换，不能直接把 UTC 字符串当作北京时间。

文中的学期、校区、楼栋、课程和教室值用于说明结构，**示例不是当前账号的实时数据**。考试非空示例为模拟数据；前端请求时应使用筛选接口实际返回的 code。

## 2. 考试安排页面

### 2.1 获取考试筛选条件

`GET /api/app/exams/filters`

| Query 参数 | 类型 | 必填 | 缺省行为 |
| --- | --- | --- | --- |
| `semesterCode` | string | 否 | 取学校首个已发布考试学期 |

请求示例：`/api/app/exams/filters?semesterCode=20260`。

成功响应示例：

```json
{
  "success": true,
  "code": "OK",
  "message": "success",
  "data": {
    "semesterCode": "20260",
    "semesterName": "2026-2027学年第一学期",
    "availableSemesters": [
      {"code": "20260", "name": "2026-2027学年第一学期"}
    ],
    "availableRounds": [
      {"code": "1", "name": "2026-2027学年第一学期开学补考"}
    ],
    "source": "KINGOSOFT",
    "syncedAt": "2026-11-06T14:00:00Z"
  },
  "timestamp": "2026-11-06T14:00:01Z"
}
```

`data` 字段：

| 字段 | 类型 | 可空 | 含义 |
| --- | --- | --- | --- |
| `semesterCode` | string | 是 | 本次选中的学校学期码；未发布学期时为 null |
| `semesterName` | string | 是 | 本次选中的学期名称 |
| `availableSemesters` | Option[] | 否 | 学校已发布的考试学期 |
| `availableRounds` | Option[] | 否 | 所选学期的考试轮次；未发布时为空数组 |
| `source` | string | 否 | 数据来源 |
| `syncedAt` | string | 否 | 本份筛选数据取得时间 |

`Option` 结构统一为 `{ "code": string, "name": string }`。code 用于请求，name 用于显示。

学校学期码如 `20260`，末位 `0` 为第一学期、`1` 为第二学期。前端应原样传回筛选接口的 code，不根据当前日期自行生成学期，也不要传 `2026,0`。

### 2.2 查询考试安排

`GET /api/app/exams`

| Query 参数 | 类型 | 必填 | 缺省行为 |
| --- | --- | --- | --- |
| `semesterCode` | string | 否 | 学校首个已发布考试学期 |
| `round` | string | 否 | 所选学期首个已发布轮次 |

请求示例：`/api/app/exams?semesterCode=20260&round=1`。

成功响应示例（模拟非空考试，仅供前端开发）：

```json
{
  "success": true,
  "code": "OK",
  "message": "success",
  "data": {
    "semesterCode": "20260",
    "semesterName": "2026-2027学年第一学期",
    "round": "1",
    "roundName": "2026-2027学年第一学期开学补考",
    "isEmpty": false,
    "totalCount": 1,
    "exams": [
      {
        "courseCode": "C001",
        "courseName": "示例课程",
        "examDate": "2026-11-12",
        "examTime": "14:00-16:00",
        "location": "示例教学楼101",
        "seatNo": "27",
        "examType": "考试"
      }
    ],
    "role": "STUDENT",
    "message": "查询成功",
    "source": "KINGOSOFT",
    "syncedAt": "2026-11-06T14:00:00Z"
  },
  "timestamp": "2026-11-06T14:00:01Z"
}
```

`data` 字段：

| 字段 | 类型 | 可空 | 含义 |
| --- | --- | --- | --- |
| `semesterCode` | string | 是 | 选中的学期码 |
| `semesterName` | string | 是 | 选中的学期名称 |
| `round` | string | 是 | 选中的轮次 code |
| `roundName` | string | 是 | 选中的轮次名称 |
| `isEmpty` | boolean | 否 | 考试记录是否为空；JSON 字段名就是 `isEmpty` |
| `totalCount` | integer | 否 | 考试记录总数；本接口不分页 |
| `exams` | Exam[] | 否 | 完整考试列表 |
| `role` | string | 否 | 当前固定 `STUDENT` |
| `message` | string | 否 | 业务查询提示；与外层 `message` 不同，可用于空态显示 |
| `source` | string | 否 | 数据来源 |
| `syncedAt` | string | 否 | 本份考试数据取得时间 |

`Exam` 字段：

| 字段 | 类型 | 可空 | 含义及显示建议 |
| --- | --- | --- | --- |
| `courseCode` | string | 是 | 课程编号 |
| `courseName` | string | 否 | 课程名称 |
| `examDate` | string | 是 | 学校原文考试日期；不是保证统一格式的时间戳 |
| `examTime` | string | 是 | 学校原文考试时间，按文本显示 |
| `location` | string | 是 | 考试地点，可能含学校给出的待定说明 |
| `seatNo` | string | 是 | 座位号，按字符串保留 |
| `examType` | string | 是 | 考试方式或类型 |

日期、时间字段先按学校原文展示，不应强制解析成 Date 后再排序。列表顺序保留学校返回顺序；当前没有按日期筛选、排序或分页参数。学校未提供的字段可显示 `—`，不要补出虚假的地点或座位。

成功空结果示例：

```json
{
  "success": true,
  "code": "OK",
  "message": "success",
  "data": {
    "semesterCode": "20260",
    "semesterName": "2026-2027学年第一学期",
    "round": "1",
    "roundName": "2026-2027学年第一学期开学补考",
    "isEmpty": true,
    "totalCount": 0,
    "exams": [],
    "role": "STUDENT",
    "message": "2026-2027学年第一学期开学补考 暂无考试课程记录",
    "source": "KINGOSOFT",
    "syncedAt": "2026-11-06T14:00:00Z"
  },
  "timestamp": "2026-11-06T14:00:01Z"
}
```

三种成功空态均为 HTTP 200：

| 情况 | 关键字段 | `data.message` |
| --- | --- | --- |
| 学校未发布考试学期 | 学期、轮次字段均为 null，`exams=[]` | 暂无已发布的考试学期 |
| 学期已发布但未发布轮次 | 学期有值，轮次字段为 null，`exams=[]` | 该学期暂无已发布的考试轮次 |
| 轮次存在但账号没有考试 | 学期、轮次有值，`exams=[]` | 轮次名称 + 暂无考试课程记录 |

### 2.3 页面调用顺序

1. 进入页面先请求考试筛选条件，用后端返回的 `semesterCode` 作为选中学期。
2. `availableRounds` 有值时默认选择第一项，再携带学期和轮次查询考试列表。
3. 切换学期时清空旧轮次和旧列表，重新获取该学期的筛选条件，再查询新轮次。
4. 没有学期或轮次时可直接显示对应空态；如希望统一使用后端文案，也可省略对应参数调用考试安排接口。
5. 快速切换筛选条件时取消旧请求，或用请求序号忽略过期响应，避免旧学期的数据覆盖新选择。

## 3. 空教室页面

### 3.1 获取教室筛选条件

`GET /api/app/classrooms/filters`

| Query 参数 | 类型 | 必填 | 缺省行为 |
| --- | --- | --- | --- |
| `semesterCode` | string | 否 | 学校首个已发布的排课学期 |
| `campusId` | string | 否 | 学校首个返回的校区 |

请求示例：`/api/app/classrooms/filters?semesterCode=20260&campusId=01`。

成功响应示例：

```json
{
  "success": true,
  "code": "OK",
  "message": "success",
  "data": {
    "semesterCode": "20260",
    "semesterName": "2026-2027学年第一学期",
    "availableSemesters": [
      {"code": "20260", "name": "2026-2027学年第一学期"}
    ],
    "campus": {"code": "01", "name": "示例校区"},
    "campuses": [{"code": "01", "name": "示例校区"}],
    "buildings": [{"code": "B1", "name": "示例教学楼"}],
    "roomTypes": [{"code": "T1", "name": "普通教室"}],
    "sectionNumbers": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
    "source": "KINGOSOFT",
    "syncedAt": "2026-11-06T14:00:00Z"
  },
  "timestamp": "2026-11-06T14:00:01Z"
}
```

`data` 字段：

| 字段 | 类型 | 可空 | 含义 |
| --- | --- | --- | --- |
| `semesterCode` | string | 是 | 当前选中的学校学期码 |
| `semesterName` | string | 是 | 当前学期名称 |
| `availableSemesters` | Option[] | 否 | 可查询学期，与考试页面的已发布学期列表可能不同 |
| `campus` | Option | 是 | 当前选中校区，无校区时为 null |
| `campuses` | Option[] | 否 | 学校校区列表 |
| `buildings` | Option[] | 否 | 当前校区楼栋列表；切换校区必须重新获取 |
| `roomTypes` | Option[] | 否 | 学校教室类型列表 |
| `sectionNumbers` | integer[] | 否 | 当前可选小节，1–12；不是“第几大节” |
| `source` | string | 否 | 数据来源 |
| `syncedAt` | string | 否 | 本份筛选数据取得时间 |

`campusId` 是学校校区 code，不能直接使用平台自己的校区 ID。页面“全部楼栋”“全部类型”是前端额外选项，其请求值应省略；不要发送 `0`、`all` 等自定义编码。

### 3.2 查询空教室

`GET /api/app/classrooms/empty`

| Query 参数 | 类型 | 必填 | 默认值 / 规则 |
| --- | --- | --- | --- |
| `semesterCode` | string | 否 | 学校首个已发布学期，建议显式传入当前选择 |
| `campusId` | string | 否 | 学校首个校区，建议显式传入当前选择 |
| `buildingId` | string | 否 | 全部楼栋；指定时必须属于所选校区 |
| `week` | integer | **是** | 1–53，学期教学周次，没有默认值 |
| `weekday` | integer | **是** | 1–7，周一至周日，没有默认值 |
| `sections` | string | 否 | 缺省或空白表示全部 12 小节；如 `1-2,3-4`、`1,2,5` |
| `roomType` | string | 否 | 全部类型；指定时使用 `roomTypes[].code` |
| `minCapacity` | integer | 否 | 1–10000，最小容量，未传不限制 |
| `includeNonClassrooms` | boolean | 否 | 默认 false；需要查看场地等地点时传 true |
| `page` | integer | 否 | 默认 1，范围 1–100000，从 1 开始 |
| `pageSize` | integer | 否 | 默认 20，范围 1–100 |

请求示例：`/api/app/classrooms/empty?semesterCode=20260&campusId=01&week=9&weekday=5&sections=1-2&page=1&pageSize=20`。

节次按逗号和连字符解析，自动排序并去重。例如 `2,1-2` 与 `1,2` 得到相同的 `[1,2]`。不支持中文逗号、`第1节`、倒序区间 `4-1` 或超过 12 的节次。

**前端清空节次选择时应阻止查询，或明确显示“全天”。不要把空数组直接拼成空字符串后发出，否则后端会按全部 12 小节查询。**

本接口没有返回“当前教学周”，也没有按公历日期查询的参数。第一版应让用户选择周次；如前端展示日期，需要另有可靠的学期校历依据，不能按当前月份猜周次。`weekday` 的 1 是周一，注意 Dart/JavaScript 星期编号差异。

成功响应示例（数量经过简化，供前端 Mock）：

```json
{
  "success": true,
  "code": "OK",
  "message": "success",
  "data": {
    "semesterCode": "20260",
    "semesterName": "2026-2027学年第一学期",
    "campus": {"code": "01", "name": "示例校区"},
    "building": null,
    "week": 9,
    "weekday": 5,
    "sections": [1, 2],
    "allDayFree": false,
    "upstreamTotal": 3,
    "excludedNonClassrooms": 1,
    "total": 2,
    "page": 1,
    "pageSize": 20,
    "rooms": [
      {"roomName": "示例教学楼101", "campusName": "示例校区", "type": "普通教室", "capacity": 60, "physicalRoom": true},
      {"roomName": "示例教学楼102", "campusName": "示例校区", "type": "普通教室", "capacity": 120, "physicalRoom": true}
    ],
    "source": "KINGOSOFT",
    "syncedAt": "2026-11-06T14:00:00Z"
  },
  "timestamp": "2026-11-06T14:00:01Z"
}
```

`data` 字段：

| 字段 | 类型 | 可空 | 含义 |
| --- | --- | --- | --- |
| `semesterCode` | string | 否 | 本次实际查询的学期码 |
| `semesterName` | string | 否 | 学期名称 |
| `campus` | Option | 否 | 本次实际查询的校区 |
| `building` | Option | 是 | 所选楼栋；查询全部楼栋时为 null |
| `week` | integer | 否 | 查询周次 |
| `weekday` | integer | 否 | 查询星期，1–7 |
| `sections` | integer[] | 否 | 实际查询的小节，已排序去重 |
| `allDayFree` | boolean | 否 | 此次查询覆盖全部 12 小节时为 true |
| `upstreamTotal` | integer | 否 | 学校报表全部打印页解析并去重后的条数，在本地过滤之前计算 |
| `excludedNonClassrooms` | integer | 否 | 因排除场地、虚拟地点等而移除的条数；includeNonClassrooms=true 时为 0 |
| `total` | integer | 否 | 地点、容量过滤后的总条数，在分页之前计算；页面总数使用此值 |
| `page` | integer | 否 | 当前页码 |
| `pageSize` | integer | 否 | 当前每页条数 |
| `rooms` | Room[] | 否 | 当前页的教室记录 |
| `source` | string | 否 | 数据来源 |
| `syncedAt` | string | 否 | 完整基础教室数据取得时间 |

`Room` 字段：

| 字段 | 类型 | 可空 | 含义 |
| --- | --- | --- | --- |
| `roomName` | string | 否 | 学校原文教室名称；当前没有独立 roomId |
| `campusName` | string | 否 | 学校校区名称 |
| `type` | string | 否 | 教室类型名称，不是 roomType 查询 code |
| `capacity` | integer | 否 | 学校登记容量 |
| `physicalRoom` | boolean | 否 | 是否通过当前地点过滤规则；不代表现场开放 |

默认排除教室类型为“场地”，以及名称包含“平台、校外实践、线上、网络课程、虚拟”的地点。容量过滤在后端对完整查询结果执行，容量大于 100 的教室仍可返回。

`total` 不一定等于 `upstreamTotal - excludedNonClassrooms`，因为还可能应用 `minCapacity`。查询返回空页时 `rooms=[]`；如果 `total>0`，应检查当前页是否超出范围，而不是显示“没有空教室”。

空闲仅表示指定学期、周次、星期及节次无排课，**不保证开放、可进入、可预约或允许自习**。`allDayFree=true` 仅表示此次覆盖全部 12 小节，不表示全天 24 小时开放。

### 3.3 页面调用顺序与分页

1. 进入页面先请求教室筛选条件，采用返回的学期和校区。没有可查询学期或校区时显示不可查询状态，不继续提交空教室查询。
2. 楼栋与类型默认“全部”；用户选择周次、星期和节次后查询第一页。
3. 切换校区时清空楼栋选择，调用筛选接口获取该校区楼栋，再查询第一页。
4. 改变学期、校区、楼栋、周次、星期、节次、类型、容量或地点开关后，重置 `page=1` 并替换旧列表。
5. 加载下一页沿用全部筛选参数和 pageSize，只增加 page。可用 `page * pageSize < total` 判断是否还有下一页；这是前端计算值，响应中没有 hasNext。
6. 接收下一页前核对当前筛选条件，避免旧请求结果混入新列表。同一组筛选内可用“校区名 + 类型名 + 教室名”作为临时列表 key，不作为永久教室 ID。

## 4. 错误处理与教务重新认证

### 4.1 HTTP 状态与业务码

| HTTP | `code` | 原因 | 前端处理 |
| --- | --- | --- | --- |
| 400 | `COMMON_400` | 参数类型、范围或格式非法；选项不在学校已发布列表中 | 显示 message；如果选项失效，重新加载筛选条件并清除无效选择 |
| 401 | `AUTH_401` | 平台 Token 缺失或无效 | 使用现有平台登录流程 |
| 401 | `JW_401_02` | 未绑定教务、教务会话过期或学校返回登录页 | 引导教务认证；不要因此清除平台登录 Token |
| 403 | `AUTH_403` | 当前教务身份不支持，本批仅支持学生 | 显示不支持状态，不循环重试 |
| 502 | `JW_502_01` | 学校超时、异常状态或响应无法解析 | 显示暂时不可用，允许用户重试；不要当成正常空列表 |
| 404 | `COMMON_404` | 当前后端没有该路由，例如环境尚未更新 | 核对部署版本和 API 根地址；不要引导用户重新绑定教务 |

教务失效响应示例：

```json
{
  "success": false,
  "code": "JW_401_02",
  "message": "教务认证已失效，请重新认证",
  "data": null,
  "timestamp": "2026-11-06T14:00:01Z"
}
```

请求失败时保留已选择的筛选条件。列表可以保留旧结果并显示错误状态，但不要让旧结果看起来像本次查询成功的数据。网络断开、客户端超时等可能收不到 JSON 响应，需要由网络层单独处理。

### 4.2 复用现有教务认证流程

| 顺序 | 接口 | 用途 |
| --- | --- | --- |
| 1 | `GET /api/app/jw/status` | 读取 `data.status`：UNBOUND、AUTHENTICATED、EXPIRED，以及 identityKind |
| 2 | `GET /api/app/jw/captcha` | 获取 `data.uid`、`data.imageBase64`，展示验证码 |
| 3 | `POST /api/app/jw/auth` | 提交 `ssoAccount`、`password`、`captchaUid`、`captchaCode` |
| 4 | 重新请求当前页面筛选条件及列表 | 认证成功后恢复刚才的查询 |

上述接口沿用现有实现，验证码 uid 必须原样回传，captchaCode 为算术题答案。认证完成后可能切换平台学生/教师身份，应复用项目已有身份刷新逻辑。四个新查询接口不会自动重新登录学校，也不会要求前端携带学校 Cookie。

全局 401 拦截器必须先区分业务 code：`JW_401_02` 走教务认证，`AUTH_401` 走平台登录；不要对所有 401 统一退出平台账号。

## 5. 加载、刷新与缓存

| 页面状态 | 触发 | 建议行为 |
| --- | --- | --- |
| 筛选条件加载中 | 首次进入、切换学期或校区 | 禁止提交依赖未完成筛选的请求 |
| 列表查询中 | 首次检索或改变条件 | 防重复提交；忽略旧请求响应 |
| 正常空态 | 成功且考试 isEmpty=true，或教室 total=0 | 显示对应空态 |
| 教务未认证/已失效 | `JW_401_02` | 展示教务认证入口 |
| 学校异常 | `JW_502_01` | 错误状态和重试入口 |
| 加载更多失败 | 下一页失败 | 保留现有页，重试同一页，不跳页 |

服务端按用户、学校会话与筛选参数缓存，TTL 5 分钟。刷新页面或下拉刷新可能仍命中缓存；当前没有 `forceRefresh` 或清缓存参数，不要给 URL 加随机参数来假设已绕过缓存。

分页、最小容量和地点开关在完整基础数据上计算。切换这些参数时，`syncedAt` 可能不变。学校异常不会被缓存为成功空结果；重新认证后的学校会话也不会复用旧会话的数据。

## 6. 联调请求示例

下面为 shell/curl 示例。先通过测试环境已有登录流程取得平台 accessToken，在当前终端设置 `API_BASE_URL` 和 `TOKEN`，不要把真实 Token 提交进代码仓库。`API_BASE_URL` 是根地址，不包含 `/api`。这组命令只执行四个查询，不会修改学校数据。

```bash
: "${API_BASE_URL:?请设置已更新后端的根地址}"
: "${TOKEN:?请设置平台accessToken}"

curl --silent --show-error --get "${API_BASE_URL}/api/app/exams/filters" \
  --header "Authorization: Bearer ${TOKEN}" \
  --data-urlencode 'semesterCode=20260'

curl --silent --show-error --get "${API_BASE_URL}/api/app/exams" \
  --header "Authorization: Bearer ${TOKEN}" \
  --data-urlencode 'semesterCode=20260' \
  --data-urlencode 'round=1'

curl --silent --show-error --get "${API_BASE_URL}/api/app/classrooms/filters" \
  --header "Authorization: Bearer ${TOKEN}"

curl --silent --show-error --get "${API_BASE_URL}/api/app/classrooms/empty" \
  --header "Authorization: Bearer ${TOKEN}" \
  --data-urlencode 'week=9' \
  --data-urlencode 'weekday=5' \
  --data-urlencode 'sections=1-2' \
  --data-urlencode 'page=1' \
  --data-urlencode 'pageSize=20'
```

示例中的学期和轮次需替换成目标账号筛选接口当前发布的值。真实联调先查筛选条件，再查询列表；不要把样例值写死进 App。

## 7. 已验证内容与最后联调范围

39 项自动化测试已通过，包括四接口本地集成、会话与参数错误、缓存隔离、过滤分页、上游传输、教务认证及课表回归。四接口的 200 验证使用本地 HTTP 上游和已采集的学校样本，尚未完成本批接口的实时学校账号联调。

学校空教室真实样本共有 3 个打印页、14 组，解析得到 121 条地点，默认排除 16 条后为 105 间；该数字只对应采样条件，不是页面应固定显示的数量。真实考试空态已验证，非空考试目前仅模拟表格验证。

前端完成后按以下顺序联调：

1. 更新约定测试环境的后端，确认四路由已可用。
2. 用真实学生账号认证教务，验证考试筛选和当前已发布轮次的空态；有考试安排的账号补验非空字段和学校表头。
3. 验证空教室不同校区、楼栋、周次、星期、节次、容量、分页及地点开关。
4. 验证平台登录失效、教务失效、学校异常、空列表、快速切换条件及下一页失败重试。

实现与证据对应关系（Evidence → Finding → Path）：

| 证据来源 | 已确认内容 | 前端使用位置 |
| --- | --- | --- |
| [控制器](../src/main/java/com/studenthub/modules/jwquery/controller/AppJwQueryController.java) | 四个路径、请求参数及 HTTP 方法 | 网络请求层 |
| [响应 DTO](../src/main/java/com/studenthub/modules/jwquery/controller/dto/JwQueryResponses.java) | 返回字段、层级及类型 | 数据模型与 JSON 解析 |
| [查询服务](../src/main/java/com/studenthub/modules/jwquery/service/JwReadQueryService.java) | 默认选项、空态、缓存、过滤与分页 | 筛选状态、空态、加载更多 |
| [错误码](../src/main/java/com/studenthub/common/ErrorCode.java) | 业务码与 HTTP 状态 | 认证跳转及失败处理 |
| [验证记录](../artifacts/jw-read-api-20261106/VERIFICATION.txt) | 自动化结果与尚未完成的真实联调范围 | 最终验收 |
