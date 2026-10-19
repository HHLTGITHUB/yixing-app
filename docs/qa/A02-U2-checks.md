# A02-U2 首批页面结构与已有能力接入自检

日期：2026-09-30。状态：**A02-U2 首批页面结构与已有能力接入已交付，待主 agent 独立复审**。这是实现方自检与交付证据，不是独立复审结论，不关闭整张图 03、整个 U2/A02、D/E、I02 或 I05

## 目标与本批范围

按《大纲》第五节和 `UI设计图/03_记录中.png` 建立记录页的信息层级，接入已经存在的真实旅程、采集摘要和地点事件。页面顺序为地图区域 → 旅程与采集状态 → 地点信息 → 三项统计 → 最近地点事件 → 固定操作栏

修改前分支为 `codex/b02-ios-testflight`，HEAD 为 `26a39921539ce9571fe49dcd11b22ee92a52ac3b`。工作区本来已有大量修改，本批相对修改前文件比较；不把相对 HEAD 的全部差异算成本批成果。基线、原始 git status、原始跟踪差异和相关文件副本保存在 `D:/yixing-app/.runtime/a02-u2/baseline/`

| 本批文件 | 实际修改 |
| --- | --- |
| `app/lib/features/journeys/presentation/journey_detail_page.dart` | 图 03 布局、固定操作栏、真实事件概览、事务后立即展示状态、确认与提交保护、返回重读及失效旅程回退 |
| `app/lib/features/journeys/presentation/journey_tracking_card.dart`（新增） | 采集状态独立展示、5 秒局部刷新、查询失败重试、迟到结果与销毁保护 |
| `app/lib/features/journeys/data/place_event_repository.dart` | 仅新增只读 `overview`，不改原有写事务 |
| `app/lib/app.dart` | 详情路由注入已有事件仓库，并按显式旅程 ID 设置 key |
| `app/test/a02_u2_test.dart`（新增） | 28 项定向正式回归，使用真实内存 SQLite 和受控桥接/延迟 |
| `app/test/place_event_app_test.dart` | 原 3 个时间线入口操作前增加滚动与布局帧等待，业务断言原样保留 |
| `app/test/c07_test.dart` | 原失效/直接删除详情回退改为真实图 05 路径，增加精确路径/列表标题断言，保留删除事实与异常断言 |
| `app/test/support/a02_u2_preview.dart`（新增） | 隔离 SQLite 内存库、普通 `flutter run` 页面截图入口，模拟服务状态明确标记 |
| `docs/qa/A02-U2-checks.md`、`docs/qa/A02-U2/`（新增） | 自检、运行截图、目标对照、命令日志和审计清单 |
| 本地 `开发计划.md`、`conductor/tracks.md` | 总览、A02-U2 行与摘要同步为首批待独立复审 |

`main.dart`、全局主题、旅程写仓库、实体枚举、数据库结构/迁移、TrackingRepository、Android 原生服务/桥接/权限、U1 首页和图 05 源码没有本批修改。依赖、锁文件、构建配置、包名、签名、Key、`.gitignore`、server、admin 和 iOS 配置没有本批改动。原独立探针与原复审报告没有修改；受保护文件的基线 SHA-256 核对见 [交付审计](./A02-U2/logs/delivery-audit.json)

## 数据来源、降级与后续归属

| 图 03 区域 | 本批真实来源与行为 | 明确降级与后续任务 |
| --- | --- | --- |
| 地图 | 顶部保留中性区域，点击“查看当前位置”才进入既有 `/map` 工具 | “旅程地图暂未接入”“当前位置工具，不是本旅程路线”；没有路线或地点联动，归 D02/D06 |
| 旅程 | `TripRepository.getById(tripId)`，标题、状态、开始/结束时间按旅程时区展示 | 缺少旧结束时间显示“未知”；删除或不存在显示明确提示，回到 `/journey-list` |
| 采集状态 | 现有 `TrackingRepository.summary/isEnabled/start/stop`；摘要区自行刷新 | 不以 ACTIVE 或残留会话段宣称正在采集；真实 Android 服务和连续记录仍需 I02/I05 设备验证 |
| 地点信息 | 当前地点明确未识别；概览最近一条有效事件标注“最近地点记录” | 不使用历史事件表示当前所在位置，不生成假停留时长；D03/D04 尚未接入 |
| 修正 | 最近事件为可编辑的 MANUAL 时才显示，进入该事件现有编辑路径 | AUTO 事件没有本批编辑入口，不新增分类、评分或自动合并，D05 原范围保留 |
| 三项统计 | 地点事件为当前 tripId 的全量有效事件计数 | 里程“—／暂不可用”，素材“—／本机素材／暂未接入”，分别归 D02 与 E01～E03；读取未知与确认空数据分开 |
| 地点事件 | 当前旅程最近最多 5 条，名称、既有分类、完整日期时间、来源、确认状态均来自 SQLite | 无离开时间显示“离开时间未填写”；没有最终停留分钟、媒体照片或数量，显示“媒体暂未接入” |
| 全部事件 | 原时间线、详情、补记和编辑深链全部保留，进入时显式携带 tripId | 首屏概览不替代全部时间线，不加载全部事件和长文本 |
| 底部 | ACTIVE 暂停/结束/补记；PAUSED 继续/结束/补记；ENDED 删除/补记 | 结束仍有确认且提交旅程事务；已结束旅程不显示采集开启、恢复或暂停按钮 |

