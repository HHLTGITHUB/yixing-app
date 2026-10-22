# I02 前台 / I03 基础地图主 Agent 独立复审（2026-10-22，UTC-8）

> **两项旧 P2 在 Windows Dart / 模拟桥接范围独立复审通过并关闭；本批遗留修复的本地验收已完成。未发现本范围新的可确认阻断缺陷。I02 仍进行中，I03 整体不关闭，I05 待真机，D01 待开始；Android Lint 仍未通过，不能扩大为原生或双端验收通过**

## 1. 范围与入场依据

审查对象为 [2026-10-21 交付](../verification-20261021/report.md)，采用当前完整工作区，HEAD 为 `6cb91c1de1f273931b0c9de46876d5e2c6d914fd`。先读计划、架构路线图、模块与历次 QA，保留备份、页面说明、原生桥接、依赖及后端等既有未提交工作。本轮不实现 D01，不修改生产代码、正式测试或平台配置

- 本轮入场保存 3,845 项文件哈希，见 `entry/workspace-sha256.csv`；三份状态文档原文另存于已忽略的 `.runtime/i02-i03-review-20261022/status-before/`
- 子 Agent 入场 3,795 项重新核对，仅三份状态文档改变，支持其“未改生产代码”的陈述，见 `child-baseline-audit.json`
- 交付清单内 187 项相关源码、75 项证据、60 份旧固定 APK 均与 SHA-256 清单一致，见 `delivery-manifest-audit.json`
- 本批 debug / androidTest 两份 APK 的工作副本及固定副本均与交付哈希一致，见 `artifact-audit.json`；本轮没有重建或安装 APK

## 2. 两项旧 P2 的独立判定

| 问题 | 源码与独立执行依据 | 复审范围 |
| --- | --- | --- |
| P2-1：已有位置后重试或恢复前台，无新回调时不超时 | `map_page.dart:79` 启动新会话前清空本轮结果，`:119` 按本轮结果和 session 计时，超时停止并递增 session。原样 12 项含两个原触发场景；交付 10 项验证 19/20 秒边界、迟到成功/失败和重试恢复；本轮新增启动返回前已收到结果、完整生命周期序列后新轮超时 | 原缺陷在 Windows Dart / 模拟网关范围复审通过并关闭；SDK 真实停止、无回调与迟到回调仍待 ARM Android 实测 |
| P2-2：后台收到 mapReady 被丢弃，回前台误报超时 | `map_page.dart:158` 先处理携带 generation 的地图事件，再过滤后台定位；`:269` 后台取消计时、恢复只对当前未就绪视图计时。原样及交付探针覆盖后台 ready/error、旧实例、重试和迟到当前 ready；本轮完整 inactive/hidden/paused 及返回序列再次验证 | 原缺陷在 Windows Dart / 模拟桥接范围复审通过并关闭；TextureMapView 回调、销毁和恢复仍待真实设备 |

本轮新增 `review_probe_test.dart` 三项均通过：早到有效位置不误超时、下一轮无结果仍超时；过期权限查询跨后台返回后被丢弃并串行读取最新拒绝状态；后台地图就绪与恢复定位超时互不干扰，离页后取消订阅。测试位置与时间均为合成数据，虚拟时钟推进不表示真实定位耗时

复查交付首次探针与最终探针的差异：保留业务断言，补零时长渲染帧、PlatformView resize 返回、框架不变量检查前恢复平台覆盖，并增加空库/正式桥接事件验证。未发现通过放宽产品超时、跳过断言或吞业务异常制造通过的情况；首次失败仍保留于原交付目录

## 3. 正式入口、原生代码与验收边界

