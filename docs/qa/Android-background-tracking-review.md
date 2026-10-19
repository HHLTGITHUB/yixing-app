# I02 后台轨迹主 agent 复审记录

> 最新结论（2026-09-30，再次独立复审）：并发恢复 token 失效 P2 已在 Windows 确定性回归及源码审查范围关闭；105 项正式测试和原四组 9 项独立探针通过。本次未发现新的已确认阻断问题。I02 整体继续进行中，真实 Android 服务、前台旧修复、I05 和 iOS 范围仍待验；详见文末“并发恢复修复后的再次独立复审”，历次失败证据保留

## 第一轮复审（原记录）

> 复审结论：**未通过，待修复后复审**；确认 2 项 P1、2 项 P2
> 工程：`D:\yixing-app`；审查现有未提交工作区，不以子 agent 报告代替验证
> I05 仍为待真机实测；本轮未修改业务源码、正式测试、依赖、平台配置或 Git 忽略规则，未提交或推送

## 1. P1：摘要刷新将 Future 返回给 setState，debug 下必现异常

位置：`app/lib/features/journeys/presentation/journey_detail_page.dart:53-56`

`setState(() => _trackingSummary = tracking.summary(widget.tripId))` 的箭头表达式返回了赋值结果，即 `Future<TrackingSummary>`。Flutter debug 会抛出 `setState() callback argument returned a Future`，而真实入口 `main.dart:23-26` 始终注入轨迹 repository。

- 打开旅程详情并停留 5 秒，即由 `Timer.periodic` 触发，不需要任何定位权限、网络或 GPS 条件
- 开始采集的原生命令即使成功，紧接着 `_refreshTracking()` 也会抛错，被 `_startTracking` 捕获并误报“轨迹未开始”；catch 中再次刷新又抛出异常
- 开始、暂停、继续、结束后的主动刷新均走同一逻辑。此问题明确针对当前交付的 debug APK 和调试流程，不能推断 release 也会执行同一断言

独立探针已复现定时断言及“start 命令成功却显示未开始”两条路径。原 74 项测试未覆盖注入真实 TrackingRepository 后的页面交互。

修复方向：用不返回 Future 的同步块更新字段，将摘要刷新错误与采集命令失败分开处理；补充带 repository 的详情页定时与启停回归。

## 2. P1：通知使用 API 26 接口，但 APK 仍允许 API 24/25 安装

位置：`app/android/app/src/main/kotlin/com/yixing/app/TrackingService.kt:82-83`、`:116`

当前 Flutter Gradle 的最低版本和合并 Manifest 均为 `minSdkVersion=24`。服务却无版本保护地构造 `NotificationChannel`、调用 `createNotificationChannel`、使用 `Notification.Builder(context, channelId)`。这三处要求 API 26，API 24/25 进入开启记录路径会遭遇缺失类/方法错误，现有 `catch (Exception)` 不能兜住此类链接错误。

JDK 17 下独立执行 `:app:lintDebug`，得到 3 项 `NewApi` 错误，全部对应上述代码。Android 12 设备正常构建/安装不能覆盖最低版本兼容性。本轮没有 API 24/25 真机或模拟器，不声称已实际跑出该平台崩溃。

修复方向：API 26 以下使用兼容通知构造且不创建渠道；如确需提高最低版本，应先说明兼容性影响，不能只压掉 Lint。

## 3. P2：轨迹桥接异常会阻断旅程状态操作或留下错误页面状态

位置：`app/lib/features/journeys/presentation/journey_detail_page.dart:63-85`

新增轨迹逻辑共用仅捕获 `TripRepositoryException` 的外层 try：

- `summary()` 在旅程状态事务之前无条件执行。模拟 `runningTripId` 返回 PlatformException 后，纯手动旅程点击暂停也不会进入暂停事务，数据库仍为 ACTIVE，异常未转成页面可操作提示
- `stop()` 在暂停/结束事务提交后、`_trip` 刷新前执行。模拟 stop 失败后，数据库已经 PAUSED，但页面继续显示“进行中”和“暂停旅程”，无法正常继续

两条均通过真实 SQLite 内存库与模拟 MethodChannel 复现。故障注入不是设备已发生对应系统异常的证明，而是已确认的错误处理分支缺陷；第二条与第 1 项的 setState 断言独立，失败发生在刷新之前。

修复方向：手动旅程状态事务不要依赖非必要的原生摘要查询；成功提交后先按数据库事实刷新旅程。服务启停失败单独提示并刷新轨迹状态，避免将已成功的业务操作显示成未发生。

## 4. P2：非 Android 平台展示无法成功的后台记录入口

