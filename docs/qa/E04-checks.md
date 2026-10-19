# E04 独立历史页、封面、搜索与筛选自检

日期：2026-10-14（客户端时间，UTC-8）。状态：**E04 待验收，待主 Agent 独立复审**。本批实现与 Windows 自动化/实际页面自检已完成；**新 Android 隔离 APK 安装成功，但启动未取得有效前台页面，启动失败根因未定位，不能记作设备功能通过**。未提交、未推送

收尾核对：2026-10-15。沿用上述已落盘的测试、截图、构建及启动结果，补充固定源码、历史产物、文档与交接审计；不把中断后的收尾核对记成重新执行默认测试或设备交互

本报告是实现 Agent 自检。E01/E02/E03 原本地独立复审通过范围保留，E03 两项 P2 的本地关闭结论不扩大；E02 历史稳定性观察保留。A09 整体、E 阶段、整张图、A02、I03、D06、真机及 iOS 不因本批关闭

## 已实现行为与使用方式

- 首页“全部”和旅程 Tab 仍进入 `/journey-list`，底部保留首页／旅程／我的。旧路由与 `select=1` 选择旅程模式保留；选择模式提供完整分页和搜索，收起普通历史页的大型统计/筛选区
- 新历史查询覆盖全部未删除旅程，包括 ACTIVE、PAUSED、ENDED 与旧未结束冲突记录；使用 `started_at DESC, id ASC` 游标分页，每页 30，额外一条判断是否还有数据。不存在“先取最近 50 条再在 Dart 搜索”的流程，原 listEnded 接口保留给首页/旧解析使用
- 输入旅程名称、手动城市标签或有效地点名称进行本地字面包含搜索；trim 后空白视为无搜索条件，内部空格保留，`%`、`_`、反斜杠和引号按字面匹配。SQLite 默认 ASCII 大小写折叠保留，不提供拼音、同义词、全文分词或联网查询
- 时间可选近一周、本月、今年及自定日期，并与城市、关键词组合。**按各旅程时区的 started_at 开始日期**筛选，结束日整日包含，下一日零点为右开端；未结束旅程同样按开始日期匹配。支持 Asia/Shanghai、UTC，其他时区明确按 UTC 回退，与卡片日期一致
- 近一周为各旅程时区的今天及此前 6 个日历日，本月/今年从各自月初/年初到今天。一次重读固定参考时间，后续分页跨午夜仍用同一条件；刷新或主动改条件才重新固定参考时间。SQL 先按时区条件过滤再分页，不对 started_at 做日期函数后全库回传
- 历史卡片和旅记提供“标注城市／修改城市”。手动输入一个旅程级城市标签，可清除；旧旅程保持未标注，独立“未标注城市”筛选可找回。选项只来自有效旅程已保存标签；不从标题猜城市、不预置热门城市、不申请定位或反查。最后一个相关旅程退出条件后，仍保留原条件并显示无结果，清空后可继续浏览
- 统计条为匹配条件的真实旅程、地点事件和不同城市标签计数。卡片通过 SQL 投影获得有效地点、餐厅、景点及素材记录计数，不以当前页条数估算全量，不逐卡片发起数据库调用，不扫描磁盘计算数量。文件缺失仍可能保留素材记录，文件可读性由显示/选择时另行反馈
- 历史卡片和旅记有“选择／更换封面”，选择页可以清除。只选本旅程有效事件下已保存的 IMAGE；照片候选按稳定媒体 ID 分页，不从图库临时路径新建封面，不初始化视频播放器。新选择在保存前复用缓存校验原图可读；仅剩缓存且原图缺失时拒绝覆盖已有封面
- 没有主动选择时为中性无封面；关联素材/事件/旅程软删除、文件缺失或读取失败时安全回退。读取不清除关联、不按排序自动换图；有效派生缓存可在原图缺失时继续显示并明确提示。用户主动更换/清除才改变选择，原照片文件不删除
- 首页最近卡片、历史卡片、旅记共用同一投影与 JourneyCover/PhotoThumbnail。修改返回后重读真实库；照片/封面需求离开或销毁时沿用 E02 的释放机制，保存校验需求也会在销毁时释放
- 卡片旅记/轨迹始终使用同一明确 tripId。返回重读已加载页数并恢复合理偏移，短列表夹紧至有效范围；条件、刷新、分页使用代次保护，旧响应和旧偏移恢复不能覆盖新条件/选择。D06 继续显示“轨迹回看尚未接入”，未补造路线、里程、地图或天气

## 城市确认与共享迁移

