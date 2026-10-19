# C07 主 agent 验收记录

> 验收日期：2026-09-23
> 验收结论：第二轮复审通过，原 2 项 P2 与 1 项 P3 已关闭；C07 本地业务与 Windows 自动化验收通过
> 范围：本地业务代码审查、Windows Flutter 静态检查、Widget 与真实 SQLite 验证；Android/iOS 构建、安装和真机未验证
> 以下保留首轮审查与失败证据，最新结论见文末“第二轮复审”

## 基线与范围

以 `D:\yixing-app` 当前工作区为准，HEAD 为 `b71e533`。C03～C06 的已验收修复与其他模块差异仍未提交，不能把相对 HEAD 的全部变更归入 C07。

本轮检查旅程删除事务、本机统计、旅程列表与详情、地点旧链接、我的页面、应用路由与依赖注入，以及 C07 正式测试。主 agent 未修改业务源码、正式测试、数据库结构、依赖或平台配置；只新增独立审查探针、日志和本记录，并同步任务状态。没有提交或推送。

## 需要修复的问题

### 1. P2：直接打开详情后删除成功，返回时抛出未处理异常

位置：`app/lib/features/journeys/presentation/journey_detail_page.dart:103`～`:108`

删除成功后一律执行 `context.pop(true)`。通过详情 URL 直接进入时，该页面可以是根路由，没有可弹出的上一页。

复现：使用正式 `YixingApp` 路由直接进入 `/journeys/review-trip`，确认 `canPop()` 为 false，点击删除并确认。正式 repository 完成 SQLite 写入后，成功回调在第 108 行抛出 `GoError: There is nothing to pop`，地址仍停在详情，未返回列表。

修复要求：保留正常从列表进入时的返回结果与刷新行为；没有可返回页面时明确转到旅程列表。补充直接 URL 进入、删除成功、无异常及返回列表的正式回归测试，不能通过捕获导航异常后继续显示旧详情解决。

### 2. P2：删除等待期间可进入时间线，成功回调弹出了错误页面

位置：`app/lib/features/journeys/presentation/journey_detail_page.dart:185`；成功回调位于 `:108`

`_isSubmitting` 禁用了删除按钮和系统返回，但“查看地点时间线”仍可点击。删除完成前进入时间线后，详情仍处于 mounted 状态，成功回调的 `context.pop(true)` 弹出当前栈顶时间线，留下已经删除的旧旅程详情。

复现：正常从列表进入已结束旅程，确认删除；审查用 Database 包装仅延迟事务开始，查询仍走真实 SQLite，放行后调用正式事务。等待期间点击“查看地点时间线”，然后放行删除。最终 SQLite 已有删除标记，界面仍能找到“旅程摘要”，没有回到列表。等待阶段没有提前显示“旅程已删除”。

修复要求：提交期间同时锁住进入其他页面的入口，或确保提交后准确离开目标详情并回到列表。保留提交前不报成功、失败留在详情并可重试的语义；补充延迟写库期间点击时间线、成功后的栈与列表刷新检查。

### 3. P3：地点新增和编辑旧链接没有说明父旅程已删除

位置：`app/lib/features/journeys/presentation/place_event_form_page.dart:313`～`:319`

表单加载先调用 `TripRepository.getById()`，父旅程删除时抛出 `TripNotFoundException`。虽然 `tripWasRemoved` 已识别该异常，正文的 switch 只处理 `PlaceEventRepositoryException`，最终显示“地点表单暂时没有读取成功”。

复现：删除父旅程后分别打开 `events/new` 和 `events/review-event/edit`，两个页面均缺少不存在或已删除的提示。“返回旅程列表”按钮本身可用；时间线和地点详情的旧链接提示与返回均通过。

修复要求：正文使用已计算的父旅程删除状态，明确显示记录不存在或已删除；新增与编辑入口都加入正式回归检查。

## 复核通过的部分