位置：`app/lib/features/journeys/presentation/journey_detail_page.dart:318-326`；来源：`app/lib/main.dart:23-26`

`main` 在所有平台注入 TrackingRepository，页面仅用 repository 是否为空判断是否显示采集区。iOS/桌面因此也显示可点击的“开始记录轨迹”，并弹出“离开页面或锁屏仍会记录位置”的确认说明，但 `TrackingRepository.start()` 对非 Android 平台必定抛出“当前平台暂不支持轨迹采集”。

iOS 平台覆盖值的 widget 探针确认了错误入口。此结果仅是 Windows widget 验证，不是 iOS 构建或设备测试。

修复方向：摘要读取与采集能力分别判断；不支持的平台保留本机旅程和已有摘要，隐藏或禁用采集动作，并说明 Android 限定能力。

## 已核对的设计与边界

- 路径限定、v4 校验、每连接外键、5 秒忙等待均在原生入口；Flutter 负责迁移，原生不重新建库
- 原生保存事务中同时检查旅程 ACTIVE/未删除、当前会话与段，再写入；Flutter 暂停/结束在同一事务内更新旅程、关闭段和清除可写会话。从当前 SQL 顺序未发现已确认的跨事务越界写入缺陷，但没有进行真实 Flutter/原生双连接并发压力实验
- 老轨迹点保持可空 `segment_id`；Windows 正式测试中的 v3 文件升级、旧数据及外键测试通过。设备真实 v3→v4 升级仅保留子 agent 历史证据，本轮没有重新迁移用户数据库
- 销毁时清空旅程/段并递增 generation，定位回调切回主线程检查身份；这轮源码核对支持其防迟到回调意图，但现有原生测试不启动 TrackingService，不能证明真实销毁竞态已通过
- 不引入新依赖，不复制开源实现，未扩大到地图旧 P2 修复验收、D 阶段或 iOS 后台采集

## 独立验证

命令从工程根目录执行，表中标注目录的除外；Gradle 使用 `C:\Program Files\Java\jdk-17.0.18`。

| 命令 / 检查 | 本轮结果 |
| --- | --- |
| `scripts/app.ps1 -Action check` | 退出 0，Dart 格式、analyze 和原有 74 项 Flutter 测试通过 |
| `scripts/app.ps1 -Action apk` | 退出 0，Android debug APK 重建通过；未用构建成功替代功能验收 |
| `app/android`：`./gradlew.bat :app:lintDebug --no-daemon` | 退出 1，5 errors / 11 warnings；3 项 NewApi 属于问题 2，另 2 项是本机忽略文件 local.properties 的路径转义错误，未擅自修改配置 |
| `app`：`D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\i02-review-probes.dart` | 退出 1，5 项回归预期全部失败：定时刷新、启动成功误报、摘要错误阻断暂停、停止错误造成状态不一致、iOS 错误入口。失败用于复现问题，不算功能通过 |
| `app/android`：`./gradlew.bat :app:assembleDebugAndroidTest --no-daemon` | 退出 0，Android 测试 APK 构建通过 |
| `adb shell am instrument -w com.yixing.app.test/com.yixing.app.TrackingInstrumentation` | 退出 0，UROVO i6310 Pro / Android 12 输出“TrackingStore 原生 SQLite 测试通过” |
| `git diff --check` | 退出 0；既有文件有 CRLF 提示，无空白错误 |

原生测试运行前确认未有 TrackingService 运行，并核对已安装主 APK、测试 APK 与重建前本机交付产物 SHA-256 一致。该测试仅在临时缓存库执行，未读取真实轨迹、未清库或卸载。主 APK 原 SHA-256 为 `0a7c78dd0f8bec78ac02bc0451acb4e7be37e7f1b00abbf6c9fdd32ee6b5c0ca`，测试 APK 为 `4fba11fea102c57a607e4555b5751cc397daba959a77b16ad2276ea21bf77311`；本轮重建没有另行安装。

审查探针保存在同目录 `i02-review-probes.dart`，不混入常规 `app/test`，使用测试内存库及模拟桥接。它们断言应有行为，修复后应全部转绿，不应通过删掉断言或模拟为成功来关闭问题。首次执行曾因探针工作目录错误未找到文件；之后调整异步异常隔离和平台覆盖值清理，以上结果仅采用最终 5 项探针的完整输出。

原始命令日志保存在忽略目录 `.runtime/reviews/i02-20260925/`，文件名沿用本机 UTC+8 运行时日志标记，不包含真实轨迹与密钥。

## 状态与下一步

