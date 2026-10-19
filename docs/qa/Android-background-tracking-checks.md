# I02 后台轨迹与 I05 原型验证记录

> 日期：2026-09-24；工程：`D:\yixing-app`；基线：`codex/b02-ios-testflight` / `26a3992`
> 本次修复交付（2026-09-30）：I02 孤立会话恢复 P2 已完成自检，待主 agent 独立复审；见本文件末尾新增章节，设备进程退出恢复仍未验证
> 最新状态（2026-09-25）：第三轮修复后的独立复审确认迟到建段与迟到失败清理的 token 防护在确定性回归范围内通过，但发现进程消失后残留当前段会阻断明确恢复的新 P2；I02 后台仍未通过，I05 仍待真机。完整证据见 [第三轮修复后的独立复审](./Android-background-tracking-review.md#第三轮修复后的独立复审2026-09-25)，本文件保留历次交付记录

## 目标与修改范围

Android 旅程详情显式开启轨迹记录，暂停、继续和结束与本机轨迹保持一致。纯手动旅程、独立地图和非 Android 平台仍可使用已有功能。本批不绘制完整路线，不做漂移优化、停留识别、媒体、云同步或 iOS 后台定位。

代码涉及 Android `TrackingService.kt`、`TrackingStore.kt`、`MainActivity.kt`、Manifest、Flutter `tracking_repository.dart`、旅程详情、`TripRepository` 和 SQLite v4 迁移。原生定向测试在 `src/androidTest`，Flutter 迁移回归在 `database_test.dart`。本地计划与交接文档同步；不提交、不推送。

## 复用评估

| 来源 | 功能与维护 | 许可和结论 |
| --- | --- | --- |
| [android/platform-samples](https://github.com/android/platform-samples) | Android 官方持续更新的平台示例；用于核对前台服务、位置权限及 API 版本要求；示例中定位链路基于 Google 服务，与本项目高德客户端不同 | Apache-2.0；仅参考规则，未复制源码或新增依赖 |
| [android/location-samples](https://github.com/android/location-samples) | 官方旧样例，2023 年归档，不能代表 targetSdk 36 的完整要求 | Apache-2.0；不采用旧实现 |
| [amap-demo/android-o-backgroundlocation](https://github.com/amap-demo/android-o-backgroundlocation) | 高德 Android O 时代后台示例，2020 年后缺少相应系统版本适配证据 | 不复制其源码，沿用工程中已固定的官方高德 SDK |
| 高德官方 Android 合包 | 当前地图已经验证版本 `11.3.100_loc11.3.000_sea9.8.1`；避免叠加第二个定位插件和依赖树 | 专有 SDK，原有来源与发布限制见 `docs/open-source.md` |

系统依据：[Android 前台服务类型](https://developer.android.com/about/versions/14/changes/fgs-types-required)、[从前台启动限制](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start)、[位置权限与锁屏](https://developer.android.com/develop/sensors-and-location/location/permissions)。本批只从可见 Activity 的明确操作启动 location 类型前台服务，不申请 `ACCESS_BACKGROUND_LOCATION`，不做系统强制停止后的静默重启。

## 采集、数据库和页面职责

- `TrackingService` 持有唯一持续高德客户端与前台通知；`START_NOT_STICKY`，不依赖 Activity、地图视图、Dart 定时器或 Flutter channel 存活。正常离开地图及锁屏不停止服务；从系统设置停止应用或进程回收后不自动拉起。
- Flutter `AppDatabase` 独占建库与迁移；先打开 v4，页面才可发启动命令。原生 `TrackingStore` 校验传入路径与 `getDatabasePath("yixing.db")` 一致，确认 `user_version=4`，独立连接同一文件，每连接开启外键与 5 秒锁等待；所有采集写入放在单线程 worker。`sqflite` 查询点数、首末时间与段数均为 SQL 聚合。
- `TripRepository` 在旅程暂停或结束的事务中关闭当前记录段、清除可写会话，并核对轨迹点与段时间；服务随后停止。迟到回调的原生事务再次校验 ACTIVE、未删除、会话与段仍有效。继续纯手动旅程不启动服务；此前成功开启记录的旅程才尝试恢复，恢复生成新段。
- `tracking_session` 记录用户启用意图、当前段、启动、记录、暂停、中断和结束状态；`tracking_segment` 保存每段起始、已知结束与原因。v4 只为 `track_point` 增加可空 `segment_id`；旧点保持 `NULL`，不补造历史段。进程意外消失后的段标记中断时保持未知结束时间，重新开始新段。
- 原始 SDK 时间、经纬度、精度和 `GCJ02`/`WGS84` 写入 `track_point`；地图转换只用于标记。开始前缓存、非法坐标/时间/精度和失败回调不写。相同样本在同一段使用稳定 UUID，`INSERT OR IGNORE` 避免重试重复。每点事务提交后才更新“已保存”摘要；不积累整趟轨迹内存缓冲。

## 状态、权限与中断

`ACTIVE` 仅表示旅程进行中，页面用原生服务当前运行状态与数据库会话共同判断。服务启动中或等待首点显示等待；成功提交后显示记录中；服务不存在则显示中断，允许用户在前台确认继续。90 秒没有成功保存有效新点时中断，存储异常、权限撤回、系统定位关闭也停止服务。重复开始在服务端幂等；已有段与采集客户端不会重复创建。

Android 13+ 通知权限单独请求，拒绝不会作为定位失败；Android 14+ 声明 `FOREGROUND_SERVICE_LOCATION` 与 `location` 服务类型。通知点击返回应用；通知权限拒绝时系统可能只在任务管理界面展示前台服务，仍需真机确认各版本行为。撤回高德同意会停止地图预览和采集；系统强制停止后不会自动恢复。数据库旧状态不代表服务仍运行。

## 实际验证

| 项目 | 结果 |
| --- | --- |
| `pwsh -File .\scripts\app.ps1 -Action check` | 通过；Dart 格式、静态检查和 74 项 Flutter 测试通过，包含原有两项 P2 的地图回归及新增状态时间边界测试 |
| `pwsh -File .\scripts\app.ps1 -Action apk` | Android debug APK 构建通过；原生服务代码编译通过 |
| `test/database_test.dart` v3 文件迁移 | 通过；旧轨迹坐标系、地点、媒体、外键与可空段保留，旧 v1/v2 迁移也通过 |
| `app/android/gradlew.bat :app:assembleDebugAndroidTest --no-daemon` | 通过；原生测试 APK 构建完成，无新增第三方测试依赖 |
| `adb shell am instrument -w com.yixing.app.test/com.yixing.app.TrackingInstrumentation` | UROVO i6310 Pro / Android 12 通过；原生临时库验证同样本去重、旧缓存时间拒绝、暂停后拒写和外键。首轮发现 Android `execSQL` 不接受 `PRAGMA busy_timeout`，修为 `rawQuery` 后复测通过 |
| 设备现有 `yixing.db` v3→v4 | 安装前备份在忽略的 `.runtime/backups/i02-20260924/yixing.db`，`integrity_check=ok`；安装后真实启动 APP 并只读校验升级副本，v4、完整性和外键通过，旅程、地点、轨迹、媒体行数与备份一致；未输出真实位置 |
| `git diff --check` | 退出码 0；无空白错误，现有文件有换行符提示 |

最终 APK 本机 `apksigner verify` 通过；设备首次传输安装报告 v2 摘要不匹配，未安装成功，重试同一 APK 后 `adb install -r` 成功并重跑原生测试通过。未卸载应用或清除数据。

目前没有把 Flutter 测试、原生数据库测试或 APK 构建当作真实锁屏轨迹证据。设备为 UROVO i6310 Pro / Android 12（API 31），本轮只完成升级和原生 SQLite 测试；外出记录尚未执行，测试起止、采样间隔、点数、最大间隔和电量变化均待实测填写，不能推算。

## 真机与外出执行步骤

1. 确认设备数据已备份，安装本批 debug APK，打开旧旅程、地点和媒体，确认 v4 迁移后数据仍可见
2. 单独打开地图，不创建旅程；确认不会产生 `track_point`
3. 创建旅程，在详情明确开始记录，户外移动并核对点数与最后保存时间增长
4. 退出地图、返回首页、锁屏实际行走建议至少 30 分钟；记录起止、电量、采样间隔、最大间隔和点数
5. 暂停一段明确时间，检查无新增点；继续后确认新记录段；结束后等待确认不再记点
6. 关闭并重新打开 APP，检查摘要和轨迹保留；另验证系统停止应用后的中断提示与手动继续
7. 单独覆盖权限撤回、系统定位关闭、网络变化和恢复，并记录通知权限拒绝场景

以上场景目前均为**待验证**，尤其锁屏、最近任务移除、系统停止应用和不同厂商省电策略。Android 12 一机结果不能外推所有设备或 targetSdk 36 的全部系统版本；iOS 平台构建与后台定位未执行。

## 主 agent 复审重点

重点检查同一数据库路径及 v3→v4 迁移、原生写与 Flutter 状态事务竞态、系统回收后的旧会话显示、服务启动失败的真实原因、缓存/迟到回调与时间回拨、地图预览共享服务样本、Android 13+ 通知授权和目标机型锁屏采样。I02 实现交付记待验收，I05 只在真实完成的场景逐项记结果；不据此把 D01～D08、整个 I 阶段、M1 或发布验收记完成。

## 实现后源码复核补充

复核发现服务销毁与异步建段完成的主线程回调可交错：旧回调原先可能在 `onDestroy` 后重新创建定位客户端。已在销毁时清空当前旅程和记录段身份，使迟到回调只对旧段记中断；异步启动失败回调也只处理当前请求。高德回调先派发到服务主线程再核对代数与旅程身份，避免跨线程使用服务状态。

修复后重新执行 `pwsh -File .\scripts\app.ps1 -Action check`，Dart 分析无问题、74 项测试通过；重新执行 `pwsh -File .\scripts\app.ps1 -Action apk`，debug APK 构建通过。以指定 JDK 17 在 `app/android` 执行 `./gradlew.bat :app:assembleDebugAndroidTest --no-daemon` 构建通过；最新 APK 与测试 APK 均在 UROVO i6310 Pro 上 `adb install -r` 成功，`adb shell am instrument -w com.yixing.app.test/com.yixing.app.TrackingInstrumentation` 再次通过。此前两次直接运行 Gradle 失败分别由默认 Java 8 和在仓库根目录启动导致，调整环境与目录后通过。该原生测试只使用临时 SQLite 库，不覆盖真实服务启动、销毁竞态或锁屏移动；设备 v3→v4 数据校验为修复前独立证据。

## 主 agent 第一轮复审结果

独立重跑 74 项正式测试、Android debug APK 和原生临时 SQLite 测试通过，但新增 5 项审查回归失败，Android Lint 检出通知 API 与 minSdk 不兼容。确认 2 项 P1（setState 返回 Future、API 24/25 通知兼容）和 2 项 P2（桥接错误与旅程状态、非 Android 采集入口），本批未验收通过。具体证据、修复方向、命令及未验证范围统一保存在 [复审记录](./Android-background-tracking-review.md)，不以本文件早期构建或测试通过覆盖最新结论。

## 第一轮缺陷修复交付（待独立复审）

基线仍为 `codex/b02-ios-testflight` / `26a3992` 的未提交工作区；保留其他模块和忽略的本机配置，不提交或推送。本轮不新增依赖或第三方代码，前述开源评估继续适用。

- P1 摘要定时刷新：`_refreshTracking` 在同步 `setState` 块里仅更新 Future，后台异步查询由 `FutureBuilder` 处理；开始命令成功后不再因刷新异常误报未开始
- P1 通知 API：`TrackingService` 在 API 26 以下使用旧版 `Notification.Builder(Context)`，API 26 起才创建渠道并使用渠道构造器；`minSdk=24` 不变。此处仅经构建及 Lint 检查，尚无 API 24/25 设备运行证据
- P2 旅程与桥接：旅程状态事务成功后先刷新页面，再独立执行服务启停并单独提示失败；手动旅程无需调用原生状态桥接。无会话或已暂停摘要跳过原生查询，活动采集的桥接查询失败则显示真实错误、已保存摘要与重试入口，不把状态未知当成中断或发起重复开始
- P2 非 Android：只保留本机摘要、旅程与手动地点能力，隐藏采集入口，明确说明 Android 限定；未实现 iOS 后台采集

| 命令 / 检查 | 本轮实际结果 |
| --- | --- |
| `app`：`flutter test ..\docs\qa\i02-review-probes.dart` | 原 5 项审查探针全部通过，探针断言未改 |
| `app`：`flutter test test\tracking_repository_test.dart` | 新增 3 项仓库与页面状态回归通过：手动/暂停跳过桥接、活动会话错误保留摘要、页面重试恢复 |
| `pwsh -File .\scripts\app.ps1 -Action check` | 退出 0：格式、analyze、77 项正式 Flutter 测试通过 |
| `pwsh -File .\scripts\app.ps1 -Action apk` | 退出 0：Android debug APK 重建成功 |
| `app/android`，JDK 17：`.\gradlew.bat :app:assembleDebugAndroidTest --no-daemon` | 退出 0：Android 测试 APK 构建成功，未安装或运行本轮新产物 |
| `app/android`，JDK 17：`.\gradlew.bat :app:lintDebug --no-daemon` | 退出 1：2 errors / 11 warnings；仅剩被忽略的 `local.properties` 两项 `PropertyEscape`，原 3 项通知 `NewApi` 错误不再出现，未改本机配置 |
| `git diff --check` | 退出 0：已跟踪差异无空白错误；原有 CRLF 提示，未跟踪新文件不在此命令覆盖范围 |

新 APK 未在 API 24/25、Android 12 或更新版本设备上安装验证；第一轮的 Android 12 临时 SQLite 测试是历史结果，本轮未重跑真实设备迁移，也未执行服务销毁竞态、Flutter/原生并发压力、30 分钟锁屏外出、权限变化和耗电记录。I02 仅记修复交付、待独立复审；I05 维持待真机验证。真机执行步骤仍按上节清单逐项记录实际数据。

## 主 agent 第二轮独立复审（2026-09-25，最新结论）

**第一轮 2 项 P1、2 项 P2 已关闭；本批仍未通过，新增 1 项 P2：旧服务销毁后的迟到建段可覆盖新会话。** 客户端回调的身份检查已经修复，但原生建段在检查之前提交，旧、新服务 executor 的写入仍缺少启动请求失效保护。确定顺序的临时 SQLite 双连接 SQL 重放使新会话失效，新增 1 项审查探针失败；这不是 Android 服务或锁屏真机复现。

主 agent 独立重跑 77 项正式测试、原 5 项探针、debug APK 和测试 APK 构建通过；Lint 无原通知 NewApi 错误，仍因本机配置 2 项 PropertyEscape 退出 1。本轮未安装新 APK、未运行设备原生测试、未复测设备真实数据库迁移。API 24/25、服务销毁/重建、跨端并发压力及 I05 锁屏与耗电仍未验证。

证据、代码行号、修复要求和实际命令统一见 [第二轮复审](./Android-background-tracking-review.md#第二轮复审2026-09-25)。I02 后台改记“第二轮未通过，原 4 项关闭、新 1 项 P2 待修复”；I05 保持待真机验证。上文修复交付与第一轮记录保留为历史证据，不覆盖本节最新结论。


## 第二轮 P2 修复验证（2026-09-25，待独立复审）

第二轮发现的旧服务迟到建段问题已完成最小修复：Flutter 启动事务生成单调递增的 `requestToken`，写入 `tracking_session.updated_at` 并通过 `startToken` 传到 Android；`TrackingStore.start()` 在同一数据库事务内、任何段变更之前校验旅程、`STARTING`、空当前段和 token。失效请求在建段前直接失败，不会覆盖新服务的当前段。服务尚未建段时的 `markFailure()` 也绑定原启动 token，旧服务失败回调更新 0 行，不会把新会话改成 `INTERRUPTED`。原有数据库字段和迁移版本未增加。

| 命令 / 检查 | 本轮实际结果 |
| --- | --- |
| `app`：`flutter test ..\docs\qa\i02-lifecycle-review-probes.dart` | 退出 0；新增迟到建段探针通过，输出“新服务 save 候选=1，会话=STARTING，当前段=new-service-segment” |
| `app`：`flutter test ..\docs\qa\i02-review-probes.dart` | 退出 0；原 5 项独立探针全部通过 |
| `app`：`flutter test test\tracking_repository_test.dart` | 退出 0；3 项追踪仓储状态回归通过 |
| 根目录：`pwsh -File .\scripts\app.ps1 -Action check` | 退出 0；分析无问题，77 项正式 Flutter 测试通过 |
| `app/android`，JDK 17：`.\gradlew.bat :app:assembleDebug --no-daemon` | 退出 0；Android debug APK 构建成功 |
| `app/android`，JDK 17：`.\gradlew.bat :app:assembleDebugAndroidTest --no-daemon` | 退出 0；Android 测试 APK 构建成功 |
| `app/android`，JDK 17：`.\gradlew.bat :app:lintDebug --no-daemon` | 退出 1；2 errors / 11 warnings，仍仅为本机 `local.properties` 的 2 项 `PropertyEscape`，通知 `NewApi` 错误未再出现 |
| 根目录：`git diff --check` | 退出 0；保留既有 CRLF 提示 |

本轮未安装 APK、未运行设备 instrumentation、未复测真实数据库迁移，也未验证 API 24/25、真实服务销毁与重建、Flutter/原生并发压力、30 分钟锁屏行走、系统停止、权限/网络变化和耗电。I02 后台最新状态为“第三轮修复后的独立复审未通过：原 5 项问题及迟到建段 P2 在确定性回归范围内关闭，新增恢复 P2 待修复”；I05 继续待真机验证。

## 第三轮修复后的独立复审（2026-09-25）

独立复审确认 `requestToken` 已保护迟到建段和迟到失败清理，原 5 项探针、迟到建段探针、77 项正式 Flutter 测试及 debug/测试 APK 构建通过。但新增恢复探针发现：进程消失后 `tracking_session.current_segment_id` 的残留值会让 `TrackingRepository.start()` 更新 0 行，页面的“确认继续记录”在桥接 Android 服务前即失败，原生 `start` 调用数为 0；旧点仍保留。

I02 后台保持未通过，待修复后复审；I05 继续待真机验证。Lint 仍因未提交的 `app/android/local.properties` 两项 `PropertyEscape` 退出 1，通知 API 的 `NewApi` 错误已消除。详细复现、代码位置、修复要求和命令日志见 [第三轮修复后的独立复审](./Android-background-tracking-review.md#第三轮修复后的独立复审2026-09-25)。

## 孤立会话恢复 P2 修复自检（2026-09-30）

**状态：I02 孤立会话恢复 P2 修复已交付，待主 agent 独立复审。** 本节仅记录实现方自检，不修改上述独立复审的历史结论，不表示 I02 整体、I05、A02-U2 或任何里程碑通过。工作目录 `D:\yixing-app`，修改前分支 `codex/b02-ios-testflight`，HEAD `26a39921539ce9571fe49dcd11b22ee92a52ac3b`。开始时工作区已有大量未提交和未跟踪文件，本次没有 reset、clean、stash、提交或推送；本次相关文件原样快照及 SHA-256 记录在忽略目录 `.runtime/reviews/i02-orphan-20260929/baseline/`，其中 `tracking_repository.dart` 为 `78F5EE88A669A6BA6613D8DBC7D62A2C6869721A65BC368E54F6D21AAC0CD13B`，`TrackingStore.kt` 为 `2E24086D59347859BF1DCA39B1E27D64F4DE7BF6568C3DF3D2750C7941AC8774`，`TrackingService.kt` 为 `22B45506F3225491034072305CE7AC3E6CD2C54F96492DF480474C9E79FFB7CB`。相对 HEAD 的全部差异并非本次修改。

本次准确文件清单：

| 文件 | 本次变更 |
| --- | --- |
| `app/lib/features/tracking/data/tracking_repository.dart` | 服务状态先查、会话快照条件认领、恢复请求携带旧段身份、桥接失败按 token 回退 |
| `app/android/app/src/main/kotlin/com/yixing/app/MainActivity.kt` | 状态查询包含原生启动中服务；启动前再次检查占用并转发旧段身份 |
| `app/android/app/src/main/kotlin/com/yixing/app/TrackingStore.kt` | 旧段身份与 token 在建段事务内共同校验；恢复失败条件更新 |
| `app/android/app/src/main/kotlin/com/yixing/app/TrackingService.kt` | 请求身份穿透 Intent/worker，旧请求回调与销毁清理不覆盖新请求 |
| `app/lib/features/journeys/presentation/journey_detail_page.dart` | 显式请求后短暂显示启动等待，失败保留提示与重试入口 |
| `app/test/tracking_recovery_test.dart` | 新增 7 项合成数据正式回归 |
| `app/android/app/src/androidTest/kotlin/com/yixing/app/TrackingInstrumentation.kt` | 临时库增加旧段封存与新段写点检查，已编译、未在设备运行 |
| `docs/qa/Android-background-tracking-checks.md`、`开发计划.md`、`conductor/tracks.md` | 自检与待复审状态同步；计划文件继续仅本地维护 |

根因是进程未执行正常清理时，`tracking_session` 保留 `enabled=1`、`RECORDING` 和旧 `current_segment_id`。旧版 Flutter `start()` 只接受空当前段，所以“确认继续记录”在原生桥接前被拒绝。修改前原恢复探针在隔离文件库关闭重开后得到 `start 调用=0`、`StateError: 已有轨迹服务正在处理该旅程`，退出 1；服务存活场景原本通过。

修复只在用户明确点击或继续旅程的已有操作后发起请求。Flutter 查询原生占用时把正在启动的服务也算作占用；查询异常直接抛出。随后在 SQLite 事务内确认旅程仍 `ACTIVE`、未删除，旧段属于该旅程且未结束，并用旧段 ID、状态、`enabled`、`updated_at` 条件更新为新的 `requestToken`。Flutter **保留**旧段引用，原生 `TrackingStore.start()` 在同一写事务内再次核对旧段、token、旅程及时间边界，再将旧段 `end_reason` 记为 `INTERRUPTED`、创建新段并切换当前引用；旧段 `ended_at` 保持 `NULL`，因为进程消失的准确时刻未知，不能用重开时刻补造连续采集时长。旧点原样留在旧段，中断期间不生成点。正常首次启动仍沿用原 `enabled` 语义，未增加数据库字段、迁移或依赖。

原生入口在异步校验后、服务发起前再次检查占用；桥接失败只回退仍匹配本 token 和旧段的会话。服务 worker 建段、迟到失败、销毁清理都按 token 或段身份限制，失效请求不能接管较新的当前段。重复请求以较新的 token 生效；暂停、结束、删除事务会使原请求不再满足 `ACTIVE`/当前段条件。MethodChannel 的 `start` 返回只表示启动请求已发出，页面短暂显示“正在启动或等待首个位置”；原生接管后按实际服务和会话状态显示，30 秒内仍未接管则重新显示中断与明确重试入口。原生启动失败把会话转为可重试的中断状态，桥接立即失败保留旧段和错误提示。

合成数据检查结果：文件库重开后恢复探针发出 1 次新 `start`，旧点仍属于 `old-segment`；新增正式 SQL 重放从当前 `TrackingStore.kt` 提取恢复 guard 和建段语句，旧段 `end_reason=INTERRUPTED`、`ended_at=NULL`，旧点仍在旧段，新点属于 `new-segment`，当前引用为新段。连续恢复时较旧 token 更新 0 行；状态查询失败、同旅程服务存活和其他旅程占用均未改旧会话。暂停、结束、删除后的旧请求无法满足建段资格。上述是 Windows 合成库和 SQL 重放结果，不是 Android 服务或定位回调实测。

验证日志目录为 `.runtime/reviews/i02-orphan-20260929/`，只含测试与构建输出及修改前快照，不含真实轨迹。命令均按表中目录执行，Android Gradle 使用 `C:\Program Files\Java\jdk-17.0.18`。

| 实际命令或检查 | 退出码、数量与证据 |
| --- | --- |
| `app`：`D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\i02-recovery-review-probes.dart`（修复前） | 1；2 项中恢复场景失败、服务存活场景通过；`baseline-recovery-probe.log` |
| `app`：同一恢复探针（修复后） | 0；2/2；`final-i02-recovery-review-probes.log` |
| `app`：`D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\i02-lifecycle-review-probes.dart` | 0；1/1；`final-i02-lifecycle-review-probes.log` |
| `app`：`D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\i02-review-probes.dart` | 0；5/5；`final-i02-review-probes.log` |
| `app`：`D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test test\tracking_recovery_test.dart` | 0；新增 7/7；`tracking-recovery-test.log`。先前页面用例在 widget 虚拟时钟内打开文件库超时，改为真实异步区后通过；正式套件再次覆盖 |
| 根目录：`pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 最终退出 0；格式、analyze、正式 101/101（旧基线 94 + 新增 7）；`app-check-final-101.log`。中间两次格式检查退出 1（`app-check.log`、`app-check-rerun.log`），一次 analyze 因本次新增 4 条样式 info 退出 1（`app-check-final.log`），均已修正后重跑 |
| `app/android`：`.\gradlew.bat :app:assembleDebug :app:assembleDebugAndroidTest --no-daemon` | 最终退出 0；debug 与测试 APK 均构建；`android-build-final-after-review.log`。debug APK SHA-256 `10F2A9F5677729357D251BACB8D22AAB8C3CCEDF1F02BB44CAEFB051F3D14F1C`，测试 APK SHA-256 `47D9831C6974A6F4A87C1F757C44B86F3F65DEF081ADA65D712402FA9E6AC2FC` |
| `app/android`：`.\gradlew.bat :app:lintDebug --no-daemon` | 1；2 errors / 11 warnings；仅本机忽略的 `local.properties` 两项 `PropertyEscape` 为 error，未改该配置；`android-lint.log` 和 `app/build/app/intermediates/lint_intermediate_text_report/debug/lintReportDebug/lint-results-debug.txt` |
| `D:\yixing-tools\android-sdk\platform-tools\adb.exe devices` | 0；无连接设备；`adb-devices.log`，因此未安装本次 APK、未运行 instrumentation 或真实进程退出场景 |
| 根目录：`git diff --check` | 0；无空白错误，既有 LF/CRLF 提示；`git-diff-check.log`。未跟踪文件不受该命令覆盖，新增 Dart 文件已由 formatter/analyze 检查 |

Windows 文件库与 MethodChannel 模拟、原生 SQL 重放已通过；Android debug/测试 APK 构建通过但设备操作未完成。I02 真实前台定位、进程退出后重开、确认继续、新点归段、暂停/结束后停止记点、原生服务生命周期压力及 API 24/25 均待设备验证；I05 锁屏/外出整体仍未验收。iOS/macOS 未在本次实际验证。Android Lint 的本机配置错误未通过，构建成功不替代该检查或真机结果。

## 并发恢复 token 失效 P2 修复自检（2026-09-30）

**I02 并发恢复 P2 修复已交付，待主 agent 独立复审。** 本节是实现方自检；[孤立会话修复后的独立复审](./Android-background-tracking-review.md#孤立会话修复后的独立复审2026-09-30)中“待修复”的结论和新增探针原始失败记录均保留，不据此宣称独立验收通过。I02 整体、I05、A02-U2 和平台真机范围仍未关闭。

修改前为 `codex/b02-ios-testflight` / `26a39921539ce9571fe49dcd11b22ee92a52ac3b`，工作区原有大量未提交与未跟踪文件。本轮原样文件快照及 SHA-256 保存在忽略目录 `.runtime/reviews/i02-start-race-fix-20260930/baseline/`；其中 `tracking_repository.dart` 为 `50A54FA158A205C08D06A9195C3C4FA00EFCCD812BDF24B1E3FA978FFC30E08E`，`MainActivity.kt` 为 `8A95417FD2F2DC817B3D17588C52BBA043F07D76E64EC779FD08305B575021D5`，`TrackingService.kt` 为 `785DA851F5D89DC2186F455A71B34361F0D338B36AA8526D81D4B7899DD15343`。相对 HEAD 的旧差异不能算作本轮修改。

本轮准确修改文件：`app/lib/features/tracking/data/tracking_repository.dart`、`app/android/app/src/main/kotlin/com/yixing/app/MainActivity.kt`、`TrackingService.kt`、`app/test/tracking_recovery_test.dart`、`app/android/app/src/androidTest/kotlin/com/yixing/app/TrackingInstrumentation.kt`、本自检文档、`开发计划.md` 和 `conductor/tracks.md`。`TrackingStore.kt`、原四组独立探针、数据库迁移、依赖、U2 页面及其他模块均未修改；没有 reset、clean、stash、提交或推送。

根因是状态查询和数据库认领分离：A、B 都先读到原生空闲，A 的 token 已被服务接受后，B 仍能以事务时读到的 `STARTING` 为快照覆盖 token；B 随后被原生 `tracking_busy` 拒绝，条件回退又写入新 token，A 在 `TrackingStore.start()` 的原有事务 guard 前失效。

修复机制：

- Flutter 同一进程内各 `TrackingRepository` 实例按数据库路径与旅程共享认领代数。每次状态查询**之前**记录代数及是否已有未完成认领；事务开始后若代数变化或认领仍在进行，直接拒绝而不写库。成功认领在事务内推进代数，直到桥接结果和原有 token 条件回退结束才释放。这样 B 早于 A 原生接受时取得的“空闲”结果，不能在 A 之后继续认领。
- Android 在 `MainActivity` 向 Flutter 返回 `start` 成功之前，为 trip/token 保留进程内启动名额。`runningTripId` 查询同时报告该名额和已启动服务，`onStartCommand` 只消费匹配 token；重复启动和其他旅程占用会在保留名额时被拒绝。启动同步失败释放名额，暂停同旅程会取消尚未消费的名额；30 秒内未收到服务回调的名额到期，迟到 Intent 不启动采集且只按自己的 `startId` 停止，避免停掉后续请求，依据 [Android 服务文档](https://developer.android.com/develop/background-work/services)，用户仍可明确重试。
- 原有 `TrackingStore.start()` 中旧段/token/旅程事务 guard、`markFailure` 与段身份清理均保留。被拒绝请求在数据库认领前退出，不无条件恢复 A 的旧 token。通知授权移出采集请求回退范围，授权桥接异常不撤销原生已接受 token。旧段、旧点、恢复新段、桥接失败重试及暂停/结束/删除失效保护沿用上一轮实现。

本轮合成时序检查：原新增竞态探针修复前退出 1，输出已接受 token 被覆盖、建段资格 0；修复后退出 0，当前 token 与 A 一致、建段资格 1。新增 4 项正式回归覆盖 A 写库后未获原生答复、A 服务启动中尚未建段、A 已建段并保存新点时 B 的迟到认领，以及通知授权异常；两个服务交错场景由两个 repository 实例发起，确认 B 不改变有效 token 或当前段。原 7 项恢复正式测试及原 8 项独立探针通过，普通文件库关闭重开恢复、旧段旧点、明确重试和旅程状态失效保护未回退。Android 测试 APK 新增启动名额的合成检查，**仅完成编译，未在设备运行**。

命令日志目录：`.runtime/reviews/i02-start-race-fix-20260930/`。Flutter 从 `app`、Gradle 从 `app/android` 执行；Gradle 使用 `C:\Program Files\Java\jdk-17.0.18`。

| 实际命令 / 检查 | 退出码、数量与日志 |
| --- | --- |
| `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\i02-start-race-review-probes.dart`（修改前） | 1；新增独立探针 1 项失败；`baseline-race.log` |
| 同一竞态探针（修改后） | 0；1/1；`i02-start-race-review-probes.log` |
| `flutter --no-version-check test ..\docs\qa\i02-recovery-review-probes.dart` | 0；2/2；`i02-recovery-review-probes.log` |
| `flutter --no-version-check test ..\docs\qa\i02-lifecycle-review-probes.dart` | 0；1/1；`i02-lifecycle-review-probes.log` |
| `flutter --no-version-check test ..\docs\qa\i02-review-probes.dart` | 0；5/5；`i02-review-probes.log` |
| `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test test\tracking_recovery_test.dart` | 0；本文件现为 11/11，其中本轮新增 4 项；`tracking-recovery-test-final.log`，正式总套件再次覆盖 |
| 根目录 `pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 最终退出 0；格式、analyze 和正式 105/105（旧 101 + 新增 4）；`app-check-final-105.log` |
| `app/android`：`.\gradlew.bat :app:assembleDebug :app:assembleDebugAndroidTest --no-daemon` | 最终退出 0；debug/测试 APK 构建通过；`android-build-final-native.log`。debug SHA-256 `EB11BCFC182D0B8EEE9E942735D2934DC4E77892E3B0FB70FC2AF3768A2EE196`，测试 APK SHA-256 `32C2F16D9AEF63609A796DB7B7427E20925CDC51B1E71AA48BFACFB792CCE978` |
| `app/android`：`.\gradlew.bat :app:lintDebug --no-daemon` | 最终退出 1；2 errors / 11 warnings；仅本机忽略的 `local.properties` 两项 `PropertyEscape` 为 error；`android-lint-final.log`，未改本机配置 |
| `D:\yixing-tools\android-sdk\platform-tools\adb.exe devices` | 0；无连接设备；`adb-devices.log` |
| 根目录 `git diff --check` | 0；无空白错误，仅既有 LF/CRLF 提示；`git-diff-check-final.log`。该命令不覆盖未跟踪文件，新增测试另经 Dart formatter/analyze 检查 |

Windows 模拟桥接与合成 SQLite 时序已验证；Android 主 APK 和测试 APK 仅完成构建。没有设备，未安装本次产物、未运行 instrumentation、未验证真实服务启动调度、进程退出后恢复、锁屏外出或 API 24/25。iOS/macOS 本次未验证。Flutter 认领代数覆盖当前应用使用的同一进程主 isolate 与其多个 repository 实例；实际 Android 生命周期和多引擎时序仍需后续独立复审及设备验证。