- 删除事务只更新目标旅程的 `deleted_at` 与 `updated_at`，未结束状态被拒绝，重复删除保持首次时间
- 分别覆盖 `started_at`、`ended_at`、`updated_at` 为最大时间的情况，回拨被拒绝，等值可删；删除后回拨重试仍保持首次删除时间
- 使用 AFTER UPDATE 故障触发器验证写入后的回滚；成功删除后地点、轨迹、媒体行逐字段保留，临时测试文件字节不变
- 单条统计 SQL 过滤旅程删除标记；地点计数同时过滤自身与父旅程的删除标记，不受历史列表 50 条上限影响
- 正式测试覆盖取消、失败重试和正常成功流程；补充系统返回操作确认原本机统计页面刷新为四项零值
- 存储与隐私说明明确当前本机保存及未实现能力，没有将定位、上传、登录、同步、导出或恢复写成已可用

## 实际执行与环境处理

在原工作区运行：

```powershell
pwsh -File .\scripts\app.ps1 -Action check
```

本轮结果为退出码 1：25 个文件格式检查为 0 处变化，静态分析 `No issues found`，测试在启动前因 `app/build/native_assets/windows/sqlite3.dll` 无法删除而中断。这次失败不能记为 56 项测试通过，日志为 `.runtime/c07-review-workspace-check.log`。

随后将 `app/lib`、`app/test`、pubspec 清单与锁文件、分析配置及检查脚本复制到被忽略的 `.runtime/c07-review`，避免改动或清理原工作区构建产物。29 个输入文件的 SHA-256 与原工作区逐一相同。

隔离目录首次执行因 GitHub SQLite DLL 下载超时而中断，日志为 `.runtime/c07-review-check.log`。复用原工作区同版本的下载缓存后重跑；缓存两端 SHA-256 均为 `2BF39F2AADAFDC59A90B260F582A8FCCEBC5B89EB94175FDBAA9148C1E1F084D`，未更改依赖或 hook 配置。

最终执行：

```powershell
pwsh -File .\.runtime\c07-review\scripts\app.ps1 -Action check
```

结果：退出码 0；25 个 Dart 文件格式检查为 0 处变化；静态分析无问题；56 项正式测试全部通过。日志：`.runtime/c07-review-isolated-check.log`。

补充审查用例：

```powershell
Set-Location D:\yixing-app\.runtime\c07-review\app
& D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test --no-pub .dart_tool/c07_review_test.dart --reporter expanded
```

结果：退出码 1，6 项用例中 3 项通过、3 项失败，失败分别对应上面的 3 个问题。探针使用正式应用路由和 repository；除一次受控事务等待与明确标注的故障触发器外，均操作真实 SQLite。临时媒体是 4 字节测试文件，不含真实照片或轨迹。

- 探针原件：`app/.dart_tool/c07_review_test.dart`
- 实际执行副本：`.runtime/c07-review/app/.dart_tool/c07_review_test.dart`
- 最终结果：`.runtime/c07-review-probes.log`
- 首次探针日志：`.runtime/c07-review-probes-initial.log`；当时返回统计页的用例尝试点击不存在的 AppBar 返回按钮，已改用系统返回并通过，不将测试入口问题计为产品缺陷
- `git diff --check`：退出码 0，无空白错误，保留现有 LF/CRLF 提示；日志 `.runtime/c07-review-diff-check.log`

探针与日志均在既有忽略目录内；没有变更 `.gitignore` 或规划文档上传范围。

## 复审入口与验收边界

实现 agent 修复以上问题并加入正式回归测试后，将 C07 改回待验收，主 agent 再复核正式检查及本轮失败探针。当前计划总览、C07 编号行和 `conductor/tracks.md` 均记为待修复。

Android/iOS 构建、安装、实体手机、系统返回手势与 release 行为仍未验证。未启动后端、MySQL 或 Redis，管理端与服务端差异不在本轮范围内。C03～C06 原有验收结论不变，M0、M1、M2 与整个 C 阶段未关闭。