**I02 后台部分：第一轮复审未通过，2 项 P1、2 项 P2 待修复；I05：待真机验证。** 修复后先重跑 74 项正式测试、5 项审查回归、Android NewApi 检查及构建，再复审启停和服务生命周期。API 24/25、Android 13+ 通知权限、Android 14+ 服务限制及 iOS 分别记录验证范围。

I05 仍需持设备完成前台移动、离开地图、至少约 30 分钟锁屏行走、暂停间隔、继续新段、结束停止记点、重开应用、系统停止、权限/网络变化，以及点数、最大间隔和电量记录。本轮原生 SQLite 测试不覆盖这些场景，不能把 I05 或整个 I 阶段记为通过。

## 第二轮复审（2026-09-25）

**结论：第一轮 2 项 P1、2 项 P2 已关闭；I02 后台部分仍未通过，新增确认 1 项 P2，待修复后复审。I05 继续待真机验证。** 上文第一轮结论保留为历史记录，本节为最新结论。

### 已关闭的第一轮问题

| 原问题 | 独立复核依据 | 关闭范围 |
| --- | --- | --- |
| P1：setState 返回 Future | `_refreshTracking` 改为同步块；原定时刷新及开始成功两项探针通过 | 当前代码及 Windows widget 回归 |
| P1：API 24/25 通知 API | 渠道创建与双参数 Builder 均受 API 26 分支保护，低版本走单参数 Builder；独立 Lint 不再有原 3 项 NewApi | 源码、Lint 与 debug 构建；未运行 API 24/25 设备 |
| P2：桥接失败阻断旅程或页面状态 | 状态事务后先更新 `_trip`；服务异常独立提示；原摘要故障、停止故障探针通过 | Windows SQLite 与 MethodChannel 故障注入 |
| P2：非 Android 入口 | 采集按钮及权限入口受 `TrackingRepository.isSupported` 限制，iOS 平台 override 探针通过 | Windows 模拟平台 widget 检查，不是 iOS 真机 |

正式套件中的新增 3 项 `tracking_repository_test.dart` 测试已包含在 77 项总数内，不重复计数。原 5 项审查探针的正确行为断言保留，本轮未修改该文件。

### 新发现 P2：服务销毁后的迟到建段仍能覆盖新会话

位置：`app/android/app/src/main/kotlin/com/yixing/app/TrackingService.kt:89-98`、`:252-274`；关联 `TrackingStore.kt:54-58` 与 `save` 的当前段校验。

此前修复确实阻止了旧主线程回调重新创建定位客户端，但身份核对发生在 `nextStore.start(requestedTrip)` **提交数据库之后**。`onDestroy` 调用的 `worker.shutdown()` 不取消已提交的工作，旧 worker 可能仍在排队、等待数据库或调度。旧、新服务实例各有独立 executor，而原生 `start` 只校验旅程当前 ACTIVE 和时间，不校验本次启动请求是否已失效。

允许发生的顺序为：

1. 旧服务接到开始命令，其建段任务尚未取得写事务
2. 用户暂停，旧服务销毁；用户继续并重新开始轨迹，新服务成功创建段 B
3. 旧任务随后进入 `TrackingStore.start`；此时旅程已恢复 ACTIVE，时间也有效，于是把 B 标为 INTERRUPTED，创建段 A，并把 `current_segment_id` 改为 A
4. 旧任务的主线程回调发现服务已销毁，再执行 `interrupt(A)`，将当前段清空；这无法恢复已被覆盖的 B
5. 新服务下一次保存 B 的位置时，当前段检查返回 false，`handleLocation` 进入 `shutdown(true)`，导致用户刚恢复的记录停止。若尚无下一条有效回调，静态 `runningTripId` 还可能短暂显示服务在运行

这不是要求补做 I05 才能判断的纯验证缺口，而是当前取消范围仅保护客户端、未保护数据库所有权的代码缺陷；也不表示已在目标手机实测出该调度顺序。

**独立证据：** 新增 `docs/qa/i02-lifecycle-review-probes.dart`，使用独立临时 SQLite 文件和两个连接，从当前 `TrackingStore.kt` 提取建段、中断和保存资格检查 SQL，配合真实 `TripRepository.pause/resume` 重放上述顺序。新段在迟到操作前可保存，操作后输出：

```text
审查证据：新服务 save 候选=0，会话=INTERRUPTED，当前段=null
Expected: length 1
Actual: []
```

探针断言正确行为，当前为 1 项失败。它验证的是 SQL 交错结果，不启动 Android 服务、不模拟定位、不读取真实数据，也不是 Flutter/原生真实并发压力或设备生命周期复现。

