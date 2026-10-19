# A02-U3 首次引导与用户文案修复自检

日期：2026-10-03

状态：**修复已交付，待主 agent 复审**。本次对应 [独立审查](./A02-U3-review.md) 的首次引导 P2 与用户文案 P3，自检结果不替代主 agent 关闭问题。A02 整体仍进行中，原有页面/手动交互、U1/U2、C03～C07 与 I02 的历史验收范围保留

## 修复后的使用流程

普通启动且没有有效引导标记时，正式 `YixingApp` 从 `/authorization?firstUse=1` 展示授权说明

- “稍后处理，仅浏览”标记尚未决定项为稍后，并进入首页
- 页内返回、系统返回和“继续浏览首页”进入首页，保持未决定项，不要求用户同意任何说明
- 从隐私子页返回仍留在首访说明；从“我的”重看后返回原页面
- 阅读、跳过、普通返回及继续浏览不会申请系统权限、初始化地图 SDK 或开启采集，定向测试与独立探针的原生通道调用均为 0
- 沿用 go_router 对平台有效深链的优先处理，定向覆盖 `/records`、带查询参数的旅程详情、指定旅程旅记和 `/profile` 兼容入口

`main.dart` 在打开数据库后读取 `OnboardingStore`，仅将是否看过引导及保存回调注入 `YixingApp`。引导标记写入数据库旁的 `yixing.db.onboarding`，内容只有 `seen`，不会向 SQLite 增加表、字段或迁移

标记与业务同意、系统权限及高德服务同意分开：跳过或普通返回保存引导进度不意味着已授权；业务说明选择仍只在本次应用运行内保存。标记丢失、无法读取或内容不完整时继续展示可跳过说明。保存失败仍进入首页，并提示下次可能再次展示；重复点击只发起一次保存。存储测试在临时目录验证真实文件读写与重新创建 store 后的结果，重启界面用例验证已看标记进入首页且业务选择重置；未实际重启手机 APP

系统未知状态改成“系统权限暂无法读取”和“本页暂无法读取系统权限，请在系统设置中查看。”；未接入状态改成“当前设备暂不支持此功能，可继续浏览本机记录。”。隐私页的后台提示改为请用户在旅程详情查看记录状态，技术验证边界保留在 QA

## 本轮修改范围

| 文件 | 用途 |
| --- | --- |
| `app/lib/app.dart` | 首访初始路由与正式授权路由的首访参数，旧深链保持可达 |
| `app/lib/main.dart` | 加载与注入独立引导标记，不改变旅程/采集 repository |
| `app/lib/features/profile/data/onboarding_store.dart` | 数据库旁的独立引导进度文件，缺失或读取失败降级为可跳过说明 |
| `app/lib/features/profile/presentation/authorization_page.dart` | 首访退出目标、系统返回、继续浏览、保存失败提示与重复操作保护 |
| `app/lib/features/profile/presentation/authorization_state.dart` | 用户可理解的系统状态与设置提示 |
| `app/lib/features/profile/presentation/privacy_page.dart` | 移除用户页面的“待平台验证”措辞，保留实际使用限制 |
| `app/test/a02_u3_test.dart` | 保留原 21 项范围，新增 12 项首访/标记/返回/深链/文案验证 |
| `app/test/app_test.dart`、`c07_test.dart`、`place_event_app_test.dart`、`a02_u1_test.dart`、`a02_u2_test.dart` | 既有业务场景仅注入“已看过引导”前提，原断言保持不变 |
| `app/test/support/a02_u1_preview.dart` | 原 U1 隔离截图仍从已看过引导的业务场景开始 |
| `app/test/support/a02_u3_first_use_preview.dart` | 正式 YixingApp 路由、内存库的首访/跳过/继续/重看运行截图 |
| `docs/qa/a02-u3-fix-probes.dart` | 原独立探针的修复回归副本，只给手动重看场景增加先跳过引导步骤 |

本轮没有修改 Android/iOS 原生代码、数据库版本或迁移、共享业务模型、采集写逻辑、tracking repository、服务 token、依赖清单/锁文件、SDK 版本、忽略规则、server/admin，也没有提交或推送。未读取或改写真实用户记录

## 实际验证

