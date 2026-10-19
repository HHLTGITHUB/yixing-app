> 最新独立复审（2026-10-14）：**P2-2 追加修复通过并关闭；P2-1 本地关闭保留，E03 本地功能范围复审通过**。主 agent 默认一次 377/377、最新 4/4、原审查 5/5、历史 13/13 通过。新 APK 未安装，真机/iOS 等边界及 E02 稳定性观察保留，见 [最新独立复审](./E03-journal-review.md)。以下历史正文与失败记录保留，不作为当前未关闭状态

> 最新 E03 日志保护追加修复交付（2026-10-14）：**E03 待验收，P2-1 本地关闭范围保留，P2-2 追加修复待主 agent 独立复审**。恢复失败改为读取并核对同一操作/目标的最新日志，清理未确认或日志不可读时保留现场。新增正式 9 项、定向 68/68、最新探针 4/4、原审查 5/5、历史 13/13；默认首次 376 通过/1 个 E02 超时，单项复跑通过，再次默认 377/377，原稳定性观察保留。新正式/隔离 debug APK 已重建，未安装；旧设备仅只读核对，真机/iOS 和中途暂停等边界不变。历史报告/探针/产物保留，未提交、未推送，见 [追加修复自检](./E03-journal-fix-checks.md)

以下保留原复审与历史交付，当前状态以顶部最新交付及后续独立复审为准

> 最新独立复审（2026-10-14）：**P2-1 本地关闭，P2-2 同类日志保护遗漏未关闭，E03 仍待修复**。正式 368/368、原审查 5/5、历史探针 13/13 通过；新增恢复探针 2 通过/2 失败。详见 [修复独立复审](./E03-fix-review.md)。以下历史正文保留，不能据旧状态判断当前验收结果

> 最新修复交付（2026-10-13）：**E03 待验收，待主 agent 独立复审**。两项 P2 修复自检交付，默认 368/368、原审查探针 5/5、历史探针 13/13；新 APK、原生播放/退出重开、媒体行与文件哈希已核对，见 [E03 修复自检](./E03-fix-checks.md)。原未通过报告、探针和旧产物保留，两项 P2 尚待独立复审关闭；本轮中途暂停新证据、真机/iOS 等边界保留

> 最新主 agent 独立复审（2026-10-13）：**E03 待修复，独立复审未通过（2 项 P2）**。默认 353/353、原探针 13/13 独立重跑通过；新增探针 2 通过/3 失败，确认平台创建失败卡住播放队列及启动恢复提前清除原日志。详见 [E03 独立复审](./E03-review.md)。以下保留原实现交付与自检，不作为当前验收通过结论

# E03 短视频导入、封面与播放实现自检

日期：2026-10-12。状态：**E03 待验收，待主 agent 独立复审**。本报告是实现与自检交付，不是独立验收通过结论。E01/E02 原本地复审范围保留；E 阶段整体、整张图 03/04/06、A02、I03、iOS 与双端平台验收均未关闭。未提交、未推送

## 目标、现状与工作区保护

本批完成主动单段短视频选择、持久导入、真实元数据、可重建封面、播放页及地点详情/旅记时间轴/记录页接入。没有扩展旅程封面管理、历史搜索筛选、全局删除回收、拍摄、剪辑、压缩转码、上传、同步、分享或地图/采集状态

实际分支为 `codex/b02-ios-testflight`，HEAD 为 `26a39921539ce9571fe49dcd11b22ee92a52ac3b`，与交接一致。读取了开发计划、路线图、大纲、conductor 状态/技术栈、E01 最新复审、E02 旋转与历史复审、交接/开源说明及三张设计图。开工时保存既有相关源码、正式测试、QA 文档、规划、工作区 diff/status、APK 清单与正式 APK 基线，位于 `.runtime/e03-baseline-20261012`，脚本见 [save-baseline.ps1](./E03/save-baseline.ps1)。旧 E02 一份仍在写入的模拟器日志不能加锁读取，改为保存源码/测试/QA 文档基线，原日志未覆盖；没有 reset、restore、clean、stash、清库或改忽略规则

基线根目录默认 check **291/291，退出 0**，见 [baseline-check.log](./E03/logs/baseline-check.log)。E02 历史默认并行的解码顺序互换与 pumpAndSettle 不稳定仍保留为历史观察，本次不能据自身通过声称已修复它们