**修复要求：** 将取消/启动身份校验覆盖到建段写事务，或以跨服务实例的串行控制保证失效任务不能在新请求之后接管会话；校验与写入需要具有一致的原子性，不能只把判断搬到写事务外。保留旧段清理时的段身份保护，并补上“旧服务销毁—新会话已提交—旧启动迟到”的确定性回归。

### 本轮实际执行

日志目录：`.runtime/reviews/i02-round2-20260925/`，沿用忽略规则，仅保存本机证据。

| 命令 / 检查 | 结果 |
| --- | --- |
| 根目录：`scripts/app.ps1 -Action check` | 退出 0；格式检查、analyze、77 项正式测试通过，包含 v3→v4 临时文件库迁移与旧点保留测试 |
| `app`：`flutter --no-version-check test ..\docs\qa\i02-review-probes.dart` | 退出 0；原 5 项独立探针全部通过 |
| 根目录：`scripts/app.ps1 -Action apk` | 退出 0；重新构建 Android debug APK |
| `app/android`，JDK 17：`:app:lintDebug :app:assembleDebugAndroidTest --continue --no-daemon` | 总退出 1；测试 APK 任务成功，Lint 为 2 errors / 11 warnings；2 errors 均是忽略文件 `local.properties` 的 PropertyEscape，未修改本机配置或增加抑制 |
| `app/android`，JDK 17：`:app:assembleDebugAndroidTest --no-daemon` | 单独重跑退出 0；确认测试 APK 构建成功 |
| `app`：`flutter --no-version-check test ..\docs\qa\i02-lifecycle-review-probes.dart` | 退出 1；新增 1 项迟到建段探针失败，见上节，不计入 77 项正式测试 |
| `git diff --check` | 退出 0；既有 CRLF 提示保留；该命令本身不覆盖未跟踪文件 |

新增探针第一次从仓库根目录运行时因没有 `pubspec.yaml` 退出，改在 `app` 后成功执行测试并得到上述业务断言失败；不把工作目录错误计为缺陷证据。

### 范围和后续

- 本轮仅改 QA、计划与任务摘要，新增独立审查探针；未修改业务实现、正式测试、依赖、平台配置、Git 忽略规则，未提交或推送
- 检测到 Android 12 设备连接且没有 TrackingService；未安装本轮 APK、未运行设备 instrumentation，也未读取或修改设备真实数据库。此前 Android 12 原生测试和真实库迁移仍为历史证据
- 新探针是两个连接的确定顺序重放，不宣称已经完成跨端并发压力。服务销毁/重建实测、真实数据库迁移复测、API 24/25、Android 13+ 通知权限、Android 14+ 服务限制仍待验证
- I02 后台状态为“第二轮未通过，原 4 项关闭、新 1 项 P2 待修复”；前台地图原待复审项目不在本轮范围，不据此关闭
- I05 仍待至少约 30 分钟锁屏行走、暂停间隔、新记录段、结束停点、重开应用、系统停止、权限/网络变化，以及点数、最大采样间隔和耗电记录，不能把 I05 或整个 I 阶段记为通过


## 第三轮修复验证（2026-09-25，待独立复审）

**结论：第二轮新增 P2 已按要求修复，代码与本地验证通过；I02 后台尚未验收，待独立复审；I05 继续待真机验证。** 第二轮原始失败探针和未通过结论保留在上文，不以本节覆盖历史证据。

### 修复内容

- Flutter `TrackingRepository.start()` 生成单调递增的 `requestToken`，在启动前写入 `tracking_session.updated_at`，通过 MethodChannel 的 `startToken` 传入 Android；桥接失败只更新仍匹配该 token 且尚未建段的会话
- `MainActivity` 拒绝缺失 `startToken`，`TrackingService` 将 token 带入 Intent 和异步建段任务
- `TrackingStore.start()` 在同一事务内、关闭旧段和插入新段之前校验 `trip_id`、`state = 'STARTING'`、`current_segment_id IS NULL` 和 `updated_at = requestToken`；旧请求失效时不创建、不接管、不清理新服务的段
- `TrackingService.fail()` 保留当前启动 token；尚未建段时调用 `TrackingStore.markFailure(tripId, requestToken, reason)`，SQL 同时匹配 `updated_at = requestToken`，旧服务的迟到失败回调更新 0 行，不会把新会话置为 `INTERRUPTED`
- 原生 instrumentation 初始会话补齐 token；迟到建段探针从当前 Kotlin 提取 guard、建段和失败清理 SQL，模拟旧 token 与新 token 的交错顺序

### 本轮实际执行

