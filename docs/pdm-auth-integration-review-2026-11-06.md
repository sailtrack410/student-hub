# PDM 身份认证与“码上办”接入评估

核查日期：2026-11-06。范围：用户提供的一个学生账号，仅查看页面、脚本和该账号的只读请求；未提交、修改目标或总结，未验证其他学生的数据访问权限。本文不保存 Token、学生编号、姓名、导师姓名或任何个人内容。

## 1. 链接如何识别学生

链接形式：`https://pdm.mycc.edu.cn/pdm/pdmui/student/mb/index.html?Authorization=TOKEN#/home`。

`Authorization` 是 JWT 登录凭证，header 为 `alg=HS256, typ=JWT`。payload 有 `loginType、loginId、rnStr、userId`；本次样本中 `loginType=login`，`loginId` 为 `sys_user:用户标识`，后缀与 `userId` 一致。没有发现 `exp、iat、nbf` 字段。

前端并非仅从链接读取一个学号来绑定身份，而是取完整 Token，加上 `Bearer ` 前缀发送给 PDM 服务端。不能通过自行解码 JWT 就认定已完成可信身份校验；应以 PDM 资料接口的实际校验结果为准。

前端主脚本：`/pdm/pdmui/student/mb/assets/index-Daov_W6d.js`。观察到的读取顺序为 localStorage 的 `Authorization`，其次 URL 查询参数 `Authorization`。当前浏览器未存储该独立键，使用的是 URL Token。localStorage 中 `pdm-ui-student-mb__QUERY` 保存页面查询状态，不能将这个键误认为独立登录凭证。

## 2. 已执行的认证对照

同一页面环境调用已观察到的只读接口 `GET /pdmAdmin/user/getBaseInfo`，两次都设置 `credentials: 'omit'`，不带 Cookie：

| 输入 | HTTP 状态 | JSON 业务码 | 结果 |
| --- | --- | --- | --- |
| 无 Authorization | 200 | 401 | 无学生资料 |
| 原链接 Token，`Authorization: Bearer TOKEN` | 200 | 200 | 返回学生资料，`userId` 与原 Token 一致 |

因此，在本次环境中，该 Token 可以独立完成当前账号的接口认证，不依赖钉钉容器或 Cookie。注意不能仅看 HTTP 200 判断成功，还要看响应体 `code`。

没有修改 JWT、尝试其他账号、退出登录或吊销会话。

## 3. 是否只能通过钉钉

不是只有“在钉钉里打开链接”才能使用。本次在普通网页环境使用原链接，页面与接口均正常。

前端存在钉钉免登实现：钉钉 SDK `runtime.permission.requestAuthCode` 获取 code → `POST /pdmAdmin/ddLogin` → 返回 `data.token` → localStorage 保存 `Authorization`。这是静态脚本中确认的流程，本次未实际调用免登换票接口。

非钉钉环境遇到业务码 401 时，脚本跳转到 `/pdm/pdmui/teacher/pc/index.html?loginType=21`。已打开并确认该页面提供“账号”“密码”“记住密码”“登录”。本次没有提交登录，不能据此承诺学生账号密码可以直接使用，也不能推断教务密码或钉钉账号密码通用。

结论：现在可采用用户主动导入有效链接的过渡方案；长期应争取学校提供正式 SSO、钉钉应用授权或受支持的第三方授权入口。学校现有应用的免登 code/Token 不能假定我们的应用可自行签发或刷新。

## 4. 是否过期

本次 Token 没有显式过期时间字段，但不等于永不过期。服务端仍可能按会话有效期、账号状态、退出登录或管理员操作使其失效。

前端明确处理业务码 401，提示“无效的会话，或者会话已过期”；钉钉内尝试重新免登，外部浏览器跳转重新登录。localStorage 的 `Authorization` 读写实现没有自行附加 TTL，但这不代表服务端无 TTL。

当前仅确认“核查时原 Token 有效”，未取得服务端配置或 TTL 返回值，无法确认有效几小时、几天或是否滑动续期。HTTP 客户端的 `60000ms` 是单次请求超时，不是会话有效期。未观察到可供外部应用使用的 refresh token。

## 5. 已观察到的只读接口

以下均为当前学生前端实际发起的 GET 请求，已读取者业务码为 200；不代表学校发布了稳定的开放 API，也不代表参数可以更换为其他学生。

