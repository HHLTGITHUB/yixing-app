> **最新交付（2026-09-29）**：独立复审发现的图 05 返回滚动位置 P2 已按第 10 节修复并自检，A02-U1 状态为**待验收**。前半部分保留旧四入口与三入口初次交付记录，最新结论以第 10 节和后续主 agent 复审为准；本文件不是独立复审结论。

# A02-U1 自检与交付记录

- 日期：2026-09-26（Asia/Shanghai）
- 范围：三入口导航修正、图 05 旅程入口、卡片旅记/轨迹 tripId 上下文与现有首页/本地数据回归
- 状态：**待验收**；本文件是实现自检，不是主 agent 独立复审结论
- 工程：`D:\yixing-app`；起始及交付 HEAD 均为 `26a39921539ce9571fe49dcd11b22ee92a52ac3b`
- 本轮未提交、未推送，不关闭整个 A02。C03～C07 原业务复审结论、I02 孤立会话恢复 P2 待修复状态保持不变

## 1. 阅读与工作区保护

已按任务包先核对《开发计划》总览、A02 子项与视觉门槛、《技术架构路线图》第六节、《大纲》第五节、`conductor/tracks.md`、`docs/agent-handoff.md`，再检查当前路由、首页、repository、创建/详情/时间线/本机记录及测试。复核 C03-C04、C05-C06、C07 第二轮复审和 I02 第三轮修复后的独立复审。实际打开查看全部 7 张设计 PNG，首页以 `UI设计图/02_首页.png` 为目标，图 05～07 的三入口不沿用

修改前检查 git status/diff。原工作区包含 Android、地图、tracking、数据库、iOS、文档等大量在途改动，不能把相对 HEAD 的完整 diff 当成本轮修改。起始状态、差异、778 个文件 SHA-256 和部分原文件备份在 `.runtime/a02-u1/`，没有 reset/restore/clean/stash，也没有修改忽略规则

最终 SHA-256 审计见 [scope-audit.json](./A02-U1/logs/scope-audit.json)：原文件仅允许清单内 10 个发生变化，无丢失、无意外改动；Android/iOS 配置、数据库迁移、共享模型、旅程详情、tracking、main、依赖/锁文件、忽略规则及旧 QA 结论均与起始内容一致。`TripRepository` 相对起始副本只新增 31 行只读统计方法，状态写操作没有改动

## 2. 实现与文件清单

### 已有文件修改

| 文件 | 本轮变化 |
| --- | --- |
| `app/lib/app.dart` | 三入口 ShellRoute；旅程入口直达图 05 列表；保留旧 `/timeline`、`/tracks`、`/records`、`/map` 与事件深链；共享选择、根导航返回刷新 |
| `app/lib/features/journeys/presentation/journeys_page.dart` | 图 02 信息结构：首页位置天气区、主卡、三格统计、两条最近历史；加载/失败/空态/ACTIVE/PAUSED/冲突；创建及返回刷新 |
| `app/lib/features/journeys/data/trip_repository.dart` | 新增 `homeStatistics()` 只读聚合投影；不改事务/状态写逻辑及数据库结构 |
| `app/lib/features/journeys/presentation/place_timeline_page.dart` | 仅增加 `embedded` 及省去嵌入场景重复 AppBar；保留时间线真实查询、分页、编辑和日期逻辑 |
| `app/lib/features/journeys/presentation/trip_tab_page.dart` | 兼容旧时间轴/轨迹入口；显式卡片 tripId 不存在时返回图 05 列表，不静默切换到另一段旅程 |
| `app/lib/features/journeys/presentation/place_event_detail_page.dart` | 事件详情对应旅程失效时返回图 05 列表 |
| `app/lib/features/profile/presentation/local_record_page.dart` | 查看旅程跳转轻量列表并保留“我的”来源；原统计返回刷新不变 |
| `app/test/app_test.dart` | 新首页开始入口文案、地图 tooltip；旧历史入口先滚动再点击；保留业务断言 |
| `app/test/c07_test.dart` | 列表限制提示、可见性定位与代理 `rawQuery` 委托；保留删除/统计/失败断言 |
| `app/test/place_event_app_test.dart` | 3 个旧首页历史入口增加 ensureVisible/pumpAndSettle；不删事件业务断言 |
| `开发计划.md`、`conductor/tracks.md` | 总览、A02 与 A02-U1 行、摘要同步为待验收；保留旧版本记录并补充本次修正证据 |

### 新增文件

