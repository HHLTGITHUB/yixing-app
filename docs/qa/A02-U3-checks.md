# A02-U3 自检记录

> 最新状态：2026-10-03，首次引导 P2 与用户文案 P3 修复已交付，待主 agent 复审，见 [修复自检](./A02-U3-fix-checks.md)。下文保留 2026-09-30 原交付证据，当前状态不再沿用其首次引导未接入行为；原 [独立审查](./A02-U3-review.md) 保留

日期：2026-09-30  
状态：**已实现，待主 agent 验收**  
范围：授权引导与“我的”统一；A02 整体仍为进行中

## 实现范围

本批沿用现有 Flutter Material、go_router、SQLite 和主题代码，没有新增依赖，也没有修改 Android/iOS 原生代码、数据库版本/迁移、采集状态写逻辑、tracking_repository.dart、服务会话恢复、server、admin、依赖锁文件或 SDK 版本。

已接入：

- “我的”保留三入口上下文，统一使用当前青绿色主题、浅色背景、白色圆角卡片、标题层级、安全区和可换行列表项
- “我的”提供本机记录、授权说明、数据与隐私、高德地图服务设置、关于忆行入口
- 授权说明集中展示定位、后台持续记录、地图/地点服务、本机保存和隐私范围
- 业务说明状态单独使用 undecided、agreed、deferred、withdrawn 模型；系统状态单独使用 unknown、authorized、denied、restricted、unavailable
- 支持普通返回、稍后处理、从“我的”重新进入、逐项同意和逐项撤回；撤回只影响本次运行的业务说明选择
- Android 的系统设置和地图服务页均由用户明确点击触发；返回后不猜测 OS 权限或高德服务同意
- /profile 安全重定向到 /me，/records、/privacy、/authorization 保持可达
- 本机记录继续读取真实 LocalRecordRepository，保留加载、真实空结果、失败重试和返回后刷新行为
- 截图入口使用内存 SQLite、明确标记的隔离状态和本机中文字体，不读取用户数据库，不调用原生服务或网络

明确降级：

- 正式入口不主动读取 OS 权限，因此 Android 默认显示“未读取／待平台验证”，不能把未知状态冒充授权或拒绝
- 地图服务同意在现有地图页查看；授权说明页只提示可能联网和进入前的影响
- 授权说明选择只保存当前应用会话，重启后重置；它不替代系统权限或高德服务同意
- 系统设置打开成功只表示已发送打开请求，不表示用户已经授权；打开失败可重试
- “照片与视频”显示“暂未接入”，没有虚假的相册、相机、上传或成功按钮
- 隐私说明明确本机保存、无登录/云同步/云备份、卸载或清除数据的风险，以及业务同意、系统权限和地图服务撤回的不同入口

暂未接入：

- iOS/macOS 的真实权限读取、申请和系统设置适配
- 当前授权说明页内的真实权限申请按钮
- 照片/视频选择、拍摄、上传、云同步、登录和账号体系
- 地点搜索、自动识别、旅程轨迹回放、里程、真实外出连续采集
- Android/iOS 真机权限、后台服务、地图和媒体场景

## 定向测试

从 D:\yixing-app\app 执行：

| 命令 | 结果 |
| --- | --- |
| D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test test/a02_u3_test.dart | 退出 0，21/21 通过 |
| D:\yixing-tools\flutter\bin\dart.bat format test/support/a02_u3_preview.dart | 退出 0，格式化完成；曾有一次目录重复的无效命令，未修改文件 |
| D:\yixing-tools\flutter\bin\flutter.bat --no-version-check --show-test-device run -d flutter-tester -t test/support/a02_u3_preview.dart --no-pub | 退出 0，14 张实际运行截图；隔离内存库和模拟授权状态，服务未启动 |

全量检查第一次执行在 analyze 阶段退出 1，原因是截图入口多余导入 sqflite；删除该导入后重新执行，最终 check 退出 0。截图入口第一次运行也因缺少 flutter/services.dart 的 FontLoader 导入退出 1，补充导入后重新运行退出 0；这些失败没有被写成通过。

A02-U3 定向测试覆盖：

- 从“我的”进入授权说明、返回、重新打开、同意和撤回
- 稍后处理仅标记未决定项，不触发权限、地图或后台服务
- OS 未知、已授权、拒绝、受限、暂未接入状态和业务说明正交展示
- Android 系统设置显式点击、重复点击保护、失败重试和返回
- 地图服务二次确认、取消、确认进入和返回阅读位置
- /profile、/records、/privacy 旧路径/直链行为
- 本机记录加载、失败、重试和空结果
- 360/390 宽度、1.0/1.3/2.0 文字缩放、安全区和长中文滚动

## 运行截图

截图目录：[A02-U3/screenshots](./A02-U3/screenshots/)

