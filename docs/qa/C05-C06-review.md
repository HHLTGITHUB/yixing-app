# C05-C06 主 agent 验收记录

> 验收日期：2026-09-21
> 验收结论：第二轮复审通过，原 3 项 P2 已关闭；C05/C06 本地业务与 Windows 自动化验收通过
> 范围：C05/C06 本地业务、代码审查和 Windows 自动化检查；不代表移动平台验收
> 以下保留首轮审查和失败证据，最新结论见文末“第二轮复审”

## 审查基线与范围

以 `D:\yixing-app` 当前工作区为准，HEAD 为 `b71e533`。工作区同时保留 C03/C04 已复审通过但未提交的修复，不能将相对 HEAD 的全部差异都归入 C05/C06。

本轮检查了事件模型、旅程时区换算、事件 repository、时间线、详情、表单、路由与启动注入、结束旅程的时间集成校验，以及正式测试和交付记录。

本轮仅新增此审查记录和被 Git 忽略的本机审查用例、日志，没有修改业务源码、正式测试或实现 agent 的交付记录，没有提交、推送或清理工作区。

## 需要修复的问题

### 1. P2：保存期间仍可输入，成功返回时丢失新增文字

位置：`app/lib/features/journeys/presentation/place_event_form_page.dart:200`、`:217`、`:355`、`:400`、`:412`

`_save()` 在提交前读取一次输入，保存成功后直接关闭表单。分类、时间和保存按钮会根据 `_saving` 禁用，但地点名称、备忘录和个人评价三个 `TextField` 仍可编辑。

复现步骤：

1. 填写地点和备忘录，点击保存，让写库保持等待。
2. 在仍然可用的备忘录框中补充文字。
3. 放行保存，表单直接关闭。

实际结果：SQLite 仅保存提交瞬间的旧备忘录，后来补充的文字没有保存，也没有保留在表单中或提示放弃。审查用例使用可控等待放行后调用正式 `create()`，实际写入真实 SQLite，复现了输入丢失。

修复要求：保存期间统一禁止三个文字框继续编辑，或在保存成功时检查是否产生新修改并保留新稿。失败后需要恢复输入能力并保留原有内容。补充覆盖名称、备忘录、评价以及失败后可继续编辑的回归检查。

### 2. P2：日期往返后旧的加载更多响应会重复追加事件

位置：`app/lib/features/journeys/presentation/place_timeline_page.dart:113`、`:127`、`:134`

`_loadDate()` 使用请求序号隔离旧结果，但 `_loadMore()` 的成功和失败分支仅比较日期。用户切走后又回到同一天，旧请求仍能通过检查，追加旧页并覆盖当前游标或错误状态。

复现步骤：

1. 在 A 日发起加载更多，延迟这次响应。
2. 切到 B 日，再切回 A 日，重新加载第一页。
3. 再次加载更多并让新请求先完成。
4. 释放第 1 步的旧请求。

实际结果：同一个“当天第二页”地点出现两次，审查断言从预期 1 个组件变为实际 2 个。用例保留正式 SQLite 查询和页面处理逻辑，仅将分页大小缩小为 1、延迟第一笔分页响应，便于稳定复现；未用模拟返回值替代数据库分页。

修复要求：加载更多的成功和失败处理都核对所属请求批次；日期切换、同日重新读取和概要刷新应使旧分页失效。不能只通过按 ID 去重处理，因为旧响应还会覆盖游标、加载中和错误状态。补充日期 A→B→A、同日刷新，以及旧请求失败晚于新请求完成的回归场景。

### 3. P2：跨日时间回拨后日期选择器触发未处理异常

位置：`app/lib/features/journeys/presentation/place_event_form_page.dart:137`、`:144`

对于 ACTIVE/PAUSED 旅程，日期选择器的 `firstDate` 来自旅程开始日，`lastDate` 来自当前系统日期。设备时间回拨到旅程开始日前时，范围颠倒；当前实现仅夹取初始日期，没有在打开选择器前处理无合法范围的情况。

复现方法：通过正式 `TripRepository` 在可注入时钟下创建一段开始于当前时间两天后的旅程，再由使用当前系统时间的表单打开到达时间选择器。这模拟创建旅程后系统时间回拨，不修改电脑系统时间。

实际结果：Flutter 抛出未处理断言：

```text
lastDate 2026-09-21 00:00:00.000 must be on or after firstDate 2026-09-23 00:00:00.000.
Failed assertion: '!lastDate.isBefore(firstDate)'
```

repository 的写入回拨保护仍然有效，但不能阻止用户在保存前点击选择器触发此错误。本轮复现的是 Flutter 调试/Widget 测试异常，未将其表述为已经验证的移动端 release 崩溃。

修复要求：打开选择器前校验可选范围，遇到时间回拨时提示校正设备时间并保留表单，避免传入非法日期范围。到达和离开两个入口都需要覆盖，并验证时间恢复后可继续操作。

## 独立验证结果

执行正式检查：

```powershell
Set-Location D:\yixing-app
pwsh -File .\scripts\app.ps1 -Action check
git diff --check
```

- 检查脚本退出码：0
- Dart 格式检查：21 个文件，0 处变化
- Flutter 静态分析：`No issues found`
- 正式测试：39 项全部通过
- `git diff --check`：退出码 0，仅有 LF/CRLF 转换提示，没有空白错误
- 完整检查日志：`.runtime/c05-c06-review-check.log`

执行补充审查用例：