页面进入和刷新不发出启动采集命令，不自动请求定位权限或高德服务同意。创建只建立旅程，仍进入创建得到的对应 ID。首页和历史正常返回保留来源；无来源/失效详情返回真实旅程列表

### 新增只读接口

`PlaceEventRepository.overview(String tripId, {int limit = 5})` 返回 `({int total, List<PlaceEvent> recent})`

- 输入必须是显式旅程 ID；`limit` 允许 1～20，页面使用 5
- 在同一 SQLite 事务快照内校验父旅程未删除，统计 `trip_id = ? AND deleted_at IS NULL` 的全部事件，再取最近记录
- 最近记录使用 `arrived_at DESC, id DESC` 稳定排序，可以跨日期；使用现有索引，不做全部实体加载
- 最近记录只读取卡片所需字段，不查询 `memo`/`review` 长文本；这些字段在概览对象中为 null，原详情 `getById` 仍读取完整内容
- 软删除事件不计数、不展示，其他旅程事件不混入；父旅程不存在/软删除沿用 `PlaceEventTripNotFoundException`，非法上限为 `PlaceEventValidationException`，SQLite 数据库异常沿用 `PlaceEventStorageException`
- 不吞掉读取失败，不把失败转成空列表或计数 0；其他异常同样由页面捕获为失败状态

这是追加只读接口，已有创建、更新、删除、分页接口和实体契约保持原有行为

## 旅程与采集状态、异步与刷新

| 事实 | 页面显示和操作 |
| --- | --- |
| ACTIVE，未开启采集 | “进行中”与“位置未开始记录”；支持的平台可明确确认开启，手动补记始终可用 |
| 启动请求已发出，或有效服务 STARTING | “正在启动或等待首个位置”，不宣称已经采集；保留原 30 秒启动宽限，重复提交禁用 |
| 原生服务有效、会话 RECORDING | “正在记录”，同时显示已保存点数、记录段数、最后保存时间 |
| PAUSED | 数据库状态“已暂停”与“旅程已暂停”；继续/结束/补记 |
| 已开启但有效服务消失/中断 | “记录中断，请在前台确认继续”；保留“确认继续记录”和明确确认对话框 |
| 原生状态查询失败 | “采集状态无法确认，请稍后重试”，保留本地摘要和重试，不显示恢复按钮 |
| 摘要整体读取失败 | 独立错误与重试，不阻断暂停、结束或手动补记；未知数据不冒充 0 |
| ENDED | 旅程摘要和地点仍可查看/补记，删除仍需确认；无采集操作 |
| 无采集仓库/非支持平台 | 明确只支持手动记录或查看摘要；非 Android 继续旅程不会调用 `start` |

暂停、继续、结束先完成原旅程事务并立刻更新页面，再调用独立采集服务。停止或恢复桥接失败只反馈服务错误，不撤回已经提交的 PAUSED/ENDED/ACTIVE；摘要错误也不阻断旅程事务。开启成功先显示请求等待状态，失败显示“轨迹未开始”；没有把桥接请求被接受当成原生已经 RECORDING

采集卡每 5 秒只重读摘要；已有请求未完成或子页不在前台时不追加轮询。不重建整页、不重查地点概览。初次进入、事件/工具子页返回和用户重试时才重读事件，返回后的原数据未改变则保持滚动位置。概览和摘要各有请求代数，异步迟到结果不能串到另一个 tripId；销毁后不 setState。旅程重读在构建帧创建并由 FutureBuilder 同帧订阅，立即失败也不泄漏未处理异常

