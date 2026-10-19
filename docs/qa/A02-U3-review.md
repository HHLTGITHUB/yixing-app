# A02-U3 主 agent 独立审查

> 最新结论：2026-10-03 第二轮独立复审通过，原首次引导 P2 与用户文案 P3 在本地范围关闭；正式 166/166、原首访探针 1/1、适配探针 2/2、14 张新增运行截图及 Android debug APK 独立重建通过。本批局部范围复审通过，真实权限、完整图 01、Android/iOS 真机与后续能力未完成，见文末第二轮记录；以下首轮失败和限制保留，不代表最新问题状态

审查开始：2026-09-30；中断后补查与结论落盘：2026-10-03

结论：**待修复，暂不通过 A02-U3 完整验收**。已经实现的“我的”、手动重看授权说明、隐私及本机记录页面局部范围认可；首次可跳过能力说明尚未接入，独立探针复现 1 项 P2，另有 1 项 P3 用户文案问题。A02 整体仍进行中，U1/U2 与 I02 的历史复审范围保留。

## 审查依据与范围

- 《大纲.md》第五节图 01 明确要求“首次能力说明；‘我的’可重新查看”；V0 使用流程从可跳过的能力说明开始
- 《开发计划.md》A02-U3 行要求集中说明、可跳过浏览、重新查看/撤回；平台权限、媒体和正式政策按 I02/B03、E01/E03、R07 接入
- 本次核对 app.dart、main.dart、profile 表现层、现有地图通道及 Android state/openSettings 实现、21 项 U3 测试、C07 回归、14 张运行截图及自检材料
- 原工作树含大量未提交改动，不把全部 HEAD 差异归给 U3；本次不改生产代码、原正式测试、平台、数据库或依赖，不替代实现 agent 修复

## 已确认问题

### P2：首次引导只有页面，没有接入首次使用流程

位置：`app/lib/app.dart:54`（initialLocation）及 `:203`（授权路由注册）

新应用使用空库启动时，正式 YixingApp 直接进入 `/journeys`，没有展示 AuthorizationPage，也没有可跳过的首访说明。授权页只有“我的”及隐私说明的手动入口，main.dart、新建旅程与开始记录流程均没有接入图 01 的首次引导。这只完成了“重新查看”，未完成同一规格中的“首次能力说明”。

复现：运行 [独立探针](./a02-u3-review-probes.dart) 的“新应用空库先展示可跳过的能力说明”场景。原生调用为 0，但 AuthorizationPage 实际数量为 0，预期为 1，探针失败。原 U3 正式测试反而断言启动不出现 AuthorizationPage，因此 21/21 和全量 154/154 通过不能证明此要求已完成。

修复要求：接入首次可跳过的说明流程，明确跳过/普通返回/继续浏览的去向，保留“我的”重看及原有有效深链。不能把说明选择当作系统授权，也不能在启动或跳过时申请权限、启动地图或采集。补充正式路由的新会话、跳过、重看和返回回归，再由主 agent 复审。

### P3：用户页面展示了开发接口与测试状态文案

位置：`app/lib/features/profile/presentation/authorization_state.dart:28`、`:36`、`:40`

生产 Android 页面会展示“未读取／待平台验证”和“本页没有无副作用的权限读取接口”；未接入平台会展示“不提供无效的申请按钮”。这些描述解释开发实现，用户仍需自己理解接口与平台验证的含义。

建议改为具体状态和操作，例如“本页暂无法读取系统权限，请在系统设置中查看”及“当前设备暂不支持此功能，可继续浏览本机记录”。保留未知状态，不能改成已授权；技术原因留在 QA。此项不单独阻断数据业务，建议随首次引导修复。

## 已核对通过的局部范围

- 三入口与 /profile → /me 兼容；授权/隐私全屏页的普通返回、稍后处理和手动重看行为
- 会话业务说明与 OS 状态分离；稍后不覆盖同意/撤回；本页撤回不会被误写成停止采集或撤销 OS 权限
- 系统设置必须明确点击，重复请求受保护，失败可重试；打开请求返回后不猜测授权成功
- 进入地图前二次确认；取消不进入，返回保持阅读位置；授权页面未直接创建 NativeMapGateway
- 本机记录沿用 LocalRecordRepository；加载、真实空结果、读取失败及重试分开，C07 删除后统计刷新回归在全量套件内通过
- 新增独立探针的手动重看/系统返回场景通过：业务选择保留，正式路由 OS 状态为 unknown，原生调用为 0