| 命令 / 检查 | 结果 |
| --- | --- |
| `app`：`flutter test ..\docs\qa\i02-lifecycle-review-probes.dart` | 退出 0；新增探针通过，证据为 `新服务 save 候选=1，会话=STARTING，当前段=new-service-segment` |
| `app`：`flutter test ..\docs\qa\i02-review-probes.dart` | 退出 0；原 5 项探针通过 |
| `app`：`flutter test test\tracking_repository_test.dart` | 退出 0；3 项追踪仓储测试通过 |
| 根目录：`pwsh -File .\scripts\app.ps1 -Action check` | 退出 0；分析无问题，77 项正式测试通过 |
| `app/android`，JDK 17：`.\gradlew.bat :app:assembleDebug --no-daemon` | 退出 0；debug APK 构建通过 |
| `app/android`，JDK 17：`.\gradlew.bat :app:assembleDebugAndroidTest --no-daemon` | 退出 0；测试 APK 构建通过 |
| `app/android`，JDK 17：`.\gradlew.bat :app:lintDebug --no-daemon` | 退出 1；2 errors / 11 warnings，仅剩 `local.properties` 的 2 项 `PropertyEscape`；原通知 `NewApi` 错误已消失 |
| 根目录：`git diff --check` | 退出 0；仅有既有 CRLF 提示 |

### 尚未覆盖的验证

本轮未安装新 APK、未运行设备 instrumentation、未复测设备真实数据库迁移。API 24/25、Android 真实服务销毁与重建竞态、Flutter/原生并发压力、30 分钟锁屏行走、系统停止、权限/网络变化和耗电仍未验证。新增探针是两个 SQLite 连接的确定顺序 SQL 重放，不等同于目标手机上的服务生命周期实测。I05 仍需真机完成锁屏外出、暂停间隔、继续新段、结束停点、重开应用、系统停止、权限/网络变化和电量记录。


## 第三轮修复后的独立复审（2026-09-25）

**结论：第一轮 2 项 P1、2 项 P2 以及第二轮迟到建段 P2 已在本轮可复现的源码与确定性 SQLite 回归范围内关闭；本轮新增确认 1 项 P2，I02 后台仍未通过，待修复后复审。I05 继续待真机验证。** 本轮未修改业务实现、正式测试、依赖或平台配置，未提交或推送。

### 已关闭的第二轮问题及边界

- `TrackingStore.start()` 在建段事务开始、关闭旧段和插入新段之前校验 `requestToken`、`STARTING` 和空 `current_segment_id`；旧服务的迟到建段不能接管新服务的段。
- `TrackingStore.markFailure()` 同时匹配旧启动 token；旧服务的迟到失败清理更新 0 行，不会把新会话置为 `INTERRUPTED`。
- `docs/qa/i02-lifecycle-review-probes.dart` 通过了“新服务段仍可保存，旧 token 失败清理不覆盖新会话”的确定性回归；原 5 项 I02 探针和 77 项正式 Flutter 测试也通过。

上述结论是源码、SQLite 入口重放和本地构建范围内的关闭，不等同于真实 Android 服务销毁/重建竞态已在设备上通过。

### 新发现 P2：进程消失后的残留当前段阻断明确恢复

位置：`app/lib/features/tracking/data/tracking_repository.dart:136-145`、`app/lib/features/journeys/presentation/journey_detail_page.dart:334-340`；关联 `app/android/app/src/main/kotlin/com/yixing/app/TrackingStore.kt:41-64`。

复现条件是系统强停、进程被回收或其他未执行 `onDestroy` 的退出路径：旅程仍为 `ACTIVE`，`tracking_session` 仍为 `enabled = 1`、`state = 'RECORDING'`，且 `current_segment_id` 保留旧段。重新打开应用后，`runningTripId` 为空，所以摘要显示“记录中断，请在前台确认继续”，页面也提供“确认继续记录”。但 `TrackingRepository.start()` 在桥接 Android 服务前执行：

```sql
UPDATE tracking_session
SET state = 'STARTING', error = NULL, updated_at = ?
WHERE trip_id = ? AND current_segment_id IS NULL
```

由于残留 `current_segment_id` 不为空，更新 0 行并抛出“已有轨迹服务正在处理该旅程”；`start` MethodChannel 不会被调用，用户无法按页面承诺直接恢复。已有旧点不会丢失，但恢复路径被阻断；目前只能先走暂停再继续这一间接路径，不能替代页面提供的明确恢复操作。

**独立证据：** `docs/qa/i02-recovery-review-probes.dart` 使用真实 `AppDatabase`、`TripRepository` 和 `TrackingRepository`，在临时 SQLite 文件中种入 ACTIVE 旅程、旧段、旧点和残留会话，关闭并重开数据库后模拟 `runningTripId = null`。探针实际输出：