```powershell
Set-Location D:\yixing-app\app
& D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test --no-pub .dart_tool/c05_c06_review_test.dart --reporter expanded
```

结果：退出码 1，3 项针对正确行为的断言均失败，分别复现上述 3 个问题。它们属于额外的本机审查探针，不计入正式 39 项测试。

- 审查用例：`app/.dart_tool/c05_c06_review_test.dart`
- 失败证据：`.runtime/c05-c06-review-probes.log`

## 已核实的实现与验收边界

- 正式实现和现有测试覆盖了真实 SQLite 的事件新增、读取、编辑、可选字段清空、软删除、重复保存去重、跨旅程隔离和文件库关闭重开
- 地点事件编辑采用明确字段更新，保留坐标、来源、确认状态等元数据；结束旅程在事务内校验未删除事件的到达及已知离开时间
- 时间归组、展示和查询边界共用旅程时区换算；Asia/Shanghai 与 UTC 为当前支持范围，其他时区保留原值并按 UTC 展示，新增及编辑被拒绝
- 当前数据库版本为 3；`idx_event_trip_time` 包含 `trip_id, arrived_at, id`，事件查询复用该索引
- 工作区中 `characters` 直接依赖和数据库 v3 修复已在 C03/C04 复审记录中说明，不作为 C05/C06 新增依赖或迁移的证据；由于 C03/C04 未单独提交，Git 差异不能独立证明实现 agent 的全部修改来源
- Android/iOS 编译、安装、实体小屏和真实系统键盘仍未验证，不将 Windows 测试通过视为平台验收通过
- 本轮未启动后端、MySQL 或 Redis，也未审查服务端配置的正确性
- 服务端两个配置文件的既有差异均保留；审查期间另观察到 `admin/src/assets/images/login-background.jpg` 出现未提交差异，本轮未修改或验证该图片

C05/C06 需要先关闭上述 3 项问题并补齐正式回归测试，再提交主 agent 复审。M2 和整个 C 阶段不标记为验收完成。

## 第二轮复审

复审日期：2026-09-21。以 `D:\yixing-app` 当前工作区为准，复核首轮提出的 3 项 P2、相关页面修改和新增的 5 项正式 Widget 回归测试，并独立重跑全量检查和原补充验收用例。

结论：原 3 项 P2 均已关闭，未发现本轮修复引入的新阻断问题。C05/C06 通过本地业务代码审查和 Windows 自动化验收；Android、iOS 编译安装及真机验收仍未完成，M2 和整个 C 阶段不因此完成。

| 首轮问题 | 修复与复核结果 |
| --- | --- |
| 保存期间输入丢失 | 名称、备忘录和评价三个文字框均使用 `readOnly: _saving`；等待保存时禁止编辑，失败后恢复编辑并保留内容；正式测试验证了实际 SQLite 保存内容和失败后的继续编辑 |
| 日期往返后的旧分页响应 | `_loadMoreRequest` 在概要刷新、日期重载和新分页请求时递增；成功和失败分支均核对请求序号及日期；日期 A→B→A 的旧成功响应、同日重载后的旧失败响应均不再污染列表 |
| 跨日回拨导致非法日期范围 | 打开选择器前检查 `lastDate.isBefore(firstDate)`，异常范围直接提示校正时间；到达和离开入口共用保护，时间恢复后均可重新打开选择器 |

修改位置：`place_event_form_page.dart:142`、`:367`、`:413`、`:426`，以及 `place_timeline_page.dart:41`、`:51`、`:92`、`:123`、`:135`、`:146`。路径均位于 `app/lib/features/journeys/presentation/`。

表单增加的可选 `clock` 参数只用于稳定验证时间回拨，默认仍调用 `DateTime.now`。修复沿用现有页面状态和 repository，没有为这 3 项问题引入额外状态管理、依赖或数据库迁移。

独立执行正式检查：

```powershell
Set-Location D:\yixing-app
pwsh -File .\scripts\app.ps1 -Action check
git diff --check
```

结果：检查脚本退出码 0；21 个 Dart 文件格式检查为 0 处变化；静态分析 `No issues found`；44 项正式测试全部通过，包含 C03/C04 既有回归和本轮新增的 5 项测试。`git diff --check` 退出码 0，没有空白错误。

原样执行首轮补充验收用例，未修改用例或放宽断言：

```powershell
Set-Location D:\yixing-app\app
& D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test --no-pub .dart_tool/c05_c06_review_test.dart --reporter expanded
```

结果：退出码 0，原来复现问题的 3 项探针全部通过。这 3 项独立于正式 44 项测试，不合并计数。

本轮证据：

- 全量检查：`.runtime/c05-c06-rereview-check.log`
- 原验收探针：`.runtime/c05-c06-rereview-probes.log`
- 空白检查：`.runtime/c05-c06-rereview-diff-check.log`

本轮主 agent 仅更新本审查记录与 `C05-C06-checks.md` 的验收状态，没有修改业务源码、正式测试或首轮探针，没有提交、推送、重置、恢复或清理工作区。C03/C04 的既有修复、服务端两个配置文件和管理端登录背景图片的差异继续保留；服务端配置和该图片未纳入本次验收。

验收边界保持不变：Asia/Shanghai 与 UTC 为当前支持范围；定位、轨迹、地图、媒体、账号和同步仍属后续任务；未启动后端、MySQL 或 Redis。Windows Widget 检查不能替代移动平台构建、实体小屏、真实系统键盘及 release 行为验证。