- `app/lib/core/theme/app_theme.dart`：必要青绿、灰底、白卡、字体层级及圆角，不引入字体或组件依赖
- `app/lib/features/journeys/presentation/trip_selection.dart`：本次导航明确选择与刷新通知，不持久化，不写状态
- `app/lib/features/journeys/presentation/journey_card.dart`：首页/轻量列表重复摘要展示；真实时间、未知时长、中性无封面
- `app/lib/features/journeys/presentation/journey_list_page.dart`：真实未结束及最近 50 条历史、选择旅程、旅记/轨迹入口
- `app/lib/features/journeys/presentation/trip_tab_page.dart`：共享旅程解析、冲突/错误/回退、嵌入现有时间线、轨迹未接入说明
- `app/test/a02_u1_test.dart`：12 项新增查询/导航/刷新/适配用例
- `app/test/support/a02_u1_preview.dart`：独立 APK 的内存 SQLite 测试入口，正式 main 不引用；运行截图工具，不是静态仿图
- 本文件、`docs/qa/A02-U1/screenshots/`、`logs/` 与 `preview.init.gradle`：视觉、命令及隔离构建证据

不做：旅程详情重构、状态写入改造、采集/恢复修复、原生地图、D06 路线回放、登录会员、通知中心、E04 完整搜索筛选/封面、后端及平台配置

## 3. 数据来源与诚实降级

| 展示 | 数据口径/行为 |
| --- | --- |
| 当前旅程 | `listOpen()` 真实 ACTIVE/PAUSED；一条才作为当前，多条展示冲突和逐条入口，禁止新建；状态不冒充正在采集 |
| 开始旅程 | 现有创建页面和唯一性/重复点击保护；创建成功立即进原详情；提示“创建后进入详情，可手动开启位置记录” |
| 本周旅程 | 本地日历周一 00:00 至下一周一，使用 `started_at`，两端转 UTC 毫秒比较，排除 `deleted_at`；不是最近 50 条估算 |
| 地点事件 | 单条 SQL 内聚合 `place_event`，排除已删事件及父旅程已删除记录，与既有本机统计口径一致 |
| 聚合失败 | 加载与错误状态单列，可重新读取；不显示伪造 0，刷新手势的异常由页面处理 |
| 最近旅程 | `listEnded()` 的两条真实记录；名称、开始时间、可确定的结束时长；结束时间缺失/不合法写“时长未知” |
| 全部/选择 | 真实未结束记录 + 最近 50 条历史，页面明确提示限制；明确的有效旧链接即使不在 50 条内仍可进入 |
| 总里程 | `—` / “暂不可用”，不从点数或列表推算 |
| 地区 | “位置未获取”，首页未接可用授权地区来源；不推断拒绝权限，不自动定位/弹授权/初始化 SDK |
| 天气 | “天气暂未接入”，无服务调用、无固定温度和城市 |
| 封面/分类数 | 中性“无封面”，不借用设计照片；不编造餐厅/景点数量徽章，当前只展示已结束/进行中等真实状态 |
| 轨迹 | “轨迹回看尚未接入”；同 tripId 上下文可切换，独立“当前位置地图”明确不是旅程路线，仍走原同意与授权流程 |
| 通知/头像 | 未接入账号和通知能力，不显示虚假头像/红点；顶部仅保留真实地图工具入口 |

导航：明确有效选择优先，其次唯一未结束旅程，再其次最近历史；全空给首页开始入口，多未结束时不静默选择。自动回退不升级为用户明确选择，之后新出现当前旅程仍按优先级处理。只对明确不存在/已删除回退，普通数据库读取失败显示重试。时间轴/轨迹、首页/列表详情旧链接共用本次选择，返回/切 Tab 核实有效性

返回刷新不销毁同一 tripId 的时间线 State：保留所选日期和原事件页面的返回刷新；失效或切换旅程才更换上下文。已补旧日期编辑返回测试，避免导航刷新将日期重置为最近一天

## 4. 官方复用检索与安全边界

2026-09-26 实际检索/打开下列官方来源，采用现有版本的原生组件，不新增第三方 UI 套件、不复制整段第三方实现。**流程偏差：可核验的在线检索在交付前补齐，不能将本记录写成“修改前已完成全部联网检索”**