确认框与提交使用统一锁；开启/恢复、结束和删除不能叠加同类请求，提交期间返回和业务按钮禁用。未修改原 TrackingRepository 的 token、恢复和认领逻辑

## 正式回归与原探针

最终正式基线为 **133 项全部通过**，由原 105 项加本批 28 项组成。新增测试覆盖 7 种真实旅程/本机会话状态、创建不启动采集、服务/摘要失败重试、明确开启和恢复成功/失败、提交保护及真实 30 秒宽限、暂停/结束/继续事务已提交但桥接失败、真实补记编辑删除后的事件与总数同步、跨日/稳定排序/软删除/其他旅程隔离/有界长列表、未确认自动事件、详情返回与轮询位置、ID 切换/销毁、失效与删除回退，以及两种视口/安全区/长中文

原探针未删除、未跳过、未放宽：I02 四组 **9/9**，U1 **2/2** 最终重跑通过，SHA-256 与修改前基线一致

两处旧正式测试适配是明确的行为/布局调整：

- `place_event_app_test.dart` 原时间线操作先滚动到入口并等待实际布局，后续数据和交互断言保留
- `c07_test.dart` 原无来源详情回退由首页 `/journeys` 改为图 05 `/journey-list`，符合本批“安全返回真实旅程列表”要求；保留精确路径、删除事实和异常断言，并增加列表标题检查

旧 I02 探针依赖暂停操作的 `FilledButton`。首轮重排曾改成 OutlinedButton，造成两项原探针找不到按钮；最终实现恢复 FilledButton 并使用浅色样式，原探针一字未改

### 实际执行命令与结果

以下 Flutter 检查、测试、运行截图和构建均顺序执行，没有多个 Flutter 测试进程争用 sqlite3.dll