全部 PNG 由 RenderRepaintBoundary.toImage(pixelRatio: 1) 从实际 flutter-tester 页面运行时取图，尺寸/哈希清单为 [screenshots.json](./A02-U3/logs/screenshots.json)。

| 场景 | 截图 |
| --- | --- |
| “我的”统一页面，390×844、1.0 | [profile-390-1.0.png](./A02-U3/screenshots/profile-390-1.0.png) |
| 授权未决定首屏/底部 | [authorization-unknown-390-1.0.png](./A02-U3/screenshots/authorization-unknown-390-1.0.png)、[authorization-unknown-bottom-390-1.0.png](./A02-U3/screenshots/authorization-unknown-bottom-390-1.0.png) |
| 业务说明已同意，OS 已授权 | [authorization-agreed-390-1.0.png](./A02-U3/screenshots/authorization-agreed-390-1.0.png) |
| 业务说明已撤回，OS 被拒绝 | [authorization-withdrawn-390-1.0.png](./A02-U3/screenshots/authorization-withdrawn-390-1.0.png) |
| 稍后处理，OS 受限 | [authorization-deferred-390-1.0.png](./A02-U3/screenshots/authorization-deferred-390-1.0.png) |
| 当前平台暂未接入 | [authorization-unavailable-390-1.0.png](./A02-U3/screenshots/authorization-unavailable-390-1.0.png) |
| 隐私说明 | [privacy-390-1.0.png](./A02-U3/screenshots/privacy-390-1.0.png) |
| 本机记录加载/空/失败 | [records-loading-390-1.0.png](./A02-U3/screenshots/records-loading-390-1.0.png)、[records-empty-390-1.0.png](./A02-U3/screenshots/records-empty-390-1.0.png)、[records-error-390-1.0.png](./A02-U3/screenshots/records-error-390-1.0.png) |
| OS 拒绝，360×800、1.3 | [authorization-denied-360-1.3.png](./A02-U3/screenshots/authorization-denied-360-1.3.png) |
| OS 受限，360×800、1.3 首屏/底部 | [authorization-restricted-360-1.3.png](./A02-U3/screenshots/authorization-restricted-360-1.3.png)、[authorization-restricted-bottom-360-1.3.png](./A02-U3/screenshots/authorization-restricted-bottom-360-1.3.png) |

截图中的所有记录和权限状态均为隔离测试数据或状态注入，不能作为真实授权、后台服务、地图、媒体或外出采集证据。Windows flutter-tester 不是 Windows 桌面壳，也不是 Android/iOS 真机。

## 必要回归与平台边界

- Windows 静态/widget 范围：定向 21/21 通过；截图入口退出 0；根目录 scripts/app.ps1 -Action check 退出 0，格式 46 文件、analyze 无问题、全量 154/154 测试通过；git diff --check 退出 0，仅有既有 LF/CRLF 提示
- Android 构建：根目录 scripts/app.ps1 -Action apk 退出 0，Flutter assembleDebug 成功，产物为 app/build/app/outputs/flutter-apk/app-debug.apk；有既有 SDK XML 版本提示，没有构建错误
- Android 真机：未安装或运行本批 APK；adb devices 退出 0，当前只列出 emulator-5554，未把模拟器或静态构建当作实体手机验收，权限、地图、后台服务和媒体流程仍未验收
- iOS/macOS：当前批次未构建、签名、安装或运行
- 权限申请：未执行真实 OS 权限申请；当前页面只做明确说明、只读状态呈现和显式系统设置入口
- 后台服务：未做锁屏、进程退出、并发服务或连续外出验收
- 地图：未在本批启动地图 SDK、网络请求或真实位置验证
- 媒体：当前能力暂未接入，未申请相册/相机权限，也未做媒体验证

## 修改与交接说明

本批相关文件作用：

- app/lib/app.dart：统一三入口、授权/隐私路由、旧路径兼容和会话注入
- app/lib/features/profile/presentation/authorization_state.dart：业务说明与 OS 状态的明确模型
- app/lib/features/profile/presentation/authorization_page.dart：可读、可跳过、可重开、可撤回和显式系统设置/地图入口
- app/lib/features/profile/presentation/profile_page.dart：统一“我的”分组、主题和授权/隐私入口
- app/lib/features/profile/presentation/privacy_page.dart：本机保存范围、数据风险和撤回说明
- app/lib/features/profile/presentation/local_record_page.dart：沿用真实本机记录读取并统一主题、安全区和反馈
- app/test/a02_u3_test.dart：A02-U3 定向行为、状态、旧路径和窄屏回归
- app/test/support/a02_u3_preview.dart：隔离数据库/状态的实际运行截图入口
- docs/qa/A02-U3/screenshots/、docs/qa/A02-U3/logs/screenshots.json：截图与尺寸/哈希证据

未提交、未推送；既有工作树改动保持原状。状态只记为“已实现，待主 agent 验收”，不关闭 A02 或 A02-U3 的主 agent 复审。