## 第二轮复审

复审日期：2026-09-23。以 `D:\yixing-app` 当前工作区为准，HEAD 仍为 `b71e533`。主 agent 对照首轮留存源码及 29 个文件的哈希记录核对修复，独立重跑完整检查与原 6 项审查探针。

结论：原 2 项 P2 与 1 项 P3 均已关闭，未发现本轮修复引入的新阻断问题。C07 通过本地业务代码审查和 Windows 自动化验收，状态为已完成、本地业务验收通过；移动平台与真机仍未验收。

| 首轮问题 | 修复与复核结果 |
| --- | --- |
| P2：无返回栈删除后抛异常 | 成功回调检查 `context.canPop()`；有上一页时返回 `true`，没有上一页时转到 `/journeys`。正式回归及原探针均验证实际 SQLite 已删除、无异常且离开详情；正常列表返回及统计刷新继续通过 |
| P2：删除等待期间弹错页面 | 时间线入口依据 `_isSubmitting` 禁用，原 `PopScope` 提交期间返回保护保留。正式回归和原探针延迟事务、尝试点击时间线再放行，均回到列表且不再保留旧详情；正式测试确认提交前没有成功提示与删除标记 |
| P3：地点表单旧链接提示错误 | 正文按 `tripWasRemoved` 显示父旅程不存在或已删除；新增、编辑两种链接均有正式回归，原探针还验证时间线与地点详情，共四种入口的提示及返回通过 |

对应位置为 `journey_detail_page.dart:108`、`:189`，以及 `place_event_form_page.dart:326`，均位于 `app/lib/features/journeys/presentation/`。

与首轮留存副本相比，29 个输入文件中只有上述两处页面和 `app/test/c07_test.dart` 发生变化，后者新增 3 项正式回归。删除事务、统计查询、数据库结构、依赖和检查脚本保持一致。原 6 项探针未修改或放宽断言，原件与首轮执行副本的 SHA-256 均为 `8F5DBA4932DA5B20A7C8462BB27CDB0D2A41E6101BFACDAD8073FC83C6C4D705`。

本轮在原工作区直接执行完整检查：

```powershell
Set-Location D:\yixing-app
pwsh -NoProfile -File .\scripts\app.ps1 -Action check
git diff --check
```

结果：检查脚本退出码 0；25 个 Dart 文件格式检查为 0 处变化；静态分析 `No issues found`；59 项正式测试全部通过，其中 C07 共 15 项。`git diff --check` 退出码 0，无空白错误，仍有既有 LF/CRLF 提示。首轮 SQLite DLL 清理问题本轮未重现，无需使用隔离目录。

原样执行首轮审查探针：

```powershell
Set-Location D:\yixing-app\app
& D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test --no-pub .dart_tool/c07_review_test.dart --reporter expanded
```

结果：退出码 0，6 项全部通过，包含无返回栈删除、延迟提交导航、原统计页刷新、四种地点旧链接，以及时间上界、写入后回滚、关联行与临时测试文件保留。该 6 项独立于正式 59 项测试，不合并计数。

本轮证据：

- 完整检查：`.runtime/c07-rereview-check.log`
- 原审查探针：`.runtime/c07-rereview-probes.log`
- 空白检查：`.runtime/c07-rereview-diff-check.log`
- 复审源码哈希：`.runtime/c07-rereview-source-hashes.json`

主 agent 本轮仅同步 QA、计划和进度摘要，未修改业务源码、正式测试或原探针，没有提交、推送或清理工作区。规划文档仍按既有忽略规则只在本地维护。

Android/iOS 构建、安装、真实设备和 release 行为仍未验证，Windows Widget 测试不代表原生返回手势已通过。C01～C07 的本地实现与 Windows 检查已完成；A05 平台运行、B 阶段、M2 手机端手动记录和重启回看等仍需后续验证，M0、M1、M2 与整个 C 阶段不因此关闭。