- 首页“打开地图”进入 `app/lib/app.dart:309` 的 `/map`，不注入旅程或采集 repository。原样复跑四种隔离库状态 EMPTY/ACTIVE/PAUSED/ENDED，进入、定位、重试、前后台及返回后全部 7 张业务表逐行一致，采集通道调用为 0
- `MainActivity.kt:252` 在后台采集已运行时读取已保存样本；`TrackingService.kt:269` 在写入成功后发布 `latestSample`。普通地图 stop 仅停止页面定位，不是停止旅程的命令。明确撤回高德同意会停止全局采集服务，此行为没有被上述“不写库”探针覆盖
- 原生视图工厂检查同意与 Key；恢复持久同意后先准备隐私接口。定位回调按代数、客户端身份和前台状态过滤；MapSurface 按 disposed 隔离，地图创建参数与事件均携带 generation。以上是源码审查，不声称运行了 Android SDK
- 地图重试、后台加载、系统设置返回等 Dart 状态成立；真实权限弹窗、进程重建、第三方 SDK 行为和实例释放仍缺设备证据。Flutter 生命周期并不与 Activity 回调逐一对应，通知也可能跳过；Android 精确授权降为大致授权可能重启进程，模拟设置返回不能代替该验证。依据：[Flutter 生命周期](https://api.flutter.dev/flutter/dart-ui/AppLifecycleState.html)、[Android 位置权限](https://developer.android.com/develop/sensors-and-location/location/permissions/runtime)
- 当前位置地图不等于指定旅程轨迹页；正式轨迹页仍显示“轨迹回看尚未接入”。不关闭 I03 地点查询、D06、E07、七图、E 阶段或双端范围

## 4. 实际命令与结果

Windows 本机 Flutter 3.44.9 / Dart 3.12.2，Flutter 命令从 `D:/yixing-app/app` 执行，使用 `D:/yixing-tools/flutter/bin/flutter.bat --no-version-check`。Flutter 检查串行，全量保留默认并发，原交付与正式测试均原样运行

| 命令 | 本轮结果 | 证据 |
| --- | --- | --- |
| `flutter test --no-pub test/map_page_test.dart --reporter expanded --verbose` | 退出 0，12/12 | `map-direct.log`、退出码 |
| `flutter test --no-pub ../docs/qa/I02-I03/verification-20261021/independent_probe_test.dart --reporter expanded` | 退出 0，10/10 | `delivery-probe-direct.*` |
| `flutter test --no-pub ../docs/qa/I02-I03/review-20261022/review_probe_test.dart --reporter expanded` | 退出 0，3/3 | `review-probe-direct.*` |
| `flutter test --no-pub test/tracking_repository_test.dart test/tracking_recovery_test.dart ../docs/qa/i02-recovery-review-probes.dart ../docs/qa/i02-lifecycle-review-probes.dart ../docs/qa/i02-review-probes.dart ../docs/qa/i02-start-race-review-probes.dart --reporter expanded` | 退出 0，23/23 | `tracking-direct.*` |
| `pwsh -NoProfile -File D:/yixing-app/scripts/app.ps1 -Action check` | 首次退出 0，521/521；121 文件格式 0 改动，analyze 0 问题 | `default-check.*` |
| `dart format ../docs/qa/I02-I03/review-20261022/review_probe_test.dart` | 退出 0，仅格式化新增探针 | `probe-format.*` |
| `adb devices -l` | 受限环境退出 1、daemon 无法启动；宿主退出 0、设备列表为空 | `adb.*`、`adb-host.*` |
| `aapt dump badging`、`aapt dump permissions`、`apksigner verify --print-certs` | 均退出 0；包名 com.yixing.app、minSdk 24、targetSdk 36，签名验证通过 | `apk-identity.*`、`apk-permissions.*`、`apk-signature.*` |

本轮环境失败单独保留：首次受限 Flutter 调用日志为空，主 Agent 中断，工具退出 1，未进入测试；宿主包装脚本随后因无法枚举 `D:/` 退出 1，亦未进入测试。从 app 目录直接调用原命令后 12/12 通过。没有据此认定业务缺陷，也没有修改源码或本机配置绕过错误；见 `map.log`、`map-host.*`、`environment-attempts.json` 和当时使用的 `run-check.ps1`

默认检查首次 521/521，未额外重复全量；本轮新增三项探针不计入正式 521 项。既有“查看地点时间线”点击落点警告仍在，没有抑制警告或把该次点击认作成功。一次全量通过不代表 E01/E02/E04/E03 偶发问题的根因已经修复

## 5. Android 构建、Lint 与 D01 前置

本轮核验交付的原始构建日志：debug 构建退出 0；`:app:assembleDebugAndroidTest` 完成；组合 Gradle 因 `lintDebug` 退出 1。Lint 原始结果为 **2 errors / 13 warnings**，两项错误均为本机 `local.properties` 路径 PropertyEscape。只读核对当前前两行仍有未转义盘符冒号，见 `lint-config-audit.json`；本轮不重跑构建或 Lint，不将旧日志冒充本轮执行结果，不抑制错误、不升级依赖

独立核对的 debug APK 为 238,694,819 字节、SHA-256 `11E0371D0FD6B40F1C1835B581BCBD608A39D829B1A0172C653FA59B2A193B60`；测试 APK 为 12,554 字节、SHA-256 `3A535C3C43465300471793FC35D6575ED8355C8C59DB0D6CD5CE1A176C195FD6`。固定副本在 `.runtime/i02-i03-verification-20261021/delivery/`。真实权限清单与交付一致；APK 中有 Flutter 的 x86_64 库，但高德地图与定位库仅 ARM，不据此认为 x86_64 模拟器已满足验收

认可原报告的 D01 前置缺口清单，**D01 仍待开始，I02 进行中，I03 整体不关闭，I05 待真机**：

1. 正式 ARM Android 同一路由的地图后台加载、无回调超时/重试、旧实例隔离及真实释放
2. 原生服务启动/销毁/重建、进程退出后明确恢复、过期或迟到启动请求、多入口/跨引擎，以及地图与采集的真实分离
3. 冷启动同意/拒绝/撤回、真实精确/大致/永久拒绝、设置与定位开关、通知及前台服务权限边界
4. I05 锁屏步行、暂停间隔、继续新段、结束停点、重开/系统停止、网络和权限变化、点数/最大间隔/电量证据
5. API 24/25、安装升级与设备数据库连续性；iOS 的构建、权限和真机单独验收

本轮没有在线设备，没有安装、卸载、清库、真实定位、原生 instrumentation 执行或 iOS 验证；也未重采页面截图。保留 E01/E02/E04/E03 稳定性观察及原后台恢复、E07 已关闭问题的限定范围

## 6. 变更与最终保全

已同步《开发计划.md》顶部、进度总览及 D01/I02/I03/I05 编号行、`conductor/tracks.md` 摘要和 `docs/agent-handoff.md` 当前交接。旧交付报告、失败日志和历史结论均未改写

最终入场 3,845 项中只有上述三份状态文档改变，其余 3,842 项 SHA-256 不变，无本复审目录外新增文件，HEAD 与暂存区不变，见 `final-preservation.json`。因此生产源码、正式测试、原生实现、依赖锁文件、后端与旧 QA 均保全。`git diff --check` 退出 0，新增 QA 源文件行尾空白 0；既有 CRLF 提示保留，见 `diff-check-final.*`、`whitespace-check.json`

新增独立探针、报告与日志限定在本复审目录，最终材料哈希见 `review-evidence-sha256.csv`。规划原文快照仅存已忽略的 runtime 目录，不改变忽略规则或上传范围；未引入第三方实现或新依赖。未提交、未推送、不接续下一开发任务