## 真实权限范围的定性

生产 AuthorizationSession 没有注入 permissionStates，Android 始终显示 unknown；其他平台为 unavailable。已授权、拒绝和受限截图均为隔离状态注入，不能证明真实 OS 读取或刷新已经接入。

审查初期曾将 NativeMapGateway.state() 视为纯读取；进一步核对 Android MainActivity.kt:162～164 后更正：state() 在已保存高德同意和 Key 可用时会调用 preparePrivacy(true)。不能要求授权页直接复用它来满足无副作用的状态读取，也不能仅为取状态构造会设置共享消息处理器的 gateway。

本批显示 unknown 是如实降级，不另外列为权限误报缺陷；完整图 01 的真实权限状态仍未完成。后续平台任务应提供与 SDK 初始化、权限申请及采集分离的只读接口，并分别验证进入、设置返回和权限变化。后台持续记录、媒体及 R07 正式政策也继续保留原任务边界。

## 实际验证

9 月 30 日的命令在本次审查中独立执行；10 月 3 日补跑独立探针和 Android 构建。没有把实现 agent 的自检计作主 agent 重跑。

| 执行位置与命令 | 日期 | 实际结果 |
| --- | --- | --- |
| app：`D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test test/a02_u3_test.dart` | 2026-09-30 | 退出 0，21/21 通过 |
| app：`D:\yixing-tools\flutter\bin\flutter.bat --no-version-check analyze` | 2026-09-30 | 退出 0，No issues found |
| 根目录：`pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 2026-09-30 | 退出 0，格式 46 文件/0 改动、analyze 无问题、全量 154/154 通过 |
| app：将独立探针复制为 test/qa_a02_u3_main_review_probe_test.dart 后执行 `flutter.bat --no-version-check test test/qa_a02_u3_main_review_probe_test.dart` | 2026-10-03 | 退出 1，1 通过/1 失败；首次引导 P2 复现，系统返回/重看通过；[日志](./A02-U3/logs/main-review-probes-20261003.log) |
| 根目录：`pwsh -NoProfile -File .\scripts\app.ps1 -Action apk` | 2026-10-03 | 退出 0，assembleDebug 成功，约 65.6 秒；[日志](./A02-U3/logs/main-review-apk-20261003.log) |
| `D:\yixing-tools\android-sdk\platform-tools\adb.exe devices` | 2026-10-03 | 退出 0，设备列表为空；未安装、运行或更改设备数据；[日志](./A02-U3/logs/main-review-devices-20261003.log) |
| 根目录：`git diff --check` | 2026-09-30、2026-10-03 | 均退出 0，仅既有 LF/CRLF 提示；[最终日志](./A02-U3/logs/main-review-diff-check-20261003.log) |

失败与警告保留：

- 审查中误在项目根目录直接执行 flutter analyze，退出 1，扫描到 app 包之外的旧 docs/qa 探针而产生 257 项导入/符号问题；随后改在 app 目录执行 analyze 通过，正式 scripts/app.ps1 check 也通过。该次错误命令不是 U3 源码缺陷
- 新独立探针首跑有 2 项失败：首次引导确实缺失，另一项来自审查探针自己的 debugDefaultTargetPlatformOverride 清理时机。移除不必要的 override 后补跑，剩余 1 项产品失败；[首跑日志](./A02-U3/logs/main-review-probes-first-20261003.log)保留
- 全量测试 c07_test.dart:608 有既有点击屏幕外目标警告；套件退出 0。该负向点击的覆盖强度有限，本次未将其单独认作设备交互已验证
- Android 构建保留既有 SDK XML 版本提示，构建成功不代表 Android Lint 或权限/后台能力已通过；中断前构建会话无法恢复最终输出，因此以 10 月 3 日重跑日志为准

## 截图与设计对照

已逐张查看交付的 14 张 Windows flutter-tester PNG，并核对 [清单](./A02-U3/logs/screenshots.json)的尺寸/哈希，[独立核对结果](./A02-U3/logs/main-review-screenshots-20261003.json)全部匹配。390×844/1.0 及 360×800/1.3 截图的中文换行、白卡片、青绿色按钮、安全区和底部操作未见已确认的裁切或遮挡；2.0 字号只有 widget 测试证据，未冒认截图验收。

对照 `UI设计图/01_授权引导页面.png`：共同主题、能力说明卡片及可跳过操作已实现；原图的“始终允许”“连续轨迹”“统一授权按钮”和云/媒体能力按书面范围作了诚实降级。当前为较长的说明/管理页面，没有原图的能力标签区及独立通知卡片，通知仅在后台说明正文提及；真实权限、首次引导和最终协议范围尚未完成，不能记为整张图 01 或完整 U3 已对齐。

“我的”没有独立目标图，本批沿用共同主题且只保留有效功能。14 张图未在本次重新生成，未覆盖原交付证据；截图入口使用隔离内存库和授权状态，不调用真实 SDK 或服务。

## 修改范围、进度与复审入口

本次只新增本文、独立探针及复审日志/清单，更新《开发计划.md》顶部/总览、A02/A02-U3 编号行和 conductor/tracks.md；原自检与历史 QA 保留。修改前计划与 tracks 副本及 897 个原有文件哈希保存在被忽略的 `.runtime/a02-u3-main-review-20261003/`，最终范围核对见 [scope-audit.json](./A02-U3/logs/main-review-scope-audit-20261003.json)。临时 app/test 探针已删除，生产源码与原正式测试未改，未提交或推送。

哈希核对中 897 个原有文件只有 tracks.md 改变，无文件缺失；起始 Git 输出对中文路径加引号，7 张设计图与原有中文 Word 路径未纳入这份哈希基线，不能将该清单描述为全工作区字节级核对。它们本次仅用于阅读/对照，未作编辑。构建 APK 的尺寸/哈希另见 [产物清单](./A02-U3/logs/main-review-apk-20261003.json)，日志沿用现有忽略规则只在本地保留。

修复后先运行本次独立探针和 U3 定向/必要回归，补首访、跳过后的首页、返回与重看运行截图；再回到本记录复审。当前状态为 A02-U3 **待修复**，其余本地局部成果保留；完整权限、平台能力及图 01 最终验收继续进行中。

Windows Flutter 检查及 Android debug 编译有本次证据；Android 真机、模拟器运行、真实权限、系统设置跳转、地图、后台服务与外出场景均未验证；本次 iOS/macOS 未构建或运行，不据此关闭 I02/I05、D/E、R07 或 M0～M2。

## 第二轮独立复审（2026-10-03）

**通过：原首次可跳过引导 P2 与用户文案 P3 已关闭。** 结论覆盖本次首访流程、引导进度文件、本地返回/重看/深链、用户状态文案与原有页面回归，U3 本批局部范围复审通过。本次未发现新的已确认阻断问题，A02 和完整 U3/图 01 仍有权限、最终政策、平台及后续能力范围未完成，不能记为双端整体验收。

### 修复核对

- app.dart 的普通首访初始路径为 `/authorization?firstUse=1`；已看过标记时进入首页。首次页的稍后、页内返回、系统返回和继续浏览均进入 `/journeys`；浏览不要求同意说明，不自动申请权限或启动服务
- 首次页面使用 PopScope 处理系统返回；重看页使用原导航栈返回。隐私子页返回仍留在引导，稍后只改变未决定项，原“我的”会话选择继续保留
- go_router 18.0.1 本地源码的 `_effectiveInitialLocation` 保留非 `/` 平台路径的优先级，应用未开启 overridePlatformDefaultLocation；正式测试覆盖本机记录、带查询参数的旅程详情、指定旅程旅记和 /profile 兼容入口。本次没有测试真实 Android/iOS 外部深链投递
- main.dart 在数据库打开后读取 OnboardingStore 并注入标记/回调。标记路径为数据库文件后缀 `.onboarding`，内容只有 `seen`；读取缺失、格式损坏或文件异常时回到未看过，业务同意与 OS 状态仍在独立会话模型中，不新增 SQLite 迁移
- `_leave` 的重复操作保护、保存异常后继续进入首页、提示下次可能再展示以及销毁后的 mounted 检查已核对；普通文件异步测试验证重新创建 store 后可读取、损坏及写入失败。界面重建用例验证启动状态注入与会话选择重置；这些不能替代真实手机进程重启
- 原 P3 的无副作用接口、待平台验证和无效申请按钮文字已移除，未知状态指向系统设置，未支持平台说明可继续浏览本机记录；隐私页保留锁屏/省电限制与旅程状态查看入口，没有把未知改为授权成功

### 独立执行与证据

正式检查及平台构建由主 agent 在本次复审中重新执行；没有把修复 agent 的日志当成本次重跑。

| 命令与执行位置 | 实际结果 |
| --- | --- |
| app：将原探针原样复制为临时 test/qa_a02_u3_second_review_test.dart，执行 `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test test/qa_a02_u3_second_review_test.dart --plain-name '新应用空库先展示可跳过的能力说明'` | 退出 0，原失败用例 1/1 通过；[日志](./A02-U3/logs/fix-main-review-20261003/original-first-use.log) |
| app：将修复探针副本复制到同一临时路径后执行 `flutter.bat --no-version-check test test/qa_a02_u3_second_review_test.dart` | 退出 0，2/2 通过，业务选择保留、OS=unknown、原生调用=0；[日志](./A02-U3/logs/fix-main-review-20261003/adapted-probes.log) |
| 根目录：`pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 退出 0，格式 48 文件/0 改动、analyze 无问题、正式 166/166 通过，含全部 33 项 U3；[日志](./A02-U3/logs/fix-main-review-20261003/full-check.log) |
| 根目录：`pwsh -NoProfile -File .\scripts\app.ps1 -Action apk` | 退出 0，assembleDebug 成功，约 6 秒；[日志](./A02-U3/logs/fix-main-review-20261003/apk.log)及 [APK 清单](./A02-U3/logs/fix-main-review-20261003/apk.json) |
| `D:\yixing-tools\android-sdk\platform-tools\adb.exe devices` | 退出 0，设备列表为空，未安装或运行 APK；[日志](./A02-U3/logs/fix-main-review-20261003/devices.log) |
| `git diff --check` 及文档链接/状态核对 | 退出 0，仅既有换行提示，本文最新结论、计划总览/编号行及 tracks 一致；[日志](./A02-U3/logs/fix-main-review-20261003/diff-check.log) |

