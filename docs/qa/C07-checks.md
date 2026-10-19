# C07 设置、存储说明和本地数据操作检查

> 实现日期：2026-09-23
> 状态：C07 已完成，本地业务验收通过；原 2 项 P2 与 1 项 P3 已关闭，最新结论见 [主 agent 第二轮复审](./C07-review.md#第二轮复审)
> 验收范围：Windows Flutter 静态检查、Widget 测试和真实 SQLite 内存库/文件库测试；不代表 Android/iOS 构建、安装或真机通过

以下保留实现交付时的范围与检查结果。首轮发现的 2 项 P2 和 1 项 P3 已修复，复修结果见“首轮问题修复”；C07 尚待主 agent 第二轮复审。

## 首轮问题修复

- P2 直接打开详情后删除：提交成功后检查 `context.canPop()`；存在列表页时仍 `pop(true)` 交还结果并刷新列表，没有可返回页面时改用 `go('/journeys')`
- P2 删除期间导航：删除提交期间禁用“查看地点时间线”，系统返回仍由 `PopScope` 阻止；延迟事务正式回归验证禁用入口、提交前无成功提示、提交后回到列表
- P3 地点表单旧链接：新增和编辑表单加载失败时依据 `tripWasRemoved` 显示“这段旅程已不存在或已删除”，并保留返回旅程列表入口
- 正式 C07 测试由 12 项增至 15 项，新增直接打开详情删除、等待删除期间点击时间线、已删除父旅程新增/编辑链接三个场景

修复轮从 `D:\yixing-app` 执行：

```powershell
pwsh -File .\scripts\app.ps1 -Action check
```

结果：退出码 0；25 个 Dart 文件格式检查无变化；静态分析 `No issues found`；59 项正式测试全部通过。原工作区本轮完整检查未遇到首轮记录的 SQLite DLL 清理阻塞。

修复轮 C07 正式测试：

```powershell
Set-Location D:\yixing-app\app
& D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test --no-pub test/c07_test.dart --reporter expanded
```

结果：退出码 0，15 项通过。

首轮的 6 项独立审查探针也使用未修改的忽略目录原件重跑：

```powershell
Set-Location D:\yixing-app\app
& D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test --no-pub .dart_tool/c07_review_test.dart --reporter expanded
```

结果：退出码 0，6 项通过，覆盖实际应用路由直接进入、删除等待期间导航、统计页返回刷新、四类地点旧链接、时间边界和事务/关联行保护。`git diff --check` 退出码 0，无空白错误；仅保留工作区原有 LF/CRLF 提示。

## 本次实现范围与操作流程

完成“我的 → 本机记录 → 查看旅程 → 打开已结束旅程 → 确认删除”的本地闭环。操作取消时不写数据库；删除提交成功后才显示成功提示并离开详情，旅程列表和概览在返回后重新读取。

“我的”保留数据与隐私、关于忆行和开源许可入口，新增本机记录入口。概览读取全量未删除旅程、未结束旅程、已结束旅程和未删除地点记录数量。历史列表仍最多显示最近 50 段已结束旅程，并在页面说明范围。

数据与隐私页说明本机保存范围、当前没有登录/云同步/云备份、设备更换与卸载数据风险、导出恢复未开放，以及当前没有开始采集位置或上传照片视频。页面明确这不是完成正式隐私审查的隐私政策。

## 修改文件

- `app/lib/features/profile/presentation/profile_page.dart`：新增“本机记录”入口
- `app/lib/features/profile/data/local_record_repository.dart`：单条聚合 SQL 查询和本机读取错误类型
- `app/lib/features/profile/domain/local_record_summary.dart`：统计结果模型
- `app/lib/features/profile/presentation/local_record_page.dart`：概览、空数据、错误重试和旅程入口
- `app/lib/features/journeys/data/trip_repository.dart`：事务内删除已结束旅程及业务错误
- `app/lib/features/journeys/presentation/journey_detail_page.dart`：删除确认、操作中防重入、结果提示和旧链接返回入口
- `app/lib/features/journeys/presentation/journeys_page.dart`：列表范围说明和页面返回时刷新
- `app/lib/features/journeys/presentation/place_timeline_page.dart`：父旅程删除后停止显示关联地点并提供返回入口
- `app/lib/features/journeys/presentation/place_event_detail_page.dart`、`place_event_form_page.dart`：旧地点页面识别已删除的父旅程
- `app/lib/app.dart`、`app/lib/main.dart`：注入本机统计 repository、注册概览路由并补全存储说明
- `app/test/c07_test.dart`：当前共 15 项 C07 针对性测试，修复轮新增 3 项导航与旧链接回归
- `app/test/app_test.dart`、`app/test/place_event_app_test.dart`：为应用注入新增的本机统计 repository
- `docs/qa/C07-checks.md`、`conductor/tracks.md`、本地《开发计划.md》：交付与状态记录

共享改动限于 app 路由和旅程页面状态刷新；没有改数据库连接模型、服务端接口或管理端。

## 统计口径与父旅程逻辑删除

概览在一条 SQLite `SELECT` 中用标量聚合读取四个数量，避免加载旅程、地点、备忘录或评价明细，也避免不同统计对应不同写入时点。未删除旅程按 `trip.deleted_at IS NULL` 统计；未结束旅程按 `ACTIVE + PAUSED`；已结束旅程按 `ENDED`。地点记录必须同时满足 `place_event.deleted_at IS NULL` 和所属旅程 `trip.deleted_at IS NULL`。

删除在 SQLite 事务中读取最新目标状态。不存在时报旅程不存在；ACTIVE/PAUSED 拒绝删除；ENDED 只更新目标旅程的 `deleted_at` 与 `updated_at`，两者共用同一 UTC 毫秒时间。写入前校验该时间不早于 `started_at`、`updated_at` 和已知 `ended_at`。未知 `ended_at` 保持空值；重复删除幂等成功且保留第一次删除时间。

父旅程被标记删除后，地点、轨迹与媒体数据库行和文件都不改写或清理。旅程及其地点通过 repository 的父旅程校验不可访问或修改，概览和正常旅程列表会过滤该旅程。失败的 SQL 更新在事务回滚后仍保留页面，可重试。

## 依赖、数据库与共享边界

- 没有新增依赖或修改 `pubspec.yaml` / `pubspec.lock`
- 没有数据库结构、迁移脚本或版本变化，继续使用 SQLite v3 的 `deleted_at`
- 没有物理删除旅程、关联记录或文件；没有重置数据库、VACUUM 或级联删除
- 没有更改 `version`、`sync_state`、时区、地点写入和旅程状态流转语义
- 既有 PlaceEventRepository 已在每次访问时验证未删除父旅程；C07 沿用该规则

## 首轮实现验证（修复前）

从 `D:\yixing-app` 执行：

```powershell
pwsh -File .\scripts\app.ps1 -Action check
```

结果：退出码 0；Dart 格式检查 25 个文件、0 处变化；Flutter 静态分析 `No issues found`；56 项客户端测试全部通过（原 C03～C06 回归与新增 C07 测试）。依赖解析提示有 15 个版本受当前约束不能升级；本次没有变更依赖。

新增测试单独执行：

```powershell
Set-Location D:\yixing-app\app
& D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test --no-pub test/c07_test.dart --reporter expanded
```

结果：退出码 0，12 项通过。覆盖空库和失败读取、ACTIVE/PAUSED/ENDED 口径、删除旅程和地点过滤、超过 50 条历史、父旅程逻辑删除后保留名称/状态/起止时间/时区/version/sync_state、地点/轨迹/媒体行保留、两种未结束状态拒绝删除、不存在 ID、幂等时间、设备时钟回拨、未知结束时间、写入失败事务回滚、文件库关闭重开、地点 repository 拒绝已删父旅程、删除确认取消/失败重试/成功刷新、统计失败重试、较小视口和较大文字缩放、旧链接返回。统计页重试用例首次注入一次读取错误，重试实际查询 SQLite；媒体测试仅插入 `test-only/not-a-real-file.jpg` 路径引用，没有创建或删除真实文件。

从 `D:\yixing-app` 执行 `git diff --check`：退出码 0，无空白错误；Git 对工作区既有 LF 文件报告 LF→CRLF 转换提示。

## 手动验收步骤

1. 打开“我的”并进入“本机记录”，确认空数据时显示 0 和空记录说明；有记录时检查四项数量。
2. 检查“查看旅程”可进入已有旅程列表，页面清楚说明最多展示最近 50 段已结束旅程。
3. 打开一段已结束旅程，进入删除确认，核对旅程名称、影响范围、无恢复入口和不会清理磁盘空间。
4. 取消后确认记录仍在；确认删除后返回列表，确认该旅程不再展示。
5. 返回“本机记录”，确认旅程和地点数量更新；关闭并重新打开应用后检查删除状态仍存在。
6. 访问被删除旅程的旧链接，确认显示“已不存在或已删除”并可以返回旅程列表；尝试读取或修改关联地点应被拒绝。
7. 阅读“数据与隐私”，确认没有把当前未实现的登录、同步、备份、导出、恢复、定位或媒体上传描述为已可用。

以上手动步骤未在 Android/iOS 真机执行。本轮用 Windows Widget 与文件 SQLite 验证了其中可自动化的部分。

## 兼容性、限制与未验证内容

- C03/C04 的创建、暂停、继续、结束与历史读取，以及 C05/C06 的时间线、地点文字读写、软删除、日期切换和分页由修复后完整 59 项检查通过
- 未改历史迁移、SQLite v3 表结构和唯一未结束旅程约束
- 本地删除无恢复入口；数据库关联行和媒体文件保留，E05 文件清理和 G 阶段云端删除传播未实现
- 导出备份、导入恢复、云同步、登录、定位、照片视频采集未实现
- 未执行 Android/iOS 构建、安装、实体手机操作或 release 验收；Windows Widget 测试不代表移动平台通过
- 未启动后端、MySQL 或 Redis；没有修改 server 或 admin

## 工作区既有差异

开始 C07 前 `git status --short` 已包含多批未提交内容，不能把当前工作区全部差异归入 C07。本次核对到的既有非 C07 变更包括：`AGENTS.md`、`README.md`；管理端 `.env.*`、登录背景/Logo/图标和页面设置，含 `pay.png` 删除；`server/ruoyi-admin` 的本地与默认 application 配置；Android/iOS 应用图标和 Android Gradle wrapper；`app/pubspec.yaml`、`app/pubspec.lock`；C03/C04 与 C05/C06 的数据库、旅程、地点、路由、测试及 QA/交接记录；`conductor/index.md`、`conductor/workflow.md`、`docs/agent-handoff.md`、`docs/open-source.md` 等。

`app.dart`、`main.dart`、`trip_repository.dart`、旅程详情/列表和部分测试在开始前就有 C03～C06 的未提交改动；C07 只在这些共享文件上添加本批功能，不将整份历史差异归为 C07。规划文档仍按工程约定只在本地维护，没有更改忽略规则、提交或推送。