```text
审查证据：重开后 running=false，start 调用=0，错误=Bad state: 已有轨迹服务正在处理该旅程，当前段=orphan-segment，旧点数=1
```

正确行为断言为“无错误、发出 1 次新的原生启动请求、保留旧点”，该测试 1 项失败；同一探针的“原生服务仍存活时不得重复启动”场景通过。该探针是仓库入口和文件库重放，不是 Android 进程终止真机复现。

**修复要求：** 需要安全地区分“原生服务仍存活”和“残留孤立会话”：在确认 `runningTripId` 为空后，以事务方式结束或封存旧段、生成新的启动请求身份并交给原生服务；同时保留 `requestToken` 对迟到建段和迟到失败清理的保护。不能仅无条件删除 `current_segment_id` 或直接放宽并发 guard，否则会重新打开存活服务覆盖当前段的风险。

### 本轮实际执行

日志目录：`.runtime/reviews/i02-round3-20260925/`，包含探针、构建和检查输出。

| 命令 / 检查 | 结果 |
| --- | --- |
| `app`：`flutter test ..\docs\qa\i02-recovery-review-probes.dart` | 退出 1；恢复场景失败，输出见上文；服务存活保护场景通过 |
| `app`：`flutter test ..\docs\qa\i02-lifecycle-review-probes.dart` | 退出 0；迟到建段与旧 token 失败清理探针通过 |
| `app`：`flutter test ..\docs\qa\i02-review-probes.dart` | 退出 0；原 5 项 I02 探针通过 |
| `app`：`flutter test test\tracking_repository_test.dart` | 退出 0；3 项测试通过，已计入正式套件总数 |
| 根目录：`pwsh -File .\scripts\app.ps1 -Action check` | 退出 0；分析无问题，77 项正式 Flutter 测试通过 |
| `app/android`，JDK 17：`:app:assembleDebug --no-daemon`、`:app:assembleDebugAndroidTest --no-daemon` | 均退出 0；debug APK 和测试 APK 构建通过 |
| `app/android`，JDK 17：`:app:lintDebug --no-daemon` | 退出 1；2 errors / 11 warnings，仅为本机 `local.properties` 的 2 项 `PropertyEscape`；通知 `NewApi` 错误未再出现，未修改本机配置 |
| 根目录：`git diff --check` | 退出 0；保留既有 CRLF 提示 |

### 尚未覆盖的验证

本轮未安装新 APK、未运行 instrumentation、未复测设备真实数据库迁移，也未验证 API 24/25 真机通知、真实服务销毁与重建、跨端并发压力、系统停止、权限/网络变化和耗电。I05 仍需真机完成前台移动、离开地图、至少约 30 分钟锁屏行走、暂停间隔、继续后的新记录段、结束后停止记点、重开应用、系统停止、权限/网络变化，以及点数、最大采样间隔和电量记录。

## 孤立会话修复后的独立复审（2026-09-30）

**结论：待修复，I02 后台暂不通过。** 原孤立会话顺序恢复 P2 已在文件库与模拟桥接范围关闭；原恢复探针 2 项、生命周期探针 1 项及首轮探针 5 项均通过，正式 101 项通过。但新增独立竞态探针发现 1 项 P2：后一次恢复在原生层被拒绝时，已破坏前一次被接受请求的建段资格。A02-U1 已通过的局部范围不变，I05、A02-U2 及 I02 整体不关闭

### P2：被服务拒绝的并发恢复废弃了已接受请求

位置：`app/lib/features/tracking/data/tracking_repository.dart:133-135` 允许认领 STARTING 残留段；第 168～170 行覆盖 token；第 213～225 行错误回退继续写新 token。关联 MainActivity 的服务占用拒绝和 TrackingStore.start 的恢复 guard

确定性交错：

1. 同一孤立会话发起 A、B 两次明确恢复；两次原生状态查询都先返回无占用
2. A 的数据库事务完成，写入 token A；原生接受 A，服务已进入启动中，但 worker 尚未建段
3. B 的数据库事务随后进入，读到 A 写入的 STARTING、旧段和 token A；当前实现把这些新值当作可恢复快照，成功覆盖为 token B
4. B 调用原生 start，被 MainActivity 的服务占用检查以 tracking_busy 拒绝
5. B 的错误处理恢复 previousState = STARTING，却写入更新的 token C；A 携带的 token A 再也不满足当前原生建段 guard