最初 A09 和 v1 契约没有城市字段。按用户要求先提交 [具体提案](./E04/city-contract-proposal.md)，首次主 Agent 审阅因用量限制中断。用户明确要求继续由主 Agent 确认；主 Agent “E03审查”于确认回合 `01a13e4c-50ce-74d2-95d7-9876a59637b1` 批准手动单城市标签，并修正时间为各旅程时区。确认记录已写入提案顶部与 [数据契约](../contracts/app-api-v1.md)

- **v6**：保留已经运行的独立增量，新增 trip_cover、media `(id, trip_id)` 唯一索引与复合外键、有效历史/事件查询索引。写封面事务复核旅程、事件、类型与归属；没有原数据回填
- **v7**：单独追加 `trip.city_name TEXT NULL` 和有效旅程城市/时间索引，不静默改写 v6。标签 trim、空白转 NULL、最多 40 个用户可见字符，拒绝控制字符，保留内部空格，不合并“杭州/杭州市”。用户实际更改时才更新 trip.updated_at，保留开始/结束/更新时间的回拨保护，相同值幂等
- 原生 TrackingStore 已核对并扩展门禁为 v4～v7，采集表及事务未改。v5 直升、v6→v7、新建库、全部旧列值、封面关联、外键完整性均在 Windows 真实 SQLite 测试；**新原生门禁及迁移尚未取得有效 Android 页面运行证据**
- 旅程、事件、轨迹、会话、记录段、媒体、排序、更新时间、删除标记和同步字段在迁移中原样保留。物理删除以后需由 E05/G 处理封面引用，不在本批实现磁盘清理或级联删除

## 修改文件

| 范围 | 文件与职责 |
| --- | --- |
| 历史读模型 | `app/lib/features/journeys/data/trip_history_repository.dart`、`domain/trip_history.dart`：条件、游标、真实统计、按页封面投影和候选 |
| 既有业务增量 | `trip_repository.dart`、`domain/trip.dart`：增加 history 入口、可空 cityName 和手动标签事务，生命周期原逻辑保留 |
| 页面 | `journey_list_page.dart`、`journey_card.dart`、`journeys_page.dart`、`place_timeline_page.dart`：历史交互、真实统计、跨页封面和城市入口 |
| 共用表现 | `journey_cover.dart`、`cover_selection_page.dart`、`trip_city_editor.dart`：中性回退、候选与保存、共用手动标签对话框 |
| 共享接入 | `app/lib/app.dart` 注入现有缩略图缓存；`app_database.dart` 追加 v6/v7；`TrackingStore.kt` 门禁 v4～v7 |
| 正式新增测试 | `e04_history_repository_test.dart` 13 项、`e04_history_page_test.dart` 11 项，共 24 项 |
| 必要旧测试适配 | `database_test.dart`、`e03_media_test.dart`：目标版本改为 v7，构造真实旧库时去除新结构，原旧数据/视频元数据断言保留；`a02_u1_test.dart`、`c07_test.dart`、`e02_page_test.dart`、`e02_fix_test.dart`：定位纵向列表、滚入视口/等待布局、更新已取消 50 条限制的旧文案，原状态/数据/位置断言保留 |
| 夹具与证据 | 两个 `app/test/support/e04_*_preview.dart` 仅用于隔离截图/测试包；本目录脚本、日志与截图；来源许可、契约、技术栈、计划和交接同步 |

E01 正式测试和所有媒体导入/恢复/播放器生产文件未改。旧独立探针原文件未改；临时副本已移除。完整源码与差异以 [源码清单](./E04/delivery-source-manifest.json)、[范围审计](./E04/scope-audit.json) 为准，不能用当前 Git 相对旧 HEAD 的大差异冒充本批范围

## 实际验证结果

工作目录 `D:\yixing-app`，Flutter 3.44.9 / Dart 3.12.2。完整失败索引见 [process-failures.md](./E04/process-failures.md)

