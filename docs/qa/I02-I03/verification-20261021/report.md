# I02 前台定位 / I03 基础地图遗留修复核验（2026-10-21，UTC-8）

> **本批交付待主 Agent 独立复审，不关闭 I02、I03、I05 或 D01。** 原两项 P2 在当前工作区的 Dart 状态机和模拟桥接范围内仍修复有效；没有确认需要修改生产代码的新缺陷。本轮无在线 Android 设备，不能据此宣布原生时序、真实权限、地图或后台采集验收通过

## 1. 入场基线和范围

- 工程 `D:/yixing-app`，分支 `codex/b02-ios-testflight`，HEAD `6cb91c1de1f273931b0c9de46876d5e2c6d914fd`；不切分支、不提交、不推送
- 先读计划顶部总览和 D01/I02/I03/I05、架构路线图、tracks、handoff，以及指定四份地图/后台/E07 QA；采用当前完整工作区，不从旧提交重建
- 原工作区有备份、说明页面、MainActivity、依赖、后端配置等未提交工作，均属于入场基线，不归入本批实现
- 原 E07 P2-1/P3-1 在 Windows 本地范围独立复审关闭保留；最近历史首次全量 520/1、E03 隔离 1/1、最终 521/521 原记录不改写。E01/E02/E04/E03 稳定性观察和 E07/七图/E 阶段/双端未完成边界保留
- I02 后台顺序/并发恢复 P2 以 2026-09-30 最新复审的本地限定关闭为准；架构与 handoff 中早期“待修复”段落是历史记录，不据此重新打开已关闭问题

入场 `entry/git-status.txt`、`entry/head.txt`、`entry/meta.json` 和哈希清单留证。首次清单 3,783 项；在修改状态文档前补充关闭 Git 路径转义的 UTF-8 清单 **3,795 项**，覆盖中文文件名的原 QA 快照。首次 3,783 项在 `preservation-before-status.json` 中全部不变。另记录 `.runtime` 内旧固定 APK **60 项**，未将其替换为本轮产物。三份状态文档与相关原源码/报告副本保存在已忽略的 `.runtime/i02-i03-verification-20261021/`，未改变规划文档上传或忽略规则

## 2. 原两项 P2 逐项核验

| 原问题 | 当前修复与正式入口 | 本轮独立证据 | 结论及缺口 |
| --- | --- | --- | --- |
| P2-1：已有有效位置后重试/回前台，新会话无回调时旧 `_position` 使 20 秒超时失效 | `MapPage._refresh` 每轮清空 `_locationHasResult`；`_armLocationTimeout` 检查本轮结果和 session，超时递增 session 并 stop；旧位置保留为“上次位置”，原 SDK 时间不改写 | 原样地图 12/12，其中“已有位置后重试无回调”“已有位置后恢复前台无回调”均通过；独立探针验证 19 秒未超时、20 秒停止、超时会话的迟到成功/失败均无效、再次明确重试可恢复；失败回调结束等待后仍可收成功 | 当前本地状态机修复有效，待主 Agent 独立复审；真实客户端停止、超时前后原生回调、设置/切前后台实际顺序需 ARM Android 证据 |
| P2-2：地图加载期间进后台，`mapReady` 被前台过滤丢弃，返回后误报超时 | `_onEvent` 先按地图 generation 处理 ready/error，再过滤后台定位；后台取消地图计时，恢复仅对未就绪的当前视图重新计时；原生创建参数和回调均带 generation | 原样“后台加载完成”“未完成暂停计时”“旧实例回调”三项通过；独立探针覆盖后台当前失败、重建后旧 ready、后台当前 ready 与旧 error 交错、后台超过期限，以及当前迟到 ready 解除超时；地图重试不重复启动已运行定位 | 当前 Dart 路由状态机修复有效，待主 Agent 独立复审；`TextureMapView` 真正加载回调、原生实例销毁及恢复仍未在设备执行 |

正式路径为首页“打开地图” → `app/lib/app.dart:309` 的 `/map` → `MapPage` → `NativeMapGateway` 的 `com.yixing.app/map` → `MainActivity`。定位 session 与地图 generation 是不同身份，不拿定位会话号代替地图实例编号

生产定位点/地图状态代码本轮保持原样。历史 2026-09-24 “旧实现新增 3 项失败”只引用原自检记载；本轮未声称重新执行旧实现，也未补造其原始失败日志。原报告与正式回归不改写

## 3. 同意、权限和生命周期审查

下表“源码核对”表示检查了现有分支与调用顺序，不表示运行过 Android SDK 或系统权限弹窗