| 项目/方案 | 版本与来源 | 适用性/维护/依赖结论 |
| --- | --- | --- |
| Flutter Material | 本机 Flutter 3.44.9 / Dart 3.12.2；[官方仓库](https://github.com/flutter/flutter)、[NavigationBar API](https://api.flutter.dev/flutter/material/NavigationBar-class.html) | NavigationBar/Card/Theme/SafeArea 等足够表达本任务；官方 API、示例、issue/PR 与社区维护可查，不以 stars 代替适配判断 |
| go_router | 保留 18.0.1；[官方源码](https://github.com/flutter/packages/blob/main/packages/go_router/lib/src/route.dart)、[变更记录](https://github.com/flutter/packages/blob/main/packages/go_router/CHANGELOG.md) | ShellRoute 可保留既有 Navigator2 路径；没有额外状态框架。18.x 最低 Flutter3.44/Dart3.12，与当前环境一致；17.x/18.x 日志包含导航修复与 SDK 迁移，说明仍有维护，不能据此忽略回归 |
| 许可证 | [Flutter LICENSE](https://github.com/flutter/flutter/blob/main/LICENSE)、[go_router LICENSE](https://github.com/flutter/packages/blob/main/packages/go_router/LICENSE)，同时核对本机 LICENSE | BSD-3-Clause；源码/二进制分发保留版权、条款和免责声明，不以作者名背书；本轮无提取/改写第三方源码。字体用系统回退，照片未引入 |
| 安全信息 | [Flutter 安全政策](https://github.com/flutter/flutter/security)、[packages 安全公告](https://github.com/flutter/packages/security) | 查看的公开公告列出 shared_preferences_android/file_selector_android/image_picker 历史问题，这三项未出现在本工程本轮依赖树；这不是全量漏洞扫描或“零漏洞”证明。Flutter stable 安全支持不表示当前固定版本包含所有未来补丁 |

实际 `flutter pub deps --style=compact` 见 [依赖树](./A02-U1/logs/dependencies.log)。现有 go_router 的 collection/cupertino_ui/flutter/flutter_web_plugins/logging/material_ui/meta 及原有两个 UI 包 override 全部保留。依赖/锁文件哈希不变；不为“有更新可用”升级 SDK 或包。仅新增参数化只读 SQL 与本地路由/展示，无远程 URL 加载、敏感反序列化、权限扩展或脚本执行。既有原生地图供应链与商用授权边界本轮不重审、不宣称解决

检索限制：官方 go_router 目录首页一次抓取受限，转为直接读取官方 route.dart、CHANGELOG、LICENSE 和安全页；未虚构目录页面内容或发行时间。Flutter 仓库原始 `SECURITY.md` 请求返回 404，改查 GitHub 官方 security 页面并取得 200；未把不存在的文件当作已读取来源。原始请求结果见 [官方检索证据](./A02-U1/logs/open-source-check.json)

## 5. 自动化与构建结果

最终执行时间均为 2026-09-26；Windows 命令日志在本目录 `A02-U1/logs/`

| 命令（工作目录） | 退出码 | 实际结果 |
| --- | --- | --- |
| `pwsh -File .\scripts\app.ps1 -Action check`（根目录） | 0 | format 37 文件、0变化；analyze No issues；**89/89 tests passed**，其中新增 U1 用例12项，保留原 C03～C07/地图/tracking 测试 |
| `git diff --check`（根目录） | 0 | 无空白差异错误；已有 LF/CRLF 提示不等于构建失败 |
| `pwsh -File .\scripts\app.ps1 -Action apk`（根目录） | 0 | Android debug APK 构建成功；最终 aapt 验证包名 `com.yixing.app`；只构建，未安装覆盖用户正式应用 |
| `flutter pub deps --style=compact`（app目录） | 0 | 当前依赖树已留存，未更改任何依赖版本 |
| Gradle 独立 preview 构建（下节完整命令） | 0 | 独立 `com.yixing.a02u1preview`、空地图Key，aapt验证后安装；实际 Android Flutter/Impeller 渲染与ADB操作 |
| `adb install -r ...app-debug-preview.apk` / `am start` | 0 | 仅安装/启动本次独立测试包，无正式包覆盖、清数据或用户库写入 |

日志：[check](./A02-U1/logs/check-final.log)、[正式 APK](./A02-U1/logs/apk-final.log)、[preview](./A02-U1/logs/preview-final-build.log)、[diff](./A02-U1/logs/diff-check.log)、[构建摘要](./A02-U1/logs/build-hashes.json)

正式产物：`D:\yixing-app\app\build\app\outputs\flutter-apk\app-debug.apk`。隔离包：`D:\yixing-app\.runtime\a02-u1\app-debug-preview.apk`。后者仅测试、不是分发包，不要用替代正式应用

新增用例覆盖：自然周左右边界/跨周/57条统计不截50、已删父与事件排除；四入口选中态/旧路由；显式trip跨Tab/50条外旧链接/删除回退与清空；自动优先规则；多未结束冲突；聚合加载失败重试；重复创建保护、ACTIVE/PAUSED/结束返回刷新；事件编辑删除返回、旧日期不丢失；390/360宽、1.3文字、安全区、长中文不抛布局异常

### 失败历史与修正（不抹去未通过结果）

- 开发中曾出现 setState 回调返回 Future、2 项 lint；改为同步块体并修正格式后通过
- 第一轮根目录 check 为 83通过/3失败：新首页内容更高，旧 `place_event_app_test` 的历史卡点击落在视口外；仅补可见性滚动与动画等待，原业务断言保留。此前 app/C07 同类点击也按相同方式修正
- 最初预览命令误在 android 目录使用根目录相对路径，以及一次定向测试在项目根目录运行找不到 pubspec；均非代码/业务通过证据，改为正确工作目录后重跑通过
- 真机初次屏幕休眠导致黑屏/未触发截图；已唤醒并重新截图。预览宿主最初额外 Navigator 导致对话框逸出内层视口，已只改测试宿主为 builder；场景切换改无Navigator按钮，所有最终截图重新生成。最终删除对话框留在390视口内
- 第一轮390首页第二张历史卡露出不足：减少少量留白和底栏高度后两卡可见；360/1.3保留正常滚动，不缩字塞满
- 返回核实最初会重建嵌入时间线，补测后保留同trip State，89项最终检查包含旧日期返回回归
- Android构建仍提示现有 Gradle/Kotlin 迁移弃用与 SDK 工具版本警告，未越界修改平台配置；本轮未重跑 Android Lint/仪器测试

## 6. 实际 Flutter 截图、环境和复现

### 环境与边界

- Windows11；Flutter3.44.9 stable（framework6b182d2c75、engine5a2a6a42cc）、Dart3.12.2
- Android UROVO i6310 Pro，Android12/API31，物理720×1440，density320/DPR2，时区Asia/Shanghai；[实际设备读数](./A02-U1/logs/device.txt)
- 运行应用视口：390×844逻辑像素、textScaler1.0；补测360×844、1.3；内层MediaQuery上下安全区各24，外层FittedBox适配真机实际可见空间
- 截图方式：真实 Flutter Android/Impeller 已渲染的 RepaintBoundary 导出 PNG（pixelRatio1），所以文件为390×844或360×844；不是 Widget/golden/HTML/SVG仿图。`*-device.png` 是同场景ADB整屏720×1440佐证，含“测试数据”和场景工具栏
- 字体：生产 theme 未指定外部 fontFamily；设备 fonts.xml 的拉丁默认Roboto系列、中文NotoSansCJK系统回退。未安装/下载字体
- 内层安全区为受控布局测试，不等于全面验证真实刘海/手势导航/软键盘适配。没有 Windows桌面runner，也未做iOS构建或iPhone运行

### 数据与独立包

入口 `app/test/support/a02_u1_preview.dart` 用 `AppDatabase.open(path: inMemoryDatabasePath)`，固定 repository 时钟 **2026-09-26 12:00 Asia/Shanghai**。场景切换时销毁并重建内存库。标题统一含“测试数据”，无真实照片/轨迹；不打开用户 `yixing.db`，不修改设备日期时间

| 场景 | 数据 |
| --- | --- |
| empty | 0旅程/0事件 |
| history | ENDED：2026-09-25 14:20起192分钟、2026-09-24 10:05起155分钟；3个有效手动事件（前一旅程2个、后一旅程1个） |
| active / paused | history基础上加2026-09-26 09:00的ACTIVE/PAUSED；暂停标题为超长中文，统计3旅程/3事件 |
| conflict | active基础上加旧PAUSED，统计4/3；仅内存测试库去掉单未结束约束用于复现旧数据，不改工程迁移 |
| loading | 仅聚合读取await受控Future，页面持续loading，未伪造延迟网络 |
| error | 首次聚合受控失败，点击重新读取恢复真实空库，验证错误不显示0、成功后才显示0 |

复现构建（不改任何 `app/android` 文件；[init脚本](./A02-U1/preview.init.gradle)只对本次Gradle调用覆写applicationId并清空地图Key）：

```powershell
cd D:\yixing-app\app\android
$env:JAVA_HOME='C:\Program Files\Java\jdk-17.0.18'
.\gradlew.bat -I D:\yixing-app\docs\qa\A02-U1\preview.init.gradle -Ptarget=D:\yixing-app\app\test\support\a02_u1_preview.dart -Ptarget-platform=android-arm64 -Pdart-obfuscation=false -Ptrack-widget-creation=true -Ptree-shake-icons=false assembleDebug
# aapt确认com.yixing.a02u1preview后，再安装app/build/app/outputs/apk/debug/app-debug.apk
# 不使用正式com.yixing.app包执行截图
```

设备上顶部场景按钮按 empty→history→active→paused→conflict→loading→error 循环；宽度按钮切390/1.0与360/1.3；相机按钮保存 `code_cache/a02_<scene>_<width>_<scale>.png`，通过 `adb exec-out run-as com.yixing.a02u1preview cat ...`以二进制导出；整屏用 `adb exec-out screencap -p`。四Tab与主卡/表单/对话框均是正式页面，不是测试绘制版本。预览不注入trackingRepository，未同意或启动地图/采集

### 目标/实际对照与逐项差异

目标原图：`D:\yixing-app\UI设计图\02_首页.png`。对照图仅裁去目标外框/编号、等比缩放到同一390内容宽，未拉伸高度；右侧原始运行截图保持390×844

![图02目标与实际运行对照](./A02-U1/screenshots/comparison-02-home.png)

| 核对项 | 自检结果与差异 |
| --- | --- |
| 信息结构 | 顶部地区天气→白主卡/青绿大按钮→三格统计→最近旅程/全部→两张摘要→四入口，与图02逐项对应，不是旧列表染色 |
| 视觉 | 青绿#0D9488、浅灰#F6F8FA、白卡/深色标题/灰蓝辅助，横距20、卡片圆角22、主操作热区≥52；采用系统字形，与设计字形/阴影不是逐像素复刻 |
| 最近旅程密度 | 390/1.0历史场景两卡完整可见，底栏独立布局；真实日期/时长替代“今天/昨天”，中性无封面替代照片，分类数量徽章未伪造 |
| 主卡语义 | 按数据状态改变标题/操作；用开始旅程而不是暗示自动采集的“开始记录”，不显示“定位已就绪”或采样周期承诺 |
| 顶部内容 | 无授权地区、天气、账号通知数据时诚实降级；地图工具代替无功能的铃铛/头像，不请求位置 |
| 360/1.3 | 长中文主卡两行省略；必要说明换行，列表可滚动，最后卡片及四入口均可读，无溢出条；不要求全部内容一屏容纳 |
| 其他页面 | 时间轴仍为现有真实事件UI；轨迹为未接入上下文；我的功能不扩展；表单/删除对话框主题实机目视复核。本轮不宣称图03～07整体对齐 |

运行原图（均有同名 `-device.png`）：

- [空首页](./A02-U1/screenshots/empty-390-1.0.png)、[有历史](./A02-U1/screenshots/history-390-1.0.png)、[ACTIVE](./A02-U1/screenshots/active-390-1.0.png)、[PAUSED/长中文](./A02-U1/screenshots/paused-390-1.0.png)
- [冲突](./A02-U1/screenshots/conflict-390-1.0.png)、[加载](./A02-U1/screenshots/loading-390-1.0.png)、[失败](./A02-U1/screenshots/error-390-1.0.png)、[重试恢复](./A02-U1/screenshots/error-retry-390-1.0.png)
- [时间轴](./A02-U1/screenshots/timeline-390-1.0.png)、[轨迹未接入](./A02-U1/screenshots/tracks-390-1.0.png)、[我的](./A02-U1/screenshots/profile-390-1.0.png)
- [360/1.3首屏](./A02-U1/screenshots/paused-long-360-1.3.png)、[360/1.3滚动后](./A02-U1/screenshots/paused-long-scrolled-360-1.3.png)
- [创建表单](./A02-U1/screenshots/create-form-390-1.0.png)、[原旅程详情](./A02-U1/screenshots/history-detail-390-1.0.png)、[删除确认](./A02-U1/screenshots/delete-dialog-390-1.0.png)
- [状态总览](./A02-U1/screenshots/states-overview.png)、[PNG尺寸及SHA256](./A02-U1/logs/screenshot-manifest.json)

## 7. 验收边界和交接

| 维度 | 本轮结论 |
| --- | --- |
| 本地业务/自动化 | 自检通过；89项是本轮实际运行，非引用旧数字；主agent独立审查待做 |
| 图02/导航视觉 | 已有真实Android渲染、等宽目标对照及多状态目视自检；**待验收**，不能用测试通过代替独立设计审查 |
| Android | debug构建通过，独立包单机UI渲染与导航/表单/对话框现场检查；不是正式用户库/权限/生命周期/锁屏/外出验收 |
| iOS | 本轮未在macOS编译、未签名/安装/真机验证；不借用旧B01结果宣称本轮通过 |
| 旧业务/可靠性 | C03～C07历史结论保留。I02孤立会话恢复P2仍待修复，未越界修复，也未重跑独立恢复探针。U2/U3、D/E完整视觉与能力待后续 |

测试用预览包仍留在设备上便于复核；其内存样例不持久化。正式应用未安装覆盖、未清数据，仓库无提交/推送。后续由主 agent 独立复审本轮差异、截图、日志，再决定是否更改 U1 状态


## 8. 续跑交付核对（2026-09-26）

- 续跑只补充检索限制说明和交付证据，未再修改应用源码、平台配置或原业务复审记录
- 再次执行 `pwsh -NoProfile -File .\scripts\app.ps1 -Action check`，退出码 0；格式检查 37 文件、0 改动，analyze 无问题，89/89 测试通过；见 [续跑日志](./A02-U1/logs/check-delivery.log)
- 再次执行 `git diff --check`，退出码 0；按起始 778 文件 SHA-256 复核，无丢失、无越界修改或新增。相对 HEAD 的既有 Android/iOS/tracking 等改动不是本轮差异，全部保留
- 已重新生成 34 张 PNG 的尺寸/SHA-256 清单及关键源码/正式APK/隔离APK哈希。原记录中的源码与两份APK哈希均未变化；本次没有重复构建或安装覆盖正式包
- 再次实际查看图02对照、状态总览、360/1.3截图及 Android 整屏佐证；原图未重绘或重新缩放。设备/视口/内存测试数据与第6节一致
- 核对《开发计划.md》顶部总览、A02/A02-U1编号行及 `conductor/tracks.md`，均保持“待验收”；C03～C07与I02既有结论不变。完整范围和命令结果见 [续跑审计](./A02-U1/logs/delivery-audit.json)

## 9. 三入口导航修正交付（2026-09-26～28）

本节覆盖本次修正，优先于上文旧四入口记录：

- 底部 NavigationBar 只有“首页／旅程／我的”；“旅程”直接进入 `JourneyListPage`（`/journey-list`），旧 `/journeys` 仍是首页
- 图 05 卡片的“旅记”进入 `/journeys/<tripId>/journal`，“轨迹”进入 `/journeys/<tripId>/tracks`；两个操作都从同一张卡片传递同一有效 `tripId`，保留三入口底栏及返回列表上下文。旧 `/journeys/<tripId>/events` 事件深链仍可达
- 显式轨迹路径的旅程不存在或已逻辑删除时显示明确错误并返回图 05 列表；时间线、事件详情的失效按钮也回图 05 列表。旧 `/timeline`、`/tracks` 仍可达但不再是底部入口，当前位置 `/map` 仍明确不是指定旅程路线
- 既有 `listOpen()`、`listEnded()`、`homeStatistics()` 和事件查询继续使用真实本地 SQLite；图 05 搜索区直接写“搜索与筛选暂未接入”，完整搜索/筛选/封面/统计仍留给 E04，不写入演示数据

### 本次文件清单

| 文件 | 本次导航修正 |
| --- | --- |
| `app/lib/app.dart` | 三入口选中态、旅程入口直达列表、显式轨迹路由、旧路径兼容 |
| `app/lib/features/journeys/presentation/journey_list_page.dart` | 图 05 结构、真实列表、加载/错误重试、卡片旅记/轨迹入口和返回刷新 |
| `app/lib/features/journeys/presentation/trip_tab_page.dart` | 显式 `tripId` 上下文与失效安全回退；旧时间轴/轨迹路径保留 |
| `app/lib/features/journeys/presentation/trip_selection.dart` | 刷新通知注释与三入口语义一致，运行逻辑不变 |
| `app/lib/features/journeys/presentation/place_timeline_page.dart`、`place_event_detail_page.dart` | 旅程失效时返回图 05 列表 |
| `app/test/a02_u1_test.dart` | 三入口、卡片同一 `tripId`、删除/不存在回退和旧路径回归；保留原业务用例 |
| `app/test/c07_test.dart` | 仅更新图 05 列表限制提示的预期文案，删除/统计业务断言不变 |
| `docs/qa/A02-U1-checks.md`、`开发计划.md`、`conductor/tracks.md` | 本次交付记录与状态同步为待验收 |

### 状态与数据场景

定向 A02-U1 的 14 项测试覆盖空数据、加载、聚合失败重试、ACTIVE、PAUSED、多未结束冲突、唯一/多历史、最近 50 条限制、有效旧链接、删除后的刷新、事件编辑删除返回和 390/360 宽度文字缩放。卡片旅记/轨迹及同路由切换均校验 `tripId`；列表与首页读取失败均保持错误态，不把失败伪装为 0；轨迹页只显示“轨迹回看尚未接入”，不会把当前位置地图冒充指定旅程轨迹。

真实数据来源是应用本机 SQLite 的 `trip`、`place_event` 聚合；截图数据来自隔离 APK 的内存 SQLite，标题带“测试数据”，不打开或写入用户库。首页总里程、地区、天气和封面/分类数继续诚实降级。

### 实际 Flutter 截图与目标差异

截图由 `app/test/support/a02_u1_preview.dart` 运行在 Android Flutter/Impeller 页面后通过 `RepaintBoundary` 导出，尺寸为 390×844 / 1.0 和 360×844 / 1.3：

- 首页实际：[390×844 空数据](./A02-U1/screenshots/home-empty-390-1.0-final.png)、[390×844 有历史](./A02-U1/screenshots/home-history-390-1.0-final.png)、[360×844 / 1.3 有历史](./A02-U1/screenshots/home-history-360-1.3-final.png)
- 旅程列表实际：[390×844](./A02-U1/screenshots/journey-list-390-1.0-final.png)、[360×844 / 1.3](./A02-U1/screenshots/journey-list-360-1.3-final.png)、[空数据](./A02-U1/screenshots/journey-list-empty-390-1.0-final.png)
- 卡片进入：[旅记](./A02-U1/screenshots/journey-journal-390-1.0-final.png)、[轨迹能力降级](./A02-U1/screenshots/journey-tracks-390-1.0-final.png)
- 首页状态：[ACTIVE](./A02-U1/screenshots/home-active-390-1.0-final.png)、[PAUSED](./A02-U1/screenshots/home-paused-390-1.0-final.png)、[多未结束冲突](./A02-U1/screenshots/home-conflict-390-1.0-final.png)、[加载](./A02-U1/screenshots/home-loading-390-1.0-final.png)、[错误](./A02-U1/screenshots/home-error-390-1.0-final.png)、[重试恢复](./A02-U1/screenshots/home-error-retry-390-1.0-final.png)
- 目标/实际对照：[图02](./A02-U1/screenshots/comparison-02-home-final.png)、[图05](./A02-U1/screenshots/comparison-05-list-final.png)；[最终截图尺寸及 SHA-256](./A02-U1/logs/screenshot-three-entry.json)

| 目标图 | 实际差异 |
| --- | --- |
| 图 02 首页 | 信息层级、主卡、三项统计、最近旅程和三入口对应；真实实现把示意城市/天气/头像/通知改为“位置未获取／天气暂未接入／地图工具”，把“开始记录”和固定采样承诺改为手动“开始旅程”，未知总里程显示“—/暂不可用”，无封面不借用设计照片 |
| 图 05 过往旅程列表 | 入口、搜索区位置、卡片层级、旅记/轨迹按钮和三入口对应；搜索区明确标“暂未接入”。完整封面、城市/地点筛选、12/8/42 等示意统计、无限分页和完整搜索仍由 E04 接入，当前只展示真实未结束及最近 50 条记录 |

### 实际命令结果与未验证范围

- `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check analyze`：0，No issues found
- `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test test/a02_u1_test.dart`：0，14/14 passed
- 根目录 `pwsh -NoProfile -File .\scripts\app.ps1 -Action check`：最终退出码 0，格式检查 37 文件 0 改动，analyze 无问题，91/91 测试通过；见 [最终全量检查日志](./A02-U1/logs/check-three-entry-delivery.log)。首次全量检查有 1 条旧 C07 文案断言失败，已按真实列表提示更新断言并重跑；失败记录见 [首轮日志](./A02-U1/logs/check-three-entry.log)
- 隔离预览 Gradle 命令（`docs/qa/A02-U1/preview.init.gradle`，`com.yixing.a02u1preview`）：0，BUILD SUCCESSFUL；`aapt` 核对独立包名后只安装隔离包并导出上述截图，见 [最终构建日志](./A02-U1/logs/preview-three-entry-final2.log)
- 根目录 `git diff --check`：退出码 0，无空白差异错误；既有文件的 LF/CRLF 提示不影响结果，见 [差异检查日志](./A02-U1/logs/diff-three-entry.log)
- Android 本轮只构建并安装独立 `com.yixing.a02u1preview` 截图包，未重新构建或安装正式 `com.yixing.app` 包；iOS 未在 macOS 编译、签名、安装或真机验证；Windows 桌面、真实刘海/手势导航和软键盘也未在本次截图范围内验证

本次实现交付状态保持 **待验收**，不自行宣布主 agent 通过；未提交、未推送，也未 reset/clean/stash。

## 10. 图 05 返回滚动位置 P2 修复交付（2026-09-29）

依据 [独立复审](./A02-U1-review.md) 的两条原探针，原行为是列表中部进入旅记或轨迹，返回后真实 SQLite 重读跨过加载帧，滚动位置从 1981.0 归零。`FutureBuilder` 等待期间会卸载 `ListView`，修复给普通列表与选择器列表各自设置稳定的 `PageStorageKey`，让同一路由的滚动位置在卸载与重建之间恢复。新 Future 在列表重建时创建，由 `FutureBuilder` 同帧订阅，避免返回后快速读取失败产生游离异常；没有取消 `_open()`、`_openTab()` 或下拉刷新的数据重读，错误仍显示并可重新读取。

| 实际返回操作 | 修复后结果 |
| --- | --- |
| 原独立探针：第 11 张卡片→旅记→系统返回；延迟真实查询跨加载帧 | 1981.0 → 1981.0 |
| 原独立探针：第 11 张卡片→轨迹→系统返回；延迟真实查询跨加载帧 | 1981.0 → 1981.0 |
| 新回归：列表中部→详情→系统返回；延迟查询并确认加载帧 | 1882.0 → 1882.0 |
| 新回归：再次进入详情→返回时立即注入读取失败→显示错误→重新读取 | 1882.0 → 1882.0；错误没有被当成空列表或游离异常 |
| 新回归：普通列表中部→打开“选择旅程”列表→返回 | 选择器从 0.0 开始，返回原列表仍保持原位置，两个用途不串用滚动状态 |
| 新回归：第 21 张卡片详情中执行真实 UI 删除；再从另一卡片返回前把隔离测试库缩短为 3 条 | 被删卡片不再显示；原位置 3552.0 调整为 265.0，新最大位置 265.0，无越界 |

上述返回操作在 Windows Flutter WidgetTester 中直接点击生产卡片、详情删除按钮并执行系统返回，数据来自隔离内存 SQLite；原独立探针文件未修改。测试库批量缩短仅用于验证边界，不是用户库操作。**这些是实际 Flutter 页面操作和像素位置记录，不是 Android/iOS 真机复现**。

本轮文件范围：`app/lib/features/journeys/presentation/journey_list_page.dart` 增加列表键并调整新 Future 的订阅时机；`app/test/a02_u1_test.dart` 增加详情慢速返回、立即失败重试、选择器隔离、真实 UI 删除和短列表边界回归；本自检、`开发计划.md` 与 `conductor/tracks.md` 同步为待验收。原截图预览入口 `app/test/support/a02_u1_preview.dart` 曾临时增加长列表场景尝试设备验证，因设备未连接已还原到复审前 SHA-256 `42a4ac74692de19d34743ce3ea8adef0a112c7752619e097d3e863e49810db06`，未作为本次代码改动交付。未改 tracking、数据库迁移、平台配置、依赖、旅程详情或独立探针。

| 命令（Windows） | 结果与证据 |
| --- | --- |
| `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\a02-u1-review-probes.dart`（`app`） | 退出 0，原独立探针 2/2 通过；[最终探针日志](./A02-U1/logs/p2-probes-fix-final.log) |
| `pwsh -NoProfile -File .\scripts\app.ps1 -Action check`（根目录） | 退出 0，格式检查 37 文件 0 改动，analyze 无问题，正式测试 94/94 通过；[最终全量日志](./A02-U1/logs/check-p2-fix-final.log) |
| 隔离 `com.yixing.a02u1preview` Gradle `assembleDebug` | 退出 0，BUILD SUCCESSFUL；[构建日志](./A02-U1/logs/preview-p2-fix.log)。`aapt` 核对独立包名后尝试 `adb devices`，返回空设备列表，未安装、未运行或生成本轮 Android 返回截图 |
| `git diff --check` | 退出 0，无空白差异错误；仅既有 LF/CRLF 提示，见 [最终差异检查日志](./A02-U1/logs/diff-p2-fix-final.log) |

本轮可确认 Windows Flutter 返回行为；Android/iOS 真机返回、正式包安装、iOS/macOS 编译与真实用户库均未验证。A02-U1 **待验收**，由主 agent 再次独立复审；原 C03～C07 与 I02 结论保持不变，未提交或推送。