原探针未修改。对比修复副本，唯一差异是手动重看场景先点击稍后并等待导航完成的 3 行步骤，原断言全部保留。临时 app/test 探针执行后删除，不计入 166 项正式测试。全量仍有 C07 屏幕外负向点击警告，原覆盖局限保留，本次未将其认作真机交互通过。

### 运行截图与剩余范围

逐张查看修复交付的 14 张新截图，390×844/1.0 与 360×800/1.3 均覆盖首访顶部/底部、继续后首页、跳过后首页、“我的”、重看和系统返回。尺寸、SHA-256 与修复清单全部匹配，见 [独立核对](./A02-U3/logs/fix-main-review-20261003/screenshots.json)。未覆盖旧图或重新生成修复截图。

首访为全屏说明，底部“继续浏览首页”可见；跳过/继续后的首页与返回“我的”均有三入口；长中文和大字号自然换行，未发现本批新增溢出或操作遮挡。首屏切到长卡片中段属于正常滚动视口，底部截图另核对最后操作；测试标识条属于隔离截图入口，不是正式产品内容。

截图使用正式 YixingApp 路由、内存库和 Windows 本机中文字体，不注入授权成功状态，不接入真实定位/地图/后台。命令式 push 重看时 routeInformationProvider 的底层 URI 仍为 /me，截图可见页和正式返回探针确认当前授权说明，不能只看 URI 判断页面未打开。

Android 仍为 unknown，其他平台为 unavailable。无副作用权限读取接口、真实系统设置返回、权限变化、后台/进程恢复/锁屏外出、地图/轨迹/媒体、R07 最终政策及完整图 01 对齐均未在本轮完成；Android 真机/模拟器运行与 iOS/macOS 构建和真机分别保留未验证。U1/U2/C03～C07/I02 原有验收边界不扩大。

### 范围与进度同步

复审开始保存 931 个 Git 非忽略原有文件的哈希（使用 core.quotepath=false 解析中文路径），另保存被忽略计划及 tracks/旧 QA 副本。最终只更新本文与 tracks 原有文件、忽略的开发计划和新增复审日志/清单，生产源码、原正式测试、原探针与交付截图保持不变，无文件缺失，见 [scope-audit.json](./A02-U3/logs/fix-main-review-20261003/scope-audit.json)。构建缓存与忽略日志不在原有文件哈希基线内，不声称全工作区字节级核对。

《开发计划.md》顶部/总览、A02/A02-U3 编号行及 conductor/tracks.md 同步为 **U3 本批局部复审通过，P2/P3 已关闭，后续权限及平台范围未完成**。修复自检和首轮失败记录保留，以本次复审为最新结论；未提交或推送。