| 项目 | 当前源码/本地依据 | 仍需原生或设备证据 |
| --- | --- | --- |
| 同意前初始化 | 引擎注册通道和工厂；工厂 `hasConsent/hasKey` guard；MapPage 只有 agreed 才建 AndroidView；`state()` 在持久同意后先恢复地图和定位两套隐私接口 | 首次安装/冷启动/重启，无同意下无 SDK 实例、无 SDK 请求的实际观测；本地 Widget 不证明第三方 SDK 内部行为 |
| 撤回 | Dart 失效定位 session 和地图 generation、清位置并 stop；原生 stop 定位、dispose 地图、保存 declined、送交不同意状态 | SDK 真实 stop/destroy、撤回后重新同意及进程重启的顺序 |
| 系统权限读取 | `permissionLevel()` 分 precise/approximate/denied，`state()` 读取定位开关与 permission_requested/canRequest；FINE/COARSE 同次请求；独立探针验证设置返回的大致授权/撤销，不重复自动请求 | Android 精确/大致弹窗、永久拒绝、定位开关及精度降级后的进程变化；UI 文案不能作为 OS 证据 |
| 设置返回 | resumed 重新 `_refresh`；inactive/hidden/paused 递增 session、stop 并取消计时；`_working/_refreshQueued` 串行化刷新 | 系统设置/浏览器返回是否保持同一正式地图路由；不能复用历史返回首页的操作作为同路由证据 |
| 实例释放 | Dart dispose 取消事件订阅与计时、stop、自有 gateway dispose；原生 stop 先递增代数，再拆 listener/stop/onDestroy/置空；MapSurface dispose 防重入并清 Activity 引用；Activity pause/resume/destroy 转发 | 多次进入退出、Activity 重建、迟到回调、实例数量/定位停止的实际观测 |
| 旧回调 | Dart 按 session/generation 隔离；原生同时按 locationGeneration、client 实例、foreground 过滤，地图回调检查 disposed；独立探针确认撤回/销毁后不再接收 | Kotlin Handler、SDK 回调队列、平台视图创建/销毁的真实时序 |
| 超时与重试 | 定位与地图分别 20 秒，SDK HTTP 15 秒、采样间隔 8 秒；原样 12 项与独立探针验证，不增加等待、不吞测试异常、不跳用例 | 弱网/断网恢复、SDK 无回调与错误码、原生 stop 后重新创建 |
| 原始位置 | Kotlin 拒绝非法坐标/精度/时间/坐标系；GCJ02 直接显示，WGS84 仅绘图用官方转换；Flutter 保留 SDK recordedAt 和缓存标志 | 实际 GPS 精度、坐标与缓存类型、移动更新；未读取或输出真实经纬度 |

源码定位：`map_page.dart:59/119/138/158/202/242/269/292`；`MainActivity.kt:55/124/147/166/185/193/252/287/360/384/391/402/422/471`。以上以本轮固定源码为准