| 命令/范围 | 实际结果 |
| --- | --- |
| 开工 `pwsh -NoProfile -File scripts/app.ps1 -Action check` | [377/377，退出 0](./E04/baseline-check.log) |
| 首次最终默认同命令 | [395 通过/6 失败，退出 1](./E04/default-check-first.log)，完整保留 |
| C07/E02/E01 故障组 `flutter test --concurrency=1 --reporter expanded test/c07_test.dart test/e02_fix_test.dart test/e01_page_test.dart` | [40/40，退出 0](./E04/default-failures-rerun.log)，E01 未改 |
| 第二次默认同命令，单独运行 | **[401/401，退出 0](./E04/default-check-second.log)**；格式与 analyze 通过，含新增 24 项 |
| E04/SQLite/迁移/E03/E02 定向组 | [99 通过/1 失败](./E04/v7-targeted.log)；原 E02 长分页在收紧头部布局后 [1/1 原断言复跑通过](./E04/e02-layout-rerun.log)，也包含在默认第二次通过 |
| 最终 E03 最新原探针 `run-probes.ps1 -Group latest -Run final` | **[4/4，退出 0](./E04/final/latest-probes.log)** |
| 最终 E03 首轮原探针 `-Group review -Run final` | **[5/5，退出 0](./E04/final/review-probes.log)** |
| 最终历史原探针 `-Group original -Run final` | **[11 通过/2 失败，退出 1](./E04/final/original-probes.log)**；U1 任意 Scrollable 选择器匹配到搜索框和主列表，尚未走到位置断言；原源文件字节不改复制 |
| 同组只适配纵向列表 `-Group adapted -Run final` | **[13/13，退出 0](./E04/final/adapted-probes.log)**；[适配源码](./E04/adapted-u1-probes.dart) 仅增加说明与收紧选择器，慢查询注入、返回与位置断言保留 |
| 最终格式/分析 | [格式](./E04/format-delivery-check.log)、[analyze](./E04/analyze-delivery.log) 均退出 0；截图夹具最终时间调整后另有 [格式检查](./E04/format-evidence.log) 与实际编译/运行 |
| 10 月 15 日收尾格式/分析/差异检查 | [102 文件格式无改动](./E04/closeout-format.log)、[analyze 无问题](./E04/closeout-analyze.log)、[git diff --check](./E04/diff-check.log) 均退出 0；未重跑默认全量，HEAD/分支保持，临时探针无遗留 |
| 正式 APK `pwsh -NoProfile -File scripts/app.ps1 -Action apk` | [退出 0](./E04/apk.log)，有 SDK XML 工具版本提示，未升级工具链 |
| 隔离 APK `pwsh -NoProfile -File docs/qa/E04/build-android-qa.ps1` | [退出 0](./E04/qa-apk.log)，来自完整当前工作区，包名独立，未复制本机密钥 |

24 项新增正式回归覆盖超过 50 条与第 83 条匹配、同时间分页不重不漏、名称/城市/地点搜索与特殊字符、删除父对象/事件排除、真实城市/未标注/组合筛选、上海/UTC/未知时区及跨月跨年日界、跨时区相对日期、手动标签校验与回拨、5 类迟到响应、分页失败重试与已加载范围、封面归属/持久化/排序/失效/清除/跨页一致、缓存原图缺失拒绝保存、v5 直升及 v6→v7 数据/外键/结构一致

默认首次 6 个失败中，4 个是 E04 接入后旧文案/交互定位适配；另外两个为未改 E01 的异步保存计数与 pumpAndSettle。后续串行和默认通过不证明历史稳定性已解决。原 E02 289/2、E03 376/1 等观察继续保留，未放宽原媒体断言

## 实际页面与截图

最终集合：[Windows 实际 Flutter 页面](./E04/windows-v7-evidence/evidence.json)，**52 张**；原始图位于 `docs/qa/E04/windows-v7-evidence/`，SHA-256/尺寸见 [截图清单](./E04/screenshot-manifest.json)。Windows `flutter-tester` 真实引擎，运行正式 YixingApp 路由和真实文件 SQLite，DPR 1；本机 Microsoft YaHei 以 Roboto 注册，未复制分发字体。视口为 **390×844 / 1.0** 与 **360×800 / 1.3**，有测试标记与安全区

67 段旅程、4 个地点及全部自制照片均为隔离样例；当前月份旅程的事件时间在其起止范围内。城市杭州/上海/成都仅为手动设置的测试标签，未放入正式入口。读取/分页失败通过下一次真实 SQLite 查询的故障注入得到，非空页面替身；像素相关场景必须实际解码像素就绪。没有用设计稿照片或真实用户数据

覆盖有/无数据、初始加载、名称/地点/城市搜索、无结果、未标注城市、时间+城市+关键词组合及结果卡片、城市编辑、分页与失败重试、读取错误重试、封面选择/更换/关联失效/文件缺失、首页/旅记同封面及返回刷新。最终截图返回两组偏移与范围均保持；具体数值以 evidence.json 的 returns 为准。早期首轮、过渡帧及旧时间口径图均保留，不计入最终 52 张

## Android 产物、安装与启动边界

固定目录：`.runtime/e04-delivery-20261014`。构建/工作副本与固定产物的大小和完整哈希见 [APK 清单](./E04/delivery-apks.json)

| 产物 | 字节数 | SHA-256 |
| --- | ---: | --- |
| `yixing-e04-debug.apk`（正式 debug，未安装） | 270172375 | `665aeddeb143445160f62155662077a68261b73bb9260baccafaa542fdac911f` |
| `yixing-e04-qa-debug.apk`（隔离 debug） | 238572155 | `ddfae0c7f3d4c51a70fb39de265c61d5510fdc9f4d77bdbffe116d0aaf45bc20` |

