# GitHub PR 自动化检测

[Verify 工作流](../../.github/workflows/verify.yml) 在 PR 打开、重新打开、更新提交时运行。同一个 PR 有新提交时会取消旧任务。推送到 `main`、进入合并队列和手动运行也会触发检查。工作流只读仓库内容，不执行部署或发布。

## 启用合并限制

1. 在 GitHub 上打开包含此工作流的 PR。在 **Checks** 中确认八项检查和汇总任务 `Student Hub CI` 都实际运行过。
2. 仓库管理员在 **Settings → Rules → Rulesets** 新建或编辑针对 `main` 的分支规则，启用 **Require a pull request before merging**。个人维护时可将必需批准人数设为 0。
3. 启用 **Require status checks to pass**，添加来源为 GitHub Actions 的 `Student Hub CI`，激活并保存规则。若列表中没有该名称，先核对最近一次成功运行的汇总任务。
4. 在后续 PR 检查合并区域是否将 `Student Hub CI` 标为必需。规则生效前，工作流只会报告结果。

汇总任务等待所有检查结束。只有全部成功才能通过，失败、跳过、取消或没有结果均会阻止汇总通过。增加检查时同步更新 `gate.needs`。保持汇总任务名称稳定，避免已有规则找不到检查。

## 检查内容与排错

| 检查 | 覆盖内容 | 失败时优先查看 |
| --- | --- | --- |
| Workflow lint | actionlint、汇总逻辑和 Dart 检查器回归 | 工作流行号及 `tools/ci/test_verify.py` |
| Java tests and package | Java 17、H2 全套测试和打包 | `java-tests` 的 Surefire XML，外部学校服务测试默认跳过 |
| MySQL migrations and integration | 临时 MySQL 8.4 空库迁移、社区计数并发、点赞、服务申请、勋章撤销及重发 | 首条 Flyway 或 SQL 异常及 `mysql-tests` |
| Admin types and assets | TypeScript、资源清单、重建差异、知识库路由 | `STALE`、差异或遗漏的生成文件 |
| Browser regression | Chromium 下载页、管理端、版本编辑和在读证明领取核验，使用模拟 API | 浏览器日志及 `browser-screenshots` 中已生成的截图 |
| WeChat mini program | JS、JSON、页面、组件、图标和份数序列化 | 缺失文件、路径大小写和表单输出 |
| Flutter tests | 锁定依赖后运行 Flutter 测试 | `flutter-failures` 中的测试日志和可用的差异图 |
| Dart analysis | 按文件、级别、规则、消息和出现次数比较诊断 | `app-analysis` 中的 `analyze.log` |

在运行详情的 **Summary** 查看汇总表，打开失败任务查看首条错误。已上传的测试报告和调试附件保留 7 天。浏览器测试使用本机随机端口，小程序测试在 Node.js 中运行。涉及微信真机、学校服务或其他外部集成的改动，应在 PR 中注明额外验证情况。

## 本地复测

在仓库根目录按改动范围执行。请使用独立测试环境，避免本地 `.env` 或导出的 `SPRING_DATASOURCE_*` 指向日常使用的数据库。

```bash
export TZ=Asia/Shanghai
./mvnw --batch-mode --no-transfer-progress clean verify

# Node.js 24
npm --prefix tools/admin ci --ignore-scripts --no-audit --no-fund
npm --prefix tools/admin run check
npm --prefix tools/admin run build
git status --short -- src/main/resources/static/admin
node tools/test_knowledge_routing_ui.cjs
node --test tools/ci/push_retry.test.cjs tools/ci/certificate_pickup.test.cjs
node --test tools/ci/weapp.test.cjs

# 建议在 Python 3.12 虚拟环境中执行
python3 -m pip install PyYAML==6.0.3 playwright==1.60.0
python3 -m playwright install chromium
python3 tools/ci/run_web_smoke.py
python3 tools/ci/test_verify.py -v
go run github.com/rhysd/actionlint/cmd/actionlint@v1.7.12

# Flutter 3.47.6
(
  set -e
  cd app
  flutter pub get --enforce-lockfile
  flutter test --no-pub --reporter expanded
  status=0
  dart analyze --format machine > analyze.log || status=$?
  python3 ../tools/check_dart_analysis.py analyze.log --exit-code "$status"
)
```

管理端资源过期时运行 `npm --prefix tools/admin run build`，核对并一并提交生成文件。修复历史 Dart 诊断后从 `tools/dart-analysis-baseline.json` 删除对应记录，避免已解决的问题再次被放行。分析器异常退出或输出格式错误时应先修复运行环境。

### 独立 MySQL 复测

CI 为每个任务新建数据库。下面的本地命令需要 Docker，在临时容器中创建测试库并在退出时销毁该容器。命令会运行迁移、导入测试数据并写入业务记录。

```bash
(
  set -eu
  db=$(docker run -d --rm -p 127.0.0.1::3306 -e TZ=Asia/Shanghai \
    -e MYSQL_RANDOM_ROOT_PASSWORD=yes -e MYSQL_DATABASE=studenthub_p1 \
    -e MYSQL_USER=studenthub_ci -e MYSQL_PASSWORD=ci-only-password mysql:8.4)
  trap 'docker stop "$db" >/dev/null' EXIT
  port=$(docker port "$db" 3306/tcp | cut -d: -f2)
  for attempt in $(seq 1 60); do
    if docker exec "$db" mysql -h127.0.0.1 -ustudenthub_ci -pci-only-password \
      studenthub_p1 -e 'SELECT 1' >/dev/null 2>&1; then break; fi
    if [ "$attempt" -eq 60 ]; then exit 1; fi
    sleep 2
  done
  export SPRING_DATASOURCE_URL="jdbc:mysql://127.0.0.1:$port/studenthub_p1?allowPublicKeyRetrieval=true&useSSL=false&serverTimezone=Asia/Shanghai"
  export SPRING_DATASOURCE_USERNAME=studenthub_ci SPRING_DATASOURCE_PASSWORD=ci-only-password
  export SPRING_DATASOURCE_DRIVER_CLASS_NAME=com.mysql.cj.jdbc.Driver
  ./mvnw --batch-mode --no-transfer-progress \
    -Dsurefire.runOrder=reversealphabetical \
    -Dtest=CommunityCounterConcurrencyIntegrationTest,CommunityLikeCountIntegrationTest,ServiceRequestFlowIntegrationTest,AchievementGrantIntegrationTest,AchievementCatalogIntegrationTest test
)
```

迁移 `V31.1` 与 `V33.1` 在 `V32` 和 `V33` 替换唯一索引期间为 `fk_jw_binding_user` 临时提供索引，保留历史迁移校验值。启用乱序迁移的已有库也会建索引再删除。大表上线前先在脱敏副本验证耗时、锁等待和可用空间。已有失败迁移记录的数据库需单独核对失败位置与实际表结构，避免直接重放或手工改写历史。