| 能力 | 完整路径 | 已确认字段或限制 |
| --- | --- | --- |
| 身份资料 | `/pdmAdmin/user/getBaseInfo` | `userId, studentNo, userName, className, gradeNo, academicYear, term, graduate` 等 |
| 绑定导师 | `/pdmAdmin/user/getTutorInfo` | `tutorNo, tutorName, avatar, popUp` |
| 待办与通知 | `/pdmAdmin/my/todoList` | `todoList, noticeList`；条目含标题、描述、业务类型/ID、完成标记、优先级、截止日期、已读状态 |
| 日程/课表候选 | `/pdmAdmin/my/stuSchedule/detail` | 请求参数 `startDate, endDate`；已观察请求，尚未完整核对响应字段 |
| CAP 关联项目 | `/pdmAdmin/my/cap/courses` | 参数 `studentNo, academicYear, term`；返回 `assistantList, foundingList, experimentalClassList`，本账号当前均为空 |
| 目标/总结列表 | `/pdmAdmin/note/list` | 参数 `startDate, endDate, startYear, startMonth, pageNum, pageSize, recordType, accountNo`；分页采用 `total, rows`，并非 `data` |
| 周目标详情 | `/pdmAdmin/note/queryPlanByDiaryId` | 参数 `id, recordType, type`；含目标项目、起始日期、提交时间、评价/计划状态、可编辑标记 |
| 总结详情 | `/pdmAdmin/note/detail` | 参数 `id, menuType, type`；含 `finishRate, summary, score, achievement, recordDetails, reviewState` 等 |
| 导师指导评价 | `/pdmAdmin/note/tutor/reviewList` | 参数 `accountNo, summaryMonth, recordType`；含导师、评价内容、指导标记、记录类别、时间；当前账号有实际记录 |
| 学年学期选项 | `/pdmAdmin/term/goal/academicYearAndTerm` | 已观察成功请求 |
| 学期目标 | `/pdmAdmin/term/goal/detail` | 参数 `academicYear, termType`；当前学期 `data=null`，不能据此确认完整目标数据结构 |
| 综合评价 | `/pdmAdmin/assessment/score/detail` | `overallScore, grade, evaluation, dimensions` 等 |
| 五维能力 | `/pdmAdmin/achievement/student/abilityStatistics` | 维度类型/名称、分值、顺序 |
| 成果分类统计 | `/pdmAdmin/achievement/student/statistics` | 成果数量、证书类别/名称、图标等 |
| 学分成果 | `/pdmAdmin/my/achievement` | `third, second, pdmCredit`；PDM 学分含 `required, completed, remaining` |
| 就业状态 | `/pdmAdmin/common/myJob` | 参数 `studentNo`；当前 `data=null`，未确认完整字段 |
| 毕业设计进度 | `/pdmAdmin/common/myGraduation` | 参数 `studentNo`；开题、初稿、终稿状态和记录 |
| 已通过成果列表 | `/pdmAdmin/achievement/student/pass/list` | 参数 `certificateType`；当前为空数组，未确认条目结构 |

周目标、周总结及导师评价已有真实返回，优先价值较高。月、日、学期之间是否共用参数枚举、各状态字典含义仍需逐项验证，不能直接照搬周接口参数。

CAP 页面明确提示部分项目须先去 CAP 选择再刷新 PDM；已发现 PDM 聚合读取接口，不等于已掌握 CAP 自身的登录、写入或所有项目 API。

## 6. 建议的身份绑定链路

1. 用户先登录“码上办”，再主动导入 PDM 链接。只接受 PDM 指定域名和指定参数，提取 Token，不访问用户随意传入的 URL。
2. 后端向固定 PDM 地址调用 `getBaseInfo`，校验 HTTP 与业务码，并取得真实 `userId/studentNo`；不能相信客户端直接上传的身份字段。
3. 将 PDM 身份映射到当前“码上办”用户。若已有已核验学号，则检查一致性；不一致时拒绝静默覆盖。仅持有一个分享来的 Token 证明能访问该 PDM 会话，不能单独作为现实身份归属的充分证明。
4. 将“身份映射”和“授权凭证状态”分开：映射可以保留，凭证过期后标记需要重新授权。Token 若需长期保存，应由后端加密保存，日志、错误信息、埋点和公开链接均脱敏；不能作为我们自己的登录 Token。
5. 最小状态可用 `CONNECTED / REAUTH_REQUIRED / UNAVAILABLE`。业务码 401 转重新授权；网络超时或服务繁忙记为临时不可用，不应错误解除身份绑定或把已有数据当成空数据覆盖。
6. 后端聚合只读数据并短时缓存，前端显示最后同步时间。初次绑定与用户刷新时优先校验凭证，不依赖前端猜测 JWT 到期时间。

接口均为学生业务接口。域名路径 `/pdmAdmin` 不意味着我们获得管理权限；也没有验证跨系统写入、通知推送或代导师操作能力。

## 7. 产品接入顺序

第一批：PDM 绑定与失效提示、成长待办、当前目标/完成状态、导师反馈。让用户从“目标需要什么”跳到“码上办”的办事指南、材料清单或申请入口。

第二批：关联成果、证书、PDM 学分、毕业设计进度，形成“目标—办事—结果—复盘”的关联视图。关联成功不应冒充已经回写 PDM 或经过导师审核。

第三批：取得学校支持的授权与写入能力后，再考虑目标提交、成果回写、审核状态同步。目前适合先做读取和跳转，不宜承诺后台持续免登或自动写入官方记录。

## 8. 核查边界

- 已证实：原 Token 在普通浏览器可用；Bearer Token 单独可读取当前账号；无 Token 返回业务 401；当前学生有绑定导师与可读取的历史评价。
- 静态确认：钉钉 code 换 Token、本地存储读取优先级、401 处理与重登跳转。
- 未证实：真实过期时长、续期机制、学生密码入口可用性、其他学生的数据隔离、正式开放 API 稳定性和写权限。
- 本次没有改动应用源代码、启动/停止应用、部署服务，或提交 PDM 业务数据。

本地辅助检索曾因搜索目录 `.codex` 不存在而返回退出码 2；改为从项目根目录检索后退出码 1（无 PDM/AGENTS 文件匹配）。该检索结果不参与上述认证结论。