设备为 emulator-5554，Android 15 / API 35，1080×2400、density 420（DPR 2.625）、字体缩放 1.0；[原参数](./E04/android/device-before.json) 记录旋转 0、自动旋转 1，本批不更改。仅操作新 `com.yixing.app.e04qa`，此前不存在该包；[安装日志](./E04/android/install.log) 成功。初始已安装 base.apk 提取后的 SHA 与固定隔离 APK 一致，实际安装证据为 [.runtime 备份清单](../../.runtime/e04-device-installed-20261014/backup.json)，数据包可恢复

[设备前后审计](./E04/android/device-audit.json) 确认安装包哈希一致、两份 2560 字节数据归档逐字节一致，尚无 `yixing.db`；三条进程退出记录均为初始化超时。结束时仅 E04 隔离包已停止，字体缩放 1.0、方向 0、自动旋转 1 与原值一致。没有以空数据归档冒充新数据库迁移或功能已运行

**设备功能未通过/未验证：**首次启动退出记录为 `INITIALIZATION FAILURE / start timeout`；后续重试未取得前台测试页，`am start -W` 返回 ok/UNKNOWN 不能作为 Flutter 页面已运行的证据。脚本检查前台包名并拒绝捕获 Launcher/其他应用，没有生成可计入验收的 Android 页面截图。启动日志与退出记录保留在 `docs/qa/E04/android/`，原因未定位；不根据缺少 Dart 错误日志擅自认定与 APK 或应用无关

本轮没有在新包中完成城市输入、系统键盘、封面选择/清除/缺失、跨页返回、持久重开或原生采集门禁运行验证。未操作正式包、E01～E03 旧隔离包数据，未清库、重置或重启共享模拟器。真实手机、Android 24～26、iOS/macOS 构建与设备、release/签名、完整 Lint、权限撤销/进程恢复/低内存及长列表手机性能均不计通过

## 保全、限制与主 Agent 复审重点

开工完整相关基线位于 `.runtime/e04-baseline-20261014`，1745 项文件哈希、相关文件副本、Git 状态/差异、旧 APK 哈希与当时工作 APK 副本均保留；首次脚本仅末尾中文输出编码失败，清单已成功落盘。没有 reset、clean、从旧 HEAD 建缺少未提交功能的环境、提交或推送，忽略规则与上传范围未改

首次清单审计因 Windows 路径分隔符识别错误退出 1，把预期已重建的工作 APK 误当历史 APK，见 [原失败日志](./E04/delivery-audit.log)。仅修正核对脚本；初始 229 文件快照与原清单保留为 `source-initial-229`/初始清单，当前源码另行固定。最终源码、工作/固定 APK、旧产物及截图核对结果见 [范围审计](./E04/scope-audit.json) 与 [最终审计日志](./E04/delivery-audit-final.log)，完整证据索引见 [artifact-index.json](./E04/artifact-index.json)

已复用现有 Flutter/material、sqflite、go_router、E02 缩略图与现有媒体模型；未新增依赖，GitHub/官方来源、许可证、维护、兼容和基本安全评估见 [open-source.md](../open-source.md)。没有完整供应链、全部传递依赖或真机性能审计的结论

查询统计为读取时快照；分页期间外部新增/修改可能需要刷新后完整合并，返回会重读已经加载的范围。关键词包含搜索在 SQLite 中执行，不代表已引入 FTS 索引或验证百万级数据。支持时区仍限上海/UTC，其他 IANA 时区仅明确 UTC 回退；单城市为手动旅程标签，不是地点级行政区/全部途经城市

主 Agent 应优先独立复审：

1. Android 隔离包启动失败的独立复现、退出原因及平台条件，取得新包有效页面证据后再判断设备范围
2. v6/v7 增量链、原生 v4～v7 门禁、旧数据列值/封面关联和复合外键，未知时区与 UTC/上海日界和相对日期范围
3. 全量 SQL 搜索/计数、同时间游标、城市真实来源/未标注、快速条件/刷新/分页竞争、已加载范围与滚动恢复
4. 封面保存的旅程/事件/类型归属、失效回退而不改写用户选择、文件/缓存读取失败与需求释放，首页/列表/旅记刷新
5. 旧正式测试适配是否保留原验收语义、原样探针失败与适配通过的区分，E01/E02 稳定性观察继续保留

规划、阶段总览、E04 行、tracks 与交接按本报告同步为 **E04 待验收，待主 Agent 独立复审；Android 新隔离包启动未通过/待查，平台范围不关闭**。只有对应主 Agent 独立复审后才能修改验收状态