因此两个调用中 A 已返回请求成功，B 被拒绝，但 A 无法建段。按 TrackingService.queueStart 的失败路径，A 会进入失败/关闭处理，而其旧 token 的条件清理也不能清除 B 留下的 STARTING。普通用户操作可再次重试，但本次已接受的恢复被另一拒绝请求破坏，不满足连续启动和并发隔离要求

实测输出：

```text
已接受请求=1790699806388，当前 token=1790699806409
迟到请求错误=PlatformException(tracking_busy, null, null, null)
已接受请求建段资格=0
Expected: length 1; Actual: []
```

独立探针：[i02-start-race-review-probes.dart](./i02-start-race-review-probes.dart)。运行生产 TrackingRepository 和真实内存 SQLite；仅延迟第二次事务进入，保持 A/B 请求顺序，模拟状态查询之后数据库操作排队。桥接模拟原生的 activeTripId 占用拒绝；建段资格查询从当前 TrackingStore.kt 提取。**这是仓库/SQL 层的确定性边界验证，不是 Android 线程调度或服务失败的真机复现**

现有 7 项正式新增回归只覆盖状态查询时已占用、顺序无占用重试或旧 token 条件更新，没有覆盖“双方先看到空闲，后一个写库时已有请求被服务接受”的边界。事务内先读后写的条件比较只能防止该事务内快照失配，不能证明此前的原生空闲结果仍然有效

修复要求：

- 让服务占用与恢复请求认领有一致的请求身份约束，避免被拒绝的请求先撤销已接受请求；可选择合适的串行化或原生认领方案，但必须覆盖实际多入口和服务边界
- 不以再加一次无原子保护的状态查询作为完整修复，不无条件恢复旧 token，也不移除迟到建段/失败清理 guard
- 保持真实进程退出后的明确恢复、旧段/旧点保留、失败重试、暂停/结束/删除的失效保护
- 保留并通过本探针；补“前一次服务已启动但尚未建段”和“前一次已建段”的正式交错回归，失败请求不得改变有效会话
- 若调整桥接协议，说明 Flutter 与原生双方的身份和失败语义；不要扩展为 U2 页面改造

### 本轮独立执行与限制

日志目录：`D:/yixing-app/.runtime/reviews/i02-orphan-review-20260930/`