| 工作目录与命令 | 最终结果 | 日志 |
| --- | --- | --- |
| 根目录 `pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 退出 0；格式 41 文件、0 改动；analyze 无问题；133/133 正式测试 | [check-delivery.log](./A02-U2/logs/check-delivery.log) |
| app `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\i02-recovery-review-probes.dart ..\docs\qa\i02-lifecycle-review-probes.dart ..\docs\qa\i02-review-probes.dart ..\docs\qa\i02-start-race-review-probes.dart` | 退出 0；2+1+5+1，共 9/9 | [i02-probes-delivery.log](./A02-U2/logs/i02-probes-delivery.log) |
| app `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test ..\docs\qa\a02-u1-review-probes.dart` | 退出 0；2/2；两条返回位置均 1981.0→1981.0 | [u1-probes-delivery.log](./A02-U2/logs/u1-probes-delivery.log) |
| app `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check --show-test-device run -d flutter-tester -t test/support/a02_u2_preview.dart --no-pub` | 退出 0；直接运行页面，21 次运行取图，打印 CAPTURE_COMPLETE；随后应用正常退出 | [runtime-delivery.log](./A02-U2/logs/runtime-delivery.log) |
| 根目录 `pwsh -NoProfile -File .\scripts\app.ps1 -Action apk` | 退出 0；Flutter `build apk --debug`，assembleDebug 完成 | [android-apk.log](./A02-U2/logs/android-apk.log) |
| 根目录 `git diff --check` | 退出 0，既有 LF/CRLF 提示保留 | [diff-check.log](./A02-U2/logs/diff-check.log) |
| 根目录 `D:\yixing-tools\android-sdk\platform-tools\adb.exe devices` | 退出 0，无连接设备，没有安装/清库/手机操作 | [adb-devices.log](./A02-U2/logs/adb-devices.log) |

APK 为 `D:/yixing-app/app/build/app/outputs/flutter-apk/app-debug.apk`，大小、SHA-256 和构建验证见 [构建清单](./A02-U2/logs/build.json)。构建有已有 SDK XML 工具版本警告，没有构建错误；本批没有执行 Lint，不把此前 local.properties 的 Lint 问题标成修复

保留中间失败记录：`targeted-first/second/third.log` 为新增测试和布局调试的失败；最终表单单测 `event-loop.log` 退出 0。`check-first.log` 因 8 处花括号静态提示退出 1，修正后 `check-second.log` 发现 3 项回退/立即读取失败，最终修复。`check-final.log` 133/133 通过，但其后原 `i02-probes.log` 有 2 项按钮类型兼容失败，恢复组件后再次执行最终 check 和原探针全部通过。`runtime-first.log` 是隔离入口缺少 Sqflite 导入的编译失败，修复后运行成功；后续截图因布局迭代更新，交付以 runtime-delivery 和截图清单为准。没有通过删除测试或放宽原探针解决失败

## 实际截图与视觉范围

渲染平台：**Windows 无窗口 Flutter 引擎的 flutter-tester 运行设备**，Flutter 3.44.9 / Dart 3.12.2。不是 Windows 桌面应用壳，不是 Android/iOS 真机。本机未安装 Visual Studio，因此未编译/运行 Windows 桌面壳；无连接 Android 设备，也没有可用的设备安装场景

截图方法是普通 `flutter run` 启动生产 JourneyDetailPage 后，使用运行时 `RenderRepaintBoundary.toImage(pixelRatio: 1)` 保存 PNG，没有调用 testWidgets、golden 或静态绘制替代页面。无窗口引擎显式加载本机系统 `C:/Windows/Fonts/msyh.ttc`；字体文件未复制到工程或分发。视口分别为 390×844／1.0、360×844／1.3，DPR 1，顶部安全区 24、底部 34

全部使用隔离 SQLite `:memory:`，固定测试时钟为 2026-09-30 02:00 UTC，按 Asia/Shanghai 显示；默认旅程开始于前一天 10:00。名称均含“测试数据”。默认 8 个真实写入该隔离库的事件，概览只取最近 5 个；空场景 0。已采集样例仅写入 1 个合成点和 1 个合成段，无真实用户照片、位置或轨迹

**原生 running/STARTING/RECORDING/错误状态为隔离预览注入，服务没有启动**。截图证明页面渲染和状态呈现，不证明 Android 连续采集、自动地点识别或设备可靠性

目标/实际等比例对照见 [comparison-03.html](./A02-U2/comparison-03.html)。该 HTML 只并列展示原设计与运行截图，通过显示视口裁去目标外框和编号，不修改或拼绘实际图片

| 图 03 目标 | 实际首屏 390／1.0 | 同页事件区 390／1.0 |
| --- | --- | --- |
| ![图03目标](../../UI设计图/03_记录中.png) | ![实际记录首屏](./A02-U2/screenshots/recording-390-1.0.png) | ![实际事件区](./A02-U2/screenshots/recording-events-390-1.0.png) |

| 长中文首屏 360／1.3 | 长中文滚动到底 360／1.3 |
| --- | --- |
| ![长中文首屏](./A02-U2/screenshots/long-360-1.3.png) | ![长中文底部](./A02-U2/screenshots/long-bottom-360-1.3.png) |

[全部截图与尺寸/哈希清单](./A02-U2/logs/screenshots.json)记录最终 21 张 PNG。状态证据：

| 场景 | 截图 |
| --- | --- |
| ACTIVE 未采集、有事件 | [manual-390-1.0](./A02-U2/screenshots/manual-390-1.0.png) |
| STARTING 等待位置 | [starting-390-1.0](./A02-U2/screenshots/starting-390-1.0.png) |
| RECORDING 展示 | [recording 首屏](./A02-U2/screenshots/recording-390-1.0.png)、[事件区](./A02-U2/screenshots/recording-events-390-1.0.png)、[底部](./A02-U2/screenshots/recording-bottom-390-1.0.png) |
| PAUSED | [paused 首屏](./A02-U2/screenshots/paused-390-1.0.png)、[底部](./A02-U2/screenshots/paused-bottom-390-1.0.png) |
| 服务消失、中断 | [interrupted-390-1.0](./A02-U2/screenshots/interrupted-390-1.0.png) |
| 服务状态无法确认 | [status-error-390-1.0](./A02-U2/screenshots/status-error-390-1.0.png) |
| 摘要失败 | [summary-error-390-1.0](./A02-U2/screenshots/summary-error-390-1.0.png) |
| 无事件 | [empty 首屏](./A02-U2/screenshots/empty-390-1.0.png)、[底部](./A02-U2/screenshots/empty-bottom-390-1.0.png) |
| 地点查询失败 | [event-error 首屏](./A02-U2/screenshots/event-error-390-1.0.png)、[底部](./A02-U2/screenshots/event-error-bottom-390-1.0.png) |
| ENDED 与删除入口 | [ended 首屏](./A02-U2/screenshots/ended-390-1.0.png)、[底部](./A02-U2/screenshots/ended-bottom-390-1.0.png) |
| 非支持平台 | [unsupported-390-1.0](./A02-U2/screenshots/unsupported-390-1.0.png) |
| 390 长中文 | [首屏](./A02-U2/screenshots/long-390-1.0.png)、[底部](./A02-U2/screenshots/long-bottom-390-1.0.png) |
| 360 长中文、1.3 缩放 | [首屏](./A02-U2/screenshots/long-360-1.3.png)、[底部](./A02-U2/screenshots/long-bottom-360-1.3.png) |

### 实现方视觉检查与主要差异

青绿色主色、浅灰底、白色圆角卡片、深色标题、三项统计、事件卡和固定红色结束/青绿色补记沿用现有主题。实际首轮截图发现上方说明过高、窄屏补记换行，已减少重复标题并加宽补记按钮，最终 360／1.3 的底部三个操作可读，最后一张卡片可完整滚动到操作栏上方。文字不截断，长中文增加正常滚动高度；安全区由 Scaffold 和 bottomNavigationBar 的 SafeArea 处理，正文不在操作栏下面绘制

与目标的差异明确保留：地图为中性占位；地点识别、停留进度、自动事件提示和自动合并文案没有实现；素材缩略图/数量没有实现；里程未知。为了准确区分旅程与采集状态，增加标题/时间和独立状态卡，普通 390 首屏显示到统计区，事件通过滚动展示；没有压缩文字或伪造数字填满目标。事件卡使用完整日期、离开状态、来源和确认状态，采用比目标更高的可读卡片，不使用示例照片

这些差异属于首批允许降级与待集成范围，最终图 03 设计一致性仍需主 agent 独立复审，并在 D/E 能力就绪后继续验收

## 平台结果、开源复用与交接

| 维度 | 本批结果 |
| --- | --- |
| Windows 自动化 | 最终格式/analyze/133 正式测试及原 11 项探针通过；真实内存 SQLite、合成桥接范围 |
| Windows 实际 Flutter 运行 | 21 张运行取图已生成并检查代表性状态、小屏和底部；无窗口引擎，不冒认桌面壳或手机 |
| 本次 Android 构建 | debug APK 成功，未安装；包名/签名/Key/构建配置沿用既有配置 |
| Android 设备操作 | 未验证：adb 无设备；没有覆盖或清空正式数据、没有执行权限/手势/服务生命周期/进程退出恢复 |
| iOS/macOS | 本批没有构建、签名、安装或运行；不借用旧 B01 结论 |
| I05 连续采集 | 本批未执行整体外出/锁屏/耗电验收，状态仍待真机 |

实施前检索 GitHub 并评估官方 Flutter 与 go_router，采用已有 `Scaffold`、`SafeArea`、`Card`、按钮、`ScrollController`、异步组件和路由，不新增 UI/状态管理/地图依赖，不提取第三方源码。Flutter SDK 3.44.9、go_router 18.0.1、sqflite 2.4.4 与现有 dev SQLite FFI 2.4.3 按工程已锁版本使用；来源分别为 [Flutter 官方仓库](https://github.com/flutter/flutter)、[官方 go_router](https://github.com/flutter/packages/tree/main/packages/go_router)、[sqflite 原项目](https://github.com/tekartik/sqflite)，均沿用已有 BSD-3-Clause 许可声明

官方元数据核对 Flutter 和 packages 仓库均未归档，2026-09-30 仍有 push，社区使用/issue 与官方示例可核对，见 [开源核对](./A02-U2/logs/open-source-check.json)。功能与现有 Material/go_router 架构匹配，许可证允许使用及修改分发并要求保留版权/许可与免责，不借作者名义背书。没有新增依赖树或下载复用实现。基本安全审查确认新增生产代码只经现有仓库/路由读取或明确操作，没有新增网络、反序列化、文件访问或权限触发；预览仅在本地读取系统字体并向明确 QA 目录保存 PNG，使用隔离库。没有执行全仓漏洞扫描，不能据此宣称现有全部依赖无漏洞

计划顶部总览、A02-U2 编号行与 tracks 摘要已同步为首批局部待验收。下一步由主 agent 独立复审本批业务/视觉和文档证据；图 03 真实旅程地图与地点识别交 D03～D06，里程 D02，媒体 E01～E03，Android 服务和连续记录 I02/I05 分别补设备证据。U1、I02 已有局部独立复审成果与历史记录保留

未 reset、clean、stash，未提交或推送，未修改规划文档忽略或上传约定