## 方案与依赖决策

选择复用 image_picker 1.2.0 的图库单段视频选择与 Android lost-data API，官方 video_player 文件播放器负责真实播放；元数据/封面由最小系统桥接负责。没有将图片导入整体改成泛化框架。ImageMedia、EventImageSummary、listImages/reorderImages 与既有图片缩略图队列保持图片语义

GitHub 与官方 package 检索、维护/来源/许可/平台/原生依赖评估见 [open-source.md](../open-source.md#e03-视频依赖与原生能力评估2026-10-12)。固定 video_player 2.10.1、Android 2.12.2、AVFoundation 2.12.1，锁定平台接口 6.9.0/Web 2.4.0/html 0.15.7/csslib 1.0.2；共新增 7 个 Pub 包，既有锁定包未升级。Media3 1.9.2 的完整 Apache-2.0 许可进入关于页，来源与哈希见 [dependency-licenses.json](./E03/logs/dependency-licenses.json)。OSV 定向查询未返回条目，仍不代表完整原生传递依赖审计或未知漏洞已排除

工程初值集中在 VideoImportLimits：**60 秒、100 MiB、最长边 1920、2073600 像素、MP4/MOV 容器的 H.264 视频，AAC 或无音轨**。这不是用户已确认的最终产品限制。原生桥接同样设置了安全解码像素上界，测试配置可下调 Dart 限制；提高上限需要同步复核原生解码资源。源码原样复制，不压缩、不转码；不支持/损坏/超限时拒绝且不修改源素材。不是仅检查扩展名：读取容器头，再读取本平台真实轨道、时长、编码、尺寸/旋转及实际可解码画面

### 导入、提交与恢复

1. 用户在地点详情点击“添加视频”，仅打开单段图库选择；进入页面和启动恢复都不主动打开选择器，不扫描相册
2. 写独立 `.video-import` 原子日志，保存 UUID、原 tripId/eventId、选择源路径，复制前补充原始大小与唯一目的路径。图片继续使用 `.image-import`；两服务共享系统选择器锁。恢复没有视频日志时不消费图片 lost-data，视频有日志时先处理原目标；有效图片待恢复操作阻止视频抢占。已提交/明确失效的图片日志先结算，不让旧成功日志阻塞视频
3. 先校验源素材，按 **64 KiB** 顺序读取、独占创建副本并刷盘。完成后重新检查副本大小、平台媒体信息和完整块级内容一致性，才进入 media 事务。全视频不装入 Dart 内存
4. 事务中再次验证旅程/事件归属及父软删除状态，按稳定操作 ID 幂等提交。重复点击/跨页面并发不能重复选择或串事件；页面销毁不改变原目标。时长/大小/方向与编码来自实际读取，captured_at 仍为 NULL，不使用导入时间伪造拍摄时间
5. 完整且符合原始大小的副本可在源缓存已丢失时恢复；部分/坏副本回退完整源，只在确认为本操作且未被任何媒体记录引用时替换。写库/复制失败保留可重试日志；引用查询或清理不能确认完成时同时保留副本和日志。已有引用文件（含软删除记录）不清理，失效旧目标清理尚未完成时不覆盖旧日志去打开新选择器

恢复未做全目录扫描或全局清理。临时日志 `.tmp`、本次独占创建的失败副本、封面 `.tmp` 均只在安全可识别范围处理；已有原素材不因播放/封面失败被删除。数据库不可用或无法确认引用时选择保留并报告重试，不冒险回收

### 封面与播放

视频封面取自该视频真实画面，最长边 **384**，独立可重建缓存，不写原媒体记录。只对实际构建的可见/附近 Sliver 组件登记需求，单条队列生成，共享需求计数，离屏/路由覆盖/销毁释放需求，未开始且无人需要的任务取消；缓存 IO 后再次确认需求才开始原生解码。缺失/损坏缓存校验后重建，生成失败单独显示“封面暂不可用”与重试，仍可打开已保存视频。没有在网格或整个时间轴初始化播放器，也没有自动播放

播放按 tripId/eventId/mediaId 重新查询并验证记录，再打开持久文件。默认暂停，提供播放/暂停、拖动进度和末尾重播。文件丢失、平台不支持、初始化失败/超时有明确状态；Windows 不提供真实后端，显示降级。播放器所有权串行，先释放上一实例才创建下一实例；路由覆盖、切换媒体、后台、离开/销毁暂停并释放，前台返回重建到原位置且保持暂停。迟到结果用代次/需求检查阻止更新销毁页。平台释放抛错时保留占用并阻止新实例，重复 release 也不能把控制器内部的 disposed 标记当成平台已释放；提示重新启动应用

## 数据与共享影响

- SQLite **v4→v5**，只增量追加 `duration_ms/video_width/video_height/video_rotation/video_codec` 可空列和有效媒体查询索引。旧照片和旧 VIDEO 未伪造元数据，旧 VIDEO 无字段时展示未知时长
- v4 文件库升级测试比较照片 ID/路径/排序/更新时间，以及旅程、事件、轨迹、会话和记录段原数据、外键。原 v1/v2/v3 夹具还覆盖早期媒体表缺失或少列：补建/补缺失通用列，不重建清空原数据，不覆盖旧字段。旧 updated_at 缺列时新增默认 0，表示未知旧快照，不伪造当前时间
- 原生 TrackingStore 接受兼容的 v4/v5；轨迹表、token、事务和采集逻辑未改。原数据库测试仅将四处当前目标版本断言从 4 改为 5；原断言/数据保留，其他 E01/E02/U1/旋转测试及原探针不改
- 图片和视频各自按 `sort_order,id` 查询，视频追加仅取 VIDEO 的最大值；照片排序只更新 IMAGE，允许两类型 sort_order 重叠。本批不做混合拖拽排序，照片顺序不因新增/重排视频受污染
- 新增 listVideos/findVideoOperation/commitVideo/videoSummaries/tripCounts，不改变图片查询契约。时间轴每页只读每事件一段视频摘要及真实计数，保留按天/分页/主动日期和返回偏移契约；记录页统计全旅程有效父对象的有效媒体行，不用最近五条或页数估算，也不逐文件扫描磁盘。缺失原件保持记录并在封面/播放页提示，不将统计错误写成 0
- iOS 原生桥接使用 AVFoundation/CoreMedia，照片用途说明补到照片/视频；Android 仅新增媒体桥接与兼容版本检查，不新增相机/麦克风或存储大范围权限。授权/隐私说明同步视频本机能力，不改变 U3 系统权限状态、采集/地图业务同意或云状态

## 实际命令、结果与失败保留

| 执行范围 | 命令与实际结果 | 日志 |
| --- | --- | --- |
| 开工基线 | 根 `pwsh -NoProfile -File .\scripts\app.ps1 -Action check`，**291/291，0** | [基线](./E03/logs/baseline-check.log) |
| 最终默认检查 | 同一根目录 check，格式/分析通过，**353/353，0**（原 291 + E03 62） | [最终检查](./E03/logs/final-check-verified.log)、[退出码](./E03/logs/final-check-verified.exit.txt) |
| E03 定向 | app `flutter.bat --no-version-check test --concurrency=1 --reporter expanded test/e03_media_test.dart test/e03_playback_test.dart test/e03_release_failure_test.dart test/e03_init_release_failure_test.dart test/e03_page_test.dart`，**62/62，0** | [定向](./E03/logs/e03-final-targeted.log) |
| 原探针 | 根 `pwsh -NoProfile -File docs/qa/E03/run-regression-probes.ps1`，原 E01 4/4、E02 4/4、兼容 U1 2/2、原旋转 3/3，**13/13，0** | [原探针](./E03/logs/original-probes.log)、[原样哈希](./E03/logs/original-probe-hashes.json) |
| Android 正式包 | 根 `pwsh -NoProfile -File scripts/app.ps1 -Action apk`，debug APK **0** | [最终构建](./E03/logs/apk-final.log) |
| Android 隔离包 | 根 `pwsh -NoProfile -File docs/qa/E03/build-android-qa.ps1`，完整当前工作区复制，独立包与入口，**0** | [隔离构建](./E03/logs/qa-apk-final.log) |
| Windows 实际渲染 | app `flutter.bat --no-version-check run -d flutter-tester -t test/support/e03_preview.dart --dart-define=E03_CAPTURE_DIR=D:/yixing-app/docs/qa/E03/windows-final`，**17 张，0** | [运行](./E03/logs/windows-render-final.log)、[场景信息](./E03/windows-final/evidence.json) |
| 原旋转/排序回归 | 默认正式检查保留 E02 7 项旋转及原媒体/页面测试，原旋转探针仍原样 | 上述正式/探针日志 |

新增正式测试为 44 项导入/恢复/数据库、14 项播放与封面、2 项页面目标/主动选择、2 项原生释放失败占用保护。重点覆盖取消/拒绝/损坏/编码/大小时长边界、复制/写库失败、原副本与日志保护、目标切换/删除、持久重开/幂等、图片视频共存计数与排序隔离、有限摘要、方向/时长、封面失败重建/需求取消、后台/路由覆盖/迟到初始化和释放

首次定向失败包括轨迹夹具漏填必需 accuracy_meters、播放替身默认 800×600 导致按钮不可点击、跨测试未清理旧 Future 队列、页面用固定帧数过早判断异步文件提交。均保留失败日志并用必需字段、390×844 视口、资源结算、真实 busy 状态修正，未删断言。封面排队测试一次在机器繁忙时未到解码阶段，改用开始解码的 Completer 同步，仍断言共享需求保留与排队取消

中间全量曾 **338 通过/3 失败**（旧迁移少表/少列）、一次 E03 页面夹具失败，以及数次新增文件格式/静态检查失败；见 full-check-second/final-check 等原日志。最终通过不覆盖这些失败。原 291 项测试的不稳定观察没有被改称 E03 问题。原测试未被删除或弱化

## 实际页面、素材和动态证据

Windows 为 Flutter 3.44.9 / Dart 3.12.2 的 flutter-tester 实际运行引擎，不是静态画图或 golden。视口 390×844/文字 1.0、360×800/1.3，另 844×390 旋转；DPR 1，加载本机 Microsoft YaHei 字体但不复制/分发。17 张涵盖详情/视频、返回、明确的平台导入/播放失败、时间轴有限视频、记录页计数与旋转。Flutter 错误列表为空。封面来自同素材的本轮 Android 原生派生缓存，元数据来自 Android 原生证据，再写入隔离 Windows SQLite；**不能据此称 Windows 视频导入、封面生成或播放通过**

主要实际页面入口（PNG 同名 XML 可核对状态）：

| 场景 | 本轮实际截图 |
| --- | --- |
| Windows 详情照片/视频与 360 字号 1.3 | [详情视频](./E03/windows-final/detail-videos-390-1.0.png)、[窄屏](./E03/windows-final/detail-videos-360-1.3.png) |
| Windows 播放降级/旋转返回 | [平台不支持](./E03/windows-final/playback-platform-unavailable-360-1.3.png)、[横屏](./E03/windows-final/detail-rotation-return-844-390.png) |
| Android 系统选择/取消/超长 | [Photo Picker](./E03/android/36-system-video-picker.png)、[取消](./E03/android/38-picker-cancel.png)、[时长限制](./E03/android/39-system-picker-limit.png) |
| Android 真实导入与重开计数 | [新增后详情](./E03/android/48-single-import-ready.png)、[记录页](./E03/android/51-media-count-after-reopen.png) |
| Android 原生播放动态 | [推进一](./E03/android/verified-21-player-position-first.png)、[推进二](./E03/android/verified-22-player-position-second.png)、[暂停](./E03/android/verified-23-player-paused.png)、[保持](./E03/android/verified-24-player-pause-holds.png) |
| Android 后台/回前台/返回 | [真实 Settings 前台](./E03/android/verified-25-app-background.png)、[返回仍暂停](./E03/android/verified-26-player-resumed-paused.png)、[原详情](./E03/android/verified-27-detail-return.png) |
| Android 竖屏与旋转返回 | [竖屏画面](./E03/android/55-portrait-ready.png)、[横屏返回](./E03/android/56-rotation-return.png) |
| Android 封面/文件缺失 | [封面失败](./E03/android/63-missing-cover.png)、[播放失败](./E03/android/65-missing-playback-confirmed.png) |
| Android 同旅程时间轴/视频/返回 | [有限视频摘要](./E03/android/69-timeline-video-summary.png)、[正确视频页](./E03/android/70-timeline-video-open.png)、[同日返回](./E03/android/71-timeline-return-same-day.png) |

与图 03/04/06 的本批对照：保留青绿/浅灰、白圆角卡片及原时间/来源信息；图 04 照片与视频分区、有明确入口、真实数量/时长和播放标识；图 06 每事件有限视频预览，日期与回看上下文保留；图 03 以本机素材与照片/视频计数替代上传示意。没有套用设计稿照片、示意地图、评分或下载/分享按钮；旅程封面管理、地图联动和整图视觉验收仍属后续范围

Android 使用 **emulator-5554 / sdk_gphone64_x86_64 / Android 15 / API 35**，独立包 `com.yixing.app.e03qa`、独立 `e03_qa_v2.db`。正式包未安装/覆盖或操作，旧 E01/E02 固定 APK 与测试数据未清理。首次 E03 测试库及证据保存在 android/baseline；首次“旋转样片”实际没有矩阵，结果不计作旋转通过，修正 FFmpeg display_rotation 后使用独立 v2 库与副本重验，旧库保留

实际原生读取：横屏 640×360、竖屏 360×640、编码 640×360/旋转 90°，H.264/AAC，读取时长 **8023 ms**；61 秒素材拒绝为 duration_too_long，MPEG-4 编码拒绝为 format_unsupported，损坏容器拒绝为 video_invalid，见 [native-evidence-v2.json](./E03/android/native-evidence-v2.json)。读取结果来自真实系统 API，选择路径替身只用于把自制 seed 交给真实导入服务，不替换元数据、复制、数据库或播放

系统 Photo Picker 另实测主动打开、Cancel、61 秒拒绝、主动单个 8 秒选择。取消和拒绝仍为原照片 2 张/视频 3 段；正常选择新增一条 VIDEO 到原事件，持久副本 **631053 bytes**，SHA-256 与自制源逐字节一致，captured_at 为 NULL。已有 6 条媒体行完全不变，重开后所有 7 行一致、SQLite integrity_check=ok、版本 5，见 [文件证明](./E03/android/real-picker-file-proof.json)和[数据库证明](./E03/android/database-proof.json)。全旅程含一条明确标记的缺失视频测试记录，因此总统计为 2 照片/5 视频，目标事件为 2 照片/4 视频

动态播放证据：实际画面与播放位置推进，暂停后两次 **00:05 / 00:08** 相同；通过 `am start -W` 明确切到系统 Settings，后台/返回的 Media3 **Release** 与回前台 **Init** 日志、回前台仍暂停在 **00:05 / 00:08** 留档，见 [verified-playback-dynamic.json](./E03/android/verified-playback-dynamic.json)、[verified-playback-native.log](./E03/android/verified-playback-native.log)及同名前缀 PNG/XML。早期 final- 前缀一组背景截图在 Settings 完全显示前取得，因此不能单凭该截图证明切换；以 verified- 一组为准。播放器替身测试只证明生命周期逻辑，不当作真实播放。首次用 uiautomator 在播放中等空闲会等到片尾，未计为暂停证据；改为播放中直接原生截图，暂停后再取 XML，失败脚本日志保留

续接时模拟器曾出现 offline、uiautomator 137、package/settings 服务缺失、System UI DeadSystemException/ANR；保留系统日志，通过只针对 emulator-5554 的重新连接/重启和 Wait 恢复，未清库或重置 userdata。旧媒体行随后重新核对保持。一次隔离入口重开重复 INSERT ACTIVE 触发现有旅程约束，修正为先读取是否存在；这是测试入口修正，生产约束不改。安装包匹配、结束时方向设置与最终设备/截图清单见 E03 证据清单

最后补充的 72-photos-after-video-rotation 实际落在 Settings，原因是启动语义树尚未就绪，**不计作照片旋转证据**。有效的旋转返回以 56 与 Windows 实际旋转图、原 E02 7 项/原旋转 3 项回归为准；普通视频返回的照片见 verified-27。结束检查确认 user_rotation=0、accelerometer_rotation=1，隔离包进程已停止；原测试库和图库自制测试目录保留

测试片由本机 FFmpeg lavfi 的 testsrc2 与 sine 自制，不含真实用户照片、轨迹或第三方影片；横屏/竖屏/旋转、超长、不支持编码、损坏样片的尺寸、时长、编码、来源、SHA-256 见 [sources.json](./E03/fixtures/sources.json)。测试工具仅在 .runtime，不进入 APK

## 固定产物、源码与交付范围

固定路径为 `.runtime/e03-delivery-20261012`，正式与隔离 debug APK 分别为 `yixing-e03-debug.apk`、`yixing-e03-qa-debug.apk`。准确大小/SHA-256 见 [delivery-apks.json](./E03/logs/delivery-apks.json)，完整源码清单与隔离副本比对见 [源码清单](./E03/logs/delivery-source-manifest.json)、[安装包源码匹配](./E03/logs/apk-source-match.json)。隔离差异仅为 applicationId/标签、测试入口/库、自制视频 assets 与不复制本机私密 local.properties；平台源、库逻辑及生产依赖相同。历史正式基线 APK 和 E01/E02 产物保留，没有提交或推送

| 固定 APK | 大小（bytes） | SHA-256 |
| --- | ---: | --- |
| 正式 Android debug | 270172375 | FCD6CE706A7E670E797056B53400CD5AD59EDF8B545420A352AF836228127622 |
| E03 隔离 Android debug | 270816193 | 944CDD1E33554FD49710EDCAD0BF41B9A6D3912D9CC0AF2DF1EFFC1481E32DAA |

固定/工作 APK 哈希均匹配，设备安装的 base.apk 与隔离固定 APK 一致，见 [安装哈希](./E03/logs/installed-apk-sha256.txt)。APK 内容核对确认生产/隔离包都包含视频页面/导入 kernel、原生媒体桥接、官方播放器与原样 Media3 许可；生产包不包含 QA 视频 assets，见 [APK 内容证明](./E03/logs/apk-contents-proof.json)。176 项固定源码/规划哈希核对无不匹配，原 17 个正式测试除 database_test 四处版本断言外保持字节不变，见 [交付审计](./E03/logs/delivery-audit.json)。PNG 清单是文件完整性核对，诊断/空白/系统页面不能按数量冒充业务场景已验收

生产修改范围：媒体新增视频模型、平台适配、独立导入、选择器互斥、封面缓存/组件、播放所有权/页面、视频详情区与许可注册；MediaRepository 追加视频/计数接口，ImageImportService 仅增加共享选择/恢复协调；SQLite v5；app/main 路由注入；地点详情/时间轴/记录页及旧 TripTab 接入；授权/隐私文案；Android MainActivity/VideoMediaBridge/TrackingStore 兼容检查；iOS AppDelegate/用途说明；pubspec/lock/许可 assets。原 photo_thumbnail/thumbnail_cache/photo_preview/photo_order 等成果保留

交付文档与规划：本报告及 E03 可复现脚本、测试/截图/日志/素材/哈希，docs/open-source、docs/agent-handoff、conductor 技术栈与摘要、开发计划顶部/总览/E03 行。规划仍仅本地维护，忽略规则及上传范围不改

## 验证边界与独立复审重点

Windows 单元/Widget/SQLite/实际页面、Android debug 构建、Android 15 模拟器上述普通交互/系统单段选择/原生元数据与真实播放已覆盖。**真实手机、Android 24～26、真实拒绝/撤销图库权限、选择期间 Activity/进程回收恢复、低内存、长时耗电、iOS/macOS 编译和手机相册/播放未验证**。录像的 MOV 及其他 H.264 配置/音轨组合没有实际设备矩阵，不能把一个样片通过推广为所有编码必定支持。图片/视频上限仍为工程初值，没有完成 A06 全部产品规则；Lints/release/签名/商店验收不由 debug 构建替代

独立复审重点：v5 与早期库补列/原生 v4～v5兼容、原目标日志与共享 lost-data 消费权、清理不能确认时的日志保留、媒体文件完整副本/事务补偿、队列需求取消、播放器迟到初始化与释放失败占用保护、返回日期/DPR/照片缓存契约。原生创建/释放 Future 永远不返回及真实设备资源耗尽的极端行为未在设备验证；不能用确定性替身把此边界写成平台已保证。完整实现交付仅记 **E03 待验收，待主 agent 独立复审**