| 实际命令 / 检查 | 结果 |
| --- | --- |
| 根目录 `pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 退出 0；格式 38 文件 0 改动，analyze 无问题，101/101 正式测试通过（包含新增 7 项）；check.log |
| app 下 `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\i02-recovery-review-probes.dart ..\docs\qa\i02-lifecycle-review-probes.dart ..\docs\qa\i02-review-probes.dart` | 退出 0；原探针 2+1+5，共 8/8；original-probes.log |
| app 下 `D:\yixing-tools\flutter\bin\dart.bat format ..\docs\qa\i02-start-race-review-probes.dart` | 退出 0，只格式化本轮新增独立探针 |
| app 下 `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\i02-start-race-review-probes.dart` | 退出 1；新增 1 项失败；race-probe.log |
| app/android，JDK 17：`.\gradlew.bat :app:assembleDebug :app:assembleDebugAndroidTest :app:lintDebug --continue --no-daemon` | 整体退出 1；两个 assemble 任务完成，测试 APK 任务 UP-TO-DATE；lintDebug 失败，2 项 PropertyEscape error、11 warnings；android-check.log |
| APK 哈希 | debug 为 10F2A9F5677729357D251BACB8D22AAB8C3CCEDF1F02BB44CAEFB051F3D14F1C；测试 APK 为 47D9831C6974A6F4A87C1F757C44B86F3F65DEF081ADA65D712402FA9E6AC2FC，与交付记录一致 |
| `D:\yixing-tools\android-sdk\platform-tools\adb.exe devices` | 退出 0，无连接设备；未安装、未运行 instrumentation 或真实进程退出恢复 |

Lint 的两项 error 仍在本机 local.properties，本轮未修改该配置；不能把整个 Gradle 命令记为通过。未验证 Android 服务实际时序、API 24/25、权限/网络变化、I05 锁屏外出或 iOS/macOS

本轮只新增独立探针、追加本报告并同步计划/tracks；不修改生产实现、正式测试、实现方自检或旧探针。改动范围和 git diff --check 结果见同目录 scope-audit.json、diff-check.log。HEAD 保持 26a39921539ce9571fe49dcd11b22ee92a52ac3b，未提交或推送

## 并发恢复修复后的再次独立复审（2026-09-30）

**通过本次缺陷修复范围：并发恢复 token 失效 P2 已关闭。** 原失败探针重跑通过，已接受请求 token 与数据库当前 token 相同，原生 SQL 建段资格为 1；迟到请求在写库前退出。本次源码审查与确定性测试未发现新的已确认阻断问题。结论覆盖当前应用主 isolate 的多个仓库实例和合成 SQL 时序，不将其提升为真实 Android 服务并发已验收

### 修复核对

- TrackingRepository 在服务查询前记录按数据库路径/旅程共享的代数和 inFlight；进入事务后检查是否已有认领。第一次认领在事务内推进代数，桥接及 token 条件回退结束才释放；先取得空闲结果的迟到请求不能再改写有效 token
- 检查了正式回归中两个仓库实例的调用：桥接未答复、服务启动中未建段，以及已经建段保存新点时，后一次请求均不能改变已接受请求或有效段。通知授权异常独立处理，不撤销已接受的采集 token
- MainActivity 在返回 start 成功前调用 reserveStart；processingTripId 包含 pending 名额，服务以匹配的 trip/token 消费名额。同步启动失败释放名额，停止时可取消尚未消费的请求；30 秒到期后需要用户明确重试
- TrackingStore 的旧段、token、旅程 guard 及失败/段身份清理仍保留；普通孤立会话恢复、旧点保留、暂停/结束/删除的原回归通过
- 未消费名额的迟到 Intent 使用 stopSelf(startId)。核对了 [Android Service API](https://developer.android.com/reference/android/app/Service#stopSelf(int)) 与 [服务概览](https://developer.android.com/develop/background-work/services)：按 startId 停止可避免旧请求结束时停止后续启动。本轮只核对源码及 API 语义，未执行真实回调

### 独立执行结果

日志目录：`D:/yixing-app/.runtime/reviews/i02-start-race-rereview-20260930/`

| 实际检查 / 命令 | 结果 |
| --- | --- |
| 根目录 `pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 退出 0；格式 38 文件 0 改动，analyze 无问题，105/105 正式测试通过（含恢复文件 11 项）；check.log |
| app 下 `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\i02-recovery-review-probes.dart ..\docs\qa\i02-lifecycle-review-probes.dart ..\docs\qa\i02-review-probes.dart ..\docs\qa\i02-start-race-review-probes.dart` | 最终退出 0，2+1+5+1 共 9/9 通过；original-probes-rerun.log。首次与正式检查重叠运行时 sqlite3.dll 被占用，工具启动失败退出 1，记录于 original-probes.log；待正式检查结束后单独重跑成功，无测试断言被放宽 |
| 原竞态探针实测 | 已接受 token=1790736617318，当前 token=1790736617318，建段资格=1；迟到请求返回 StateError，未发出第二次原生 start |
| 原探针核对 | 三份旧探针 SHA-256 与前次独立复审基线一致；竞态探针人工读回，保留原 accepted 数量及建段资格断言。本轮未修改任何探针 |
| app/android，JDK 17：`.\gradlew.bat :app:assembleDebug :app:assembleDebugAndroidTest :app:lintDebug --continue --no-daemon` | 整体退出 1；assembleDebug 完成，assembleDebugAndroidTest UP-TO-DATE，lintDebug 失败。仍为 local.properties 两项 PropertyEscape error、11 warnings；android-check.log |
| APK SHA-256 | debug：EB11BCFC182D0B8EEE9E942735D2934DC4E77892E3B0FB70FC2AF3768A2EE196；测试：32C2F16D9AEF63609A796DB7B7427E20925CDC51B1E71AA48BFACFB792CCE978；均与交付记录匹配 |
| `D:\yixing-tools\android-sdk\platform-tools\adb.exe devices` | 退出 0，无连接设备；adb-devices.log。未安装、未运行 instrumentation |

### 当前状态与限制

本次并发恢复 P2 在本地确定性范围关闭；I02 状态改为“进行中，本次 P2 已关闭，平台实测待验”，不标整体已完成，也不继续等待已经完成的本次复审。当前应用使用同一主 isolate；多引擎/跨 isolate 实际时序不在本次通过范围

Android 新启动名额 instrumentation 仅编译，服务启动/销毁/重建、名额到期与迟到 Intent、真实进程退出恢复、API 24/25 和权限/网络变化仍需设备验证。Lint 本机配置错误保持未通过；I05 锁屏外出、iOS/macOS 以及前台地图旧修复分别跟踪。A02-U2 可按依赖实施布局和已有状态接入，真实恢复与连续记录的手机验收要补设备证据；U1 原局部验收不变

本轮只更新本复审、计划和 tracks，没有修改生产代码、正式测试、独立探针、配置或依赖。git diff --check 和文件范围核对见同目录 diff-check.log、scope-audit.json；工作区既有修改保留，HEAD 不变，未提交或推送