全局授权说明页的 `AuthorizationSession` 当前仍将无法读取的系统权限显示为 unknown；它不等于高德同意或真实 OS 授权。本轮没有扩展该接口。前后台语义参考 [Flutter AppLifecycleState](https://api.flutter.dev/flutter/dart-ui/AppLifecycleState.html)，Android 大致/精确授权边界参考 [Android 运行时位置权限](https://developer.android.com/develop/sensors-and-location/location/permissions/runtime)；隐私接口顺序核对 [高德合规接入说明](https://developer.amap.com/api/compliance-center/check-and-reference/sdkhgsy)

## 4. 独立当前位置地图与旅程采集边界

- `/map` 不注入 TripRepository/TrackingRepository，不接收 tripId，不写 SQLite；普通打开、定位回调、重试、前后台切换及离页均使用 map 通道
- 独立探针通过真实 `YixingApp` 正式路由、`NativeMapGateway` 和模拟 PlatformView，检查空库及 ACTIVE/PAUSED/ENDED 四种隔离数据，接收合成位置、重试、切前后台后返回，逐行比较全部 **7 张业务表**，并断言采集通道调用为 0。地图底图和位置均为模拟，不声称原生地图或 GPS 通过
- 有后台服务时，原生 `startLocation` 走 `showTrackingSample`，读取 `TrackingService.latestSample`（服务保存成功后才赋值），不再创建第二个地图定位客户端。普通地图 stop 仅释放 Activity 定位客户端和共享样本轮询，不调用 TrackingService.stop，也不改旅程状态
- **明确撤回高德服务同意是全局服务授权动作**：`updateConsent(false)` 会停止 TrackingService；这与普通离开地图/页面暂停不同。四种数据不变探针没有将“撤回不影响后台采集”设为预期，也没有模拟验证真实服务销毁后的数据库变化
- 正式采集仍由详情页明确操作 → TrackingRepository 的 trip/token/路径 → tracking 通道 → TrackingService/TrackingStore 写点；Flutter 负责建库/升级、旅程状态和会话认领，原生打开同一已就绪文件并按段/token/旅程 guard 提交采样。当前 v7 增量与原生允许 v4～v7 的检查保持不变
- 正式指定旅程轨迹页仍是“轨迹回看尚未接入”；当前位置地图不因此变为 D06 路线/回放页。本轮不实现 D01 或 D02～D08

## 5. 实际验证和失败记录

Windows 使用 `D:/yixing-tools/flutter/bin/flutter.bat --no-version-check`，本机缓存版本记录为 Flutter 3.44.9 / Dart 3.12.2；脚本命令从工程根目录执行，其余 Flutter 测试从 `app` 执行。Flutter 检查串行，默认全量不传 `--concurrency`，保留默认并发

| 实际命令 | 退出码与结果 | 本目录证据 |
| --- | --- | --- |
| `adb.exe devices -l`（受限环境首次） | 1；ADB daemon 无法启动，不能据此判断在线状态 | `adb-entry.*` |
| 同命令宿主重试 | 0；daemon 启动成功，设备列表为空 | `adb-retry.*` |
| `flutter test --no-pub test/map_page_test.dart --reporter expanded`（受限环境） | 工具主动中断退出 1，日志为空，未进入测试，不计业务失败 | `original-map.*` |
| 上述地图原命令宿主重跑 | 0，12/12 | `original-map-rerun.*` |
| `dart format ../docs/qa/I02-I03/verification-20261021/independent_probe_test.dart` | 初次及最终格式化日志保留，仅改本批探针 | `probe-format*.log` |
| 新增独立探针首次 `flutter test .../independent_probe_test.dart --reporter expanded` | 1，5 通过/4 失败 | `independent-first.*`、`independent-first-source.dart` |
| 首次失败的恢复项 `--no-pub --plain-name 'P2-1：新轮超时后旧成功和旧失败均无效，下一次明确重试可恢复'` | 1，0/1，保持原断言并打印会话/页面文字 | `recovery-isolated.*` |
| 探针环境调整后第一次全组 | 1，0 通过/9 失败，均为平台覆盖变量未在框架检查前恢复；日志名称中的 final 不是最终通过记录 | `independent-final.*` |
| 修正清理后全组 | 1，6 通过/3 失败，模拟 PlatformView 缺少 resize 元数据 | `independent-harness-corrected.*` |
| 补全模拟协议后全组（9 项版本） | 0，9/9 | `independent-verified.*` |
| 增补空库正式路由后的最终独立探针（`flutter test --no-pub ../docs/qa/I02-I03/verification-20261021/independent_probe_test.dart --reporter expanded`） | 0，10/10；最终 `dart format` 退出 0 | `independent-delivery.*`、`probe-format-delivery.*` |
| `flutter test --no-pub test/tracking_repository_test.dart test/tracking_recovery_test.dart ../docs/qa/i02-recovery-review-probes.dart ../docs/qa/i02-lifecycle-review-probes.dart ../docs/qa/i02-review-probes.dart ../docs/qa/i02-start-race-review-probes.dart --reporter expanded` | 0，23/23（正式 14 + 原独立 9）；原 token 与旧点保护保留 | `tracking-regressions.*` |
| `pwsh -NoProfile -File scripts/app.ps1 -Action check` | 0，首次 521/521；121 文件格式检查 0 改动，analyze 0 问题；未做无依据的第二次全量 | `default-check.*` |
| `pwsh -NoProfile -File scripts/app.ps1 -Action apk` | 0，当前完整工作区 debug APK 构建成功，Gradle 阶段约 216 秒；SDK XML 版本警告保留 | `apk-build.*` |
| `app/android`，进程内 `JAVA_HOME=C:/Program Files/Java/jdk-17.0.18`，`gradlew.bat :app:assembleDebugAndroidTest :app:lintDebug --continue --no-daemon --console=plain` | **组合退出 1**，约 9 分 04 秒；assembleDebugAndroidTest 完成，**lintDebug 未通过：2 errors / 13 warnings**。两项 error 均为 local.properties 第 1/2 行 PropertyEscape，分别是 flutter.sdk/sdk.dir 路径转义；不是本轮生产代码错误，不更改配置或加抑制 | `android-native.*`、`android-lint-redacted.txt` |
| `git diff --check` | 入场 0，既有 CRLF 提示；最终结果见本报告保全节 | `diff-check-entry.*`、`diff-check-final.*` |

首次新增恢复探针断言发生在 StreamController 交付事件后的渲染帧之前。保留独立失败日志后，补一次**零时长** `pump()` 呈现 setState 即通过；未增加固定时间等待。19/20/40 秒均是 Widget 虚拟时钟推进，用于验证产品原有计时边界，不是增加真实等待或延长生产超时。平台覆盖变量须在 Widget 用例体内恢复，普通 tearDown 晚于 Flutter 不变量检查；模拟 PlatformView 的 resize 按当前本机 Flutter 协议返回宽高。这些是本批探针修正，**没有修改生产逻辑，没有认定产品新缺陷或根因修复**

本轮未改页面，因此未重采截图。正式 `/map` 的 Widget 路由验证仅证明本地流程与不写库，不能充当真机截图、真实底图、手势或设计验收

默认组仍有既有“查看地点时间线”点击落点警告，未设置 `warnIfMissed: false`，未将该次点击当作成功操作。默认首次 521/521 不代表原 E01/E02/E04/E03 偶发问题的根因已经修复

## 6. 平台结果与产物

| 平台 | 本轮范围 | 结果 |
| --- | --- | --- |
| Windows | 原样地图、独立边界、相关恢复回归、默认格式/静态/测试 | 12/12、10/10、23/23、首次默认 521/521；静态 0、格式 0，独立探针不计入正式 521 项 |
| Android 构建 | 当前完整工作区的 debug APK、测试 APK、Lint | debug 构建退出 0；测试 APK 编译任务完成；组合 Gradle 因 Lint 2 项 PropertyEscape 错误退出 1，13 项警告保留。整体静态检查不计通过，不与真机混算 |
| Android 真机/模拟器 | 只读 ADB；不安装、不卸载、不清库、不定位 | 当前列表为空；未验真实底图/Key 鉴权、权限、移动、后台/锁屏或设备原数据库 |
| iOS | 构建、运行、权限与定位 | 本轮全部未执行、未验证 |

| 产物实际路径 | 字节数 | SHA-256 |
| --- | ---: | --- |
| `D:/yixing-app/app/build/app/outputs/flutter-apk/app-debug.apk` | 238694819 | `11E0371D0FD6B40F1C1835B581BCBD608A39D829B1A0172C653FA59B2A193B60` |
| `D:/yixing-app/app/build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk` | 12554 | `3A535C3C43465300471793FC35D6575ED8355C8C59DB0D6CD5CE1A176C195FD6` |

固定副本为 `D:/yixing-app/.runtime/i02-i03-verification-20261021/delivery/yixing-i02-i03-debug.apk` 和同目录 `yixing-i02-i03-androidTest.apk`，逐位匹配，见 `artifacts.json`。实际包名 `com.yixing.app`、minSdk 24、targetSdk 36；整体含 x86_64 的 Flutter 等库，高德地图/定位 `.so` 仍仅 ARM，不能把 x86_64 模拟器当高德真机替代。`apksigner verify --print-certs` 退出 0；没有验证 Key 联网鉴权

实际权限含网络/Wi-Fi 状态、FINE/COARSE、FOREGROUND_SERVICE/LOCATION、POST_NOTIFICATIONS、WAKE_LOCK 与应用内动态接收器保护权限；未出现 ACCESS_BACKGROUND_LOCATION、相机、通讯录或存储权限。WAKE_LOCK 的合并来源是既有 `androidx.media3:media3-exoplayer:1.9.2`，不是本轮增加权限。包身份、权限、签名与 ABI 记录分别见 `apk-identity.log`、`apk-permissions.log`、`apk-signature.log`、`amap-native-libs.log`

构建 depfile 确认正式 `lib/main.dart` 依赖存在，无本批独立探针依赖。初次匹配没有规范化 Windows 双反斜杠，未命中结果保留在 `apk-target-initial-parser.json`；规范化后的真实核对在 `apk-target.json`，不将解析器未命中当作构建目标错误

旧固定 APK 的 60 项清单在 `entry/fixed-apks-sha256.csv`，新 debug 构建后再次完整 SHA-256 核对仍 60/60 不变，见 `fixed-apks-preservation-final.json`；Gradle 全部结束后，两份工作/固定产物再次核对一致，见 `artifacts-final-check.json`。本轮不复用历史 offline/在线判断，不读取用户实际照片/轨迹，不覆盖旧固定产物；交付前 ADB 复查退出 0、列表仍为空，见 `adb-final.*`

Lint 警告包含已固定高德版本有更新可用和现有 KTX 建议，未据此升级 SDK/依赖。Gradle 的 SDK XML 版本、Kotlin 插件弃用及 metrics 初始化警告均保留。旧复审记载的 11 项 warnings 不替代本次实际 13 项；本批未验证警告数量变化的全部历史成因。原始 Lint 报告留在生成目录，QA 副本在保存前隐藏本机 Key，未保存密钥值

## 7. D01 前置清单

| 前置 | 已具备的依据 | 仍缺什么 |
| --- | --- | --- |
| C03 正式旅程状态与本地模型 | 原限定业务验收保留；当前已有 ACTIVE/PAUSED/ENDED、版本/时间和逻辑删除保护 | 正式设备在采集/暂停/结束/删除交错期间的状态和点数证据 |
| I02 后台采集本地可靠性 | 旧孤立会话/并发恢复本地关闭保留；本轮相关 23 项重新通过；启动身份和旧段/旧点保护仍在 | Android 服务实际启动/销毁/重建、进程退出后明确恢复、未消费名额到期/迟到 Intent、多入口/跨引擎边界 |
| I02 前台 / I03 基础地图旧 P2 | 原样 12 项和本批独立边界支持 Dart 修复有效，本批待主 Agent 独立复审 | 正式 ARM Android 上同路由后台 ready、无回调超时重试、旧实例隔离及实例释放 |
| 同意与系统权限 | 源码入口 guard、纯读取状态和设置返回状态机已核对；全局引导 unknown 边界诚实 | 冷启动未同意/拒绝/撤回/重新同意、精确/大致/永久拒绝、权限撤销、开关与设置返回；Android 13+ 通知、14+ location 前台服务限制；API 24/25 仍待 |
| 写入职责与生命周期分离 | Flutter 建库/升级与旅程状态；原生同文件按段写点；普通地图无业务写入、不控制后台服务；已运行采集共享样本 | 在正式 Android 包上证明只有一个采集写入来源、离开地图不中断旅程、暂停/结束后不再记点、撤回后中断/恢复状态正确 |
| I05 原型实测 | 仍未具备本轮设备证据 | 至少约 30 分钟锁屏步行、暂停间隔、继续新段、结束停点、重开应用、系统停止、网络/权限变化；记录点数、最大采样间隔和电量，不执行未经授权的长时间真实定位 |
| 安装环境和数据库连续性 | 当前源码/依赖/数据库结构未改；新构建证据单列 | 目标机型/系统/ARM ABI、debug Key/签名绑定、已有数据与升级路径的只读核对、原生 instrumentation 实际执行；构建成功不能代替这些 |
| 双端边界 | Android 优先路线保留 | iOS 仍依赖 B07 等独立平台前置；Windows/Android 结果不能关闭双端 D01 |

**D01 仍待开始**：当前可以确认已有本地模型、现有采集入口和地图/采集分离依据；不能据本轮本地核验宣布“I02/I05 已验证”或直接接续正式集成。D02 精度/漂移/重复点、D03～D08、云同步与媒体不在本批范围

## 8. 变更与保全

- 生产源码、正式测试、原生实现、依赖、数据库、接口、后端、配置与忽略规则本轮均未改；新增本目录独立探针、报告、日志/哈希等 QA 材料
- 仅同步《开发计划.md》顶部/总览与 D01/I02/I03/I05 对应行、`conductor/tracks.md`、`docs/agent-handoff.md`；状态均为本批待主 Agent 独立复审，整体不关闭
- 旧固定 APK 60/60 SHA-256 不变，见 `fixed-apks-preservation-final.json`；入场 3,795 项中仅授权的三份状态文档改变，其他 3,792 项不变，见 `preservation.json`；最终 HEAD/暂存区及文件范围检查见 `delivery-audit.json`
- 最终 `git diff --check` 退出 0，仅有既有 CRLF 提示；本批最终探针和报告另查行尾空白为 0，见 `whitespace-check.json`。本轮未新增正式测试，所以不改变 521 项的总数
- 不提交、不推送、不卸载、不清库、不部署、不启动下一任务；原失败记录、E07 两项本地关闭及既有稳定性观察保留

本批沿用锁定高德官方合包 `com.amap.api:3dmap-location-search:11.3.100_loc11.3.000_sea9.8.1`，未检索替换 SDK 或引入第三方代码。现有 POM 的专有许可证标记与 `docs/open-source.md` 保留；未声称开源自由复用、商业授权或新版漏洞审查已完成。权限/生命周期的官方资料和 Flutter 官方 GitHub 文档用于语义核对，没有复制外部实现