| 执行位置与命令 | 结果与证据 |
| --- | --- |
| app：`D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test test/a02_u3_test.dart` | 退出 0，33/33；[最终定向日志](./A02-U3/logs/fix-20261003/u3-targeted-final.log) |
| 根目录：`pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 退出 0，格式 48 文件/0 改动、analyze 无问题、正式 166/166；[全量日志](./A02-U3/logs/fix-20261003/full-check.log) |
| app：复制原审查探针为临时测试，执行 `flutter.bat --no-version-check test test/qa_a02_u3_fix_probe_test.dart --plain-name '新应用空库先展示可跳过的能力说明'` | 退出 0，原失败用例原样 1/1 通过；[原首访探针日志](./A02-U3/logs/fix-20261003/original-first-use-probe.log) |
| app：将修复回归副本复制为同一临时测试后执行 `flutter.bat --no-version-check test test/qa_a02_u3_fix_probe_test.dart` | 退出 0，2/2；首次说明及手动重看/系统返回断言通过，OS=unknown、原生调用=0；[回归探针日志](./A02-U3/logs/fix-20261003/adapted-independent-probes.log) |
| app：`flutter.bat --no-version-check --show-test-device run -d flutter-tester -t test/support/a02_u3_first_use_preview.dart --no-pub` | 退出 0，14 张实际运行截图；[运行日志](./A02-U3/logs/fix-20261003/first-use-preview.log) |
| 根目录：`pwsh -NoProfile -File .\scripts\app.ps1 -Action apk` | 退出 0，Android debug APK 构建成功；[构建日志](./A02-U3/logs/fix-20261003/apk.log) |
| `D:\yixing-tools\android-sdk\platform-tools\adb.exe devices` | 退出 0，设备列表为空，未安装或运行 APK；[设备日志](./A02-U3/logs/fix-20261003/devices.log) |
| 根目录：`git diff --check` | 退出 0，仅既有 LF/CRLF 提示；[差异检查日志](./A02-U3/logs/fix-20261003/diff-check.log) |

原 `a02-u3-review-probes.dart` 和原独立审查结论保持不变。原重看探针假设启动就是首页，本轮只在独立副本的该场景加入首访跳过步骤；没有删除或放宽其业务选择、OS 未知及原生调用为 0 的断言。临时 app/test 探针执行后删除，166 项正式测试数量不包含这两项临时探针

执行过程的失败也保留：最初把真实文件 I/O 放入 widget 假时钟用例导致两次定向运行停在该用例，均主动中断，退出 1，未记作通过；随后将真实文件持久化测试放入普通异步测试，widget 用例专注启动注入与导航，再跑定向和全量通过。初版和第二次日志分别为 [u3-targeted.log](./A02-U3/logs/fix-20261003/u3-targeted.log)、[u3-targeted-rerun.log](./A02-U3/logs/fix-20261003/u3-targeted-rerun.log)。全量保留 C07 既有屏幕外负向点击警告，该用例不计作真机交互证明

## 运行截图与视觉检查

新增截图单独保存在 [fix-20261003 目录](./A02-U3/screenshots/fix-20261003/)，没有覆盖原 14 张 U3 交付图

390×844/1.0 和 360×800/1.3 各包含 7 张：首次说明顶部、底部及继续操作、继续后首页、跳过后首页、“我的”、重新查看说明、系统返回后的“我的”。逐张查看 14 张图，中文正常渲染，首访没有底部导航，跳过/继续后首页三入口显示，重看仍可滚动阅读，底部继续操作位于安全区上方。正文超过屏幕时使用正常滚动；未发现本批新增文字溢出或操作被固定栏遮挡

截图全部来自实际 flutter-tester 页面运行的 `RenderRepaintBoundary.toImage`，使用内存 SQLite，没有注入授权成功、拒绝或受限状态；Android 能力样式通过平台覆盖查看，仍为 Windows 运行证据。字体从本机 Microsoft YaHei 加载到测试进程，未复制或分发字体文件。截图上方标明“隔离测试数据”，没有用户照片或轨迹

运行日志的 path 记录 `routeInformationProvider` URI；命令式 push 重看说明时底层 URI 保持 `/me`，当前可见页面由 PNG、正式路由测试和独立探针确认。文件尺寸、SHA256 及运行来源记录在 [截图清单](./A02-U3/logs/fix-20261003/screenshots.json)；APK 的尺寸/哈希记录在 [产物清单](./A02-U3/logs/fix-20261003/apk.json)

## 复用与边界

检索并核对 [Flutter 官方 go_router 源码](https://github.com/flutter/packages/blob/main/packages/go_router/lib/src/router.dart)，同时读取本机锁定的 go_router 18.0.1 路由实现。该包来自 flutter/packages，采用 BSD-3-Clause；本轮复用现有路由能力，未复制第三方源码，也未增加 UI/状态管理/存储插件，依赖许可与来源继续沿用 `docs/open-source.md`。独立标记文件仅使用 Dart 自带文件 API

Android `map.state()` 的高德隐私初始化副作用未改变，授权页没有将它复用为权限读取接口。Android OS 仍为 unknown，iOS/其他平台仍为 unavailable。真实权限读取/申请、设置返回的真实变化、后台服务/进程恢复/连续外出、地图轨迹、媒体和 R07 正式政策仍按平台及 D/E 原任务推进；本轮没有 Android 真机或模拟器安装运行，没有 iOS/macOS 构建或运行

原主 agent 审查的问题需在修复后独立复审关闭。开发计划顶部/总览、A02/A02-U3 编号行及 conductor/tracks.md 更新为 **U3 修复已交付，待主 agent 复审**，A02 不标整体完成

原有文件范围核对覆盖 Git 非忽略文件及明确加入的规划文件，共 913 个；本轮 15 个范围内文件改变，其余 898 个哈希保持一致，没有纳入基线的文件缺失或范围外变更。原审查、原探针和原截图保持不变，临时正式目录探针已清理，见 [范围核对](./A02-U3/logs/fix-20261003/scope-audit.json)。忽略的日志/构建缓存不在这份原有文件哈希基线内，不声称全工作区字节级验收
