# E02 缩略图、预览、排序与旅记媒体接入交付检查

> 最新独立复审（2026-10-12）：**E02 旋转 P2 独立复审通过并关闭，本地功能范围已完成**。原四组探针 13/13、旋转回归 7/7、串行全量 291/291 通过，Android 15 模拟器返回后横屏完整照片正常；默认并行 check 曾 289 通过/2 失败，单项复跑通过，测试稳定性观察保留。真实手机/iOS 等边界待验，未提交、未推送，见 [旋转复审](./E02-resize-review.md)。以下保留原交付与自检历史。

> 最新修复独立复审（2026-10-08）：**E02 待修复，本轮独立复审未通过（新增 1 项 P2）；原两项 P2 已关闭**。预览返回后旋转屏幕会让已显示缩略图报读取失败，修复前后对照与 Android 15 模拟器均已确认。正式 284/284、原 E02 4/4、E01/U1 6/6 通过；新增探针 1 通过/2 失败，5 张本轮关键模拟器截图留档。详见 [修复复审报告](./E02-fix-review.md)。以下原交付、修复自检与首轮复审历史保留

> 最新修复交付（2026-10-08）：**两项 P2 已修复，E02 待验收，待主 agent 独立复审**。正式 284/284、原 E02 4/4、E01/U1 6/6，新 34 张 Windows 图与 12 张有效模拟器图、新固定 APK 见 [修复 QA](./E02-fix-checks.md)。原未通过报告、原交付与产物历史保留，自检不作为独立通过

> 最新复审（2026-10-08）：**E02 待修复，本轮复审未通过（2 项 P2）**。迟到返回刷新覆盖新日期选择，离屏排队任务阻塞新预览；本轮正式 272/272、原 E01 4/4、兼容 U1 2/2 重跑通过，新增探针确认边界问题。补充 Android 15 模拟器隔离包普通交互和重启保序验证；真机/iOS 仍待验。详见 [E02 复审](./E02-review.md)。以下保留原实现交付与产物历史

日期：2026-10-08。状态：**E02 已实现，待验收，待主 agent 独立复审。** 本文是实现方自检与交付证据，不将自检写成独立验收。未提交、未推送

## 目标、基线与范围

用户在地点详情与同一 tripId 的旅记中读取真实照片缩略图，按稳定 mediaId 打开当前事件预览、切换、缩放与返回；上移/下移草稿事务保存后，重进及文件库重开仍保持顺序。图 05 原旅记入口、旧路由、三入口与 C05/C06 时间契约保留

起始分支 `codex/b02-ios-testflight`，HEAD `26a39921539ce9571fe49dcd11b22ee92a52ac3b`。既有修改与未跟踪文件保留，相关文件副本、哈希、分支与完整 status 位于既有忽略目录 [.runtime/e02-baseline-20261008](../../.runtime/e02-baseline-20261008/)。按当前完整工作区实现，没有使用 reset、restore、clean、stash 或旧 HEAD 环境，没有改变忽略规则、上传范围或数据库版本

已核对 AGENTS、开发计划顶部/E01～E05/UI 门槛、架构路线图、大纲第五节、tracks/tech-stack、E01 第二轮复审/修复/初交付、U1 与 C05/C06 最新复审、图 04/06 及指定代码/测试。开发前本轮根目录 check 重新执行退出 0、**232/232**，见 [基线检查](./E02/logs/baseline-check.log)。E01 最新复审历史通过数与本轮重跑分别记录，原导入日志结算和部分副本回退源码未修改

改前工作 APK 为 **270172028 bytes / SHA-256 `1487CDD76C47C0F8367A270BE1D11C93A5F7F37EA5A4D06E6F360F70187C8368`**，与 E01 最新修复正式交付匹配；在基线 `preexisting-app-debug.apk` 保留原副本，没有改称其他历史产物匹配。旧 E01 固定副本、隔离包与历史 QA 继续保留

## 依赖评估与实施策略

开发前检索了 Flutter 官方 GitHub/SDK 文档、官方 package 来源与 photo_view。保留 **Flutter 3.44.9 / Dart 3.12.2、path_provider 2.1.5、SQLite**，不增加媒体框架、拖拽库或其他 package，不升级 Flutter/Gradle/SDK/minSdk/iOS 版本。官方 InteractiveViewer、列表与 dart:ui 已足够；photo_view 0.15.0 为 MIT、功能匹配但本批无额外需求，未采用、未声称其构建兼容通过。来源、许可、维护/社区与安全边界见 [open-source](../open-source.md#e02-缩略图预览与排序评估2026-10-08)

| 项目 | 本批策略与实际边界 |
| --- | --- |
| 缩略图规格 | `v1-fit384-png`，最长边最多 384，不放大、保持比例；专用目录 `getTemporaryDirectory()/yixing-media-thumbnails/v1-fit384-png` |
| 缓存键 | 媒体 ID 的 base64url 编码 + 明确规格；标记保存规格、原路径、大小和修改时间；排序不参与键。原图由 E01 持久保存且本批不编辑，不为每次浏览扫描原图内容哈希 |
| 生成时机 | 已提交媒体出现在视口时按需生成，旧 E01 图片同样可用；新导入仍先复制/提交，之后页面重读，缓存故障不改变成功导入或媒体计数 |
| 一致性 | `.part` 写入刷盘、PNG 原子替换、JSON 完成标记最后发布；无标记、半文件、规格失效或损坏会重建；只清理本次缓存临时文件，不改 local_path、byte_size 或 media 行，不覆盖原图/相册 |
| 并发 | 同缓存实例按 ID/原路径/规格去重运行中请求；生成、缓存显示解码和预览共用最多 **2** 个槽。应用启动注入一个共享实例，列表只建视口与 120 像素预取区组件；不预解码整组原图 |
| 解码上限 | 输入最多 20 MiB，原始最长边 8192、总像素 2400 万；尺寸在像素解码前检查；预览最长边最多 **1920**、不放大；派生文件显示解码最多 384，输入最多 1 MiB |
| 内存 | 预览只持有当前 1 张，不预载整事件像素；RGBA 理论最多约 14.1 MiB/张，另有编码字节与引擎开销；同时最多两个任务，因此不能将单图上限当整个进程峰值。派生图片复用 Flutter 有界 ImageCache，预览像素不写 ImageCache |
| 失败/重试 | 缓存失败显示中文错误及显式重试，没有自动循环；损坏、缺失及写失败回归覆盖。原图缺失但有效缓存存在时显示缓存并标“原图缺失”，完整预览明确缺文件，不用缩略图伪装原图 |
| 预览定位 | `tripId/eventId/mediaId` 显式传递，每次切换重读有效集合及父状态，按已提交排序查 ID；标题真实位置/总数，前后切换、双指缩放、适应屏幕、返回；不调用选择器、不申请权限，无分享/编辑/视频假按钮 |
| 异步隔离 | 读取代次、目标代次和 mounted 保护；旧查询不能进入新目标，迟到预览像素立即 dispose，切换和页面销毁释放当前像素 |
| 排序交互 | 独立列表上移/下移，草稿不改变来源页和数据库；底部保存入口固定。只有事务成功才返回“照片顺序已保存”，普通失败保留草稿、冲突需重新读取 |
| 排序提交 | 完整有效 ID 集合、唯一 ID、归属、父/媒体软删除与当前快照在同一 SQLite 事务复核；新图/失效/其他排序拒绝旧快照。已保存的相同完整顺序重复提交为幂等；新增内容仍触发集合冲突 |
| 稳定顺序 | 复用 `sort_order, id`；保存规范为 0…N−1。沿用 updated_at 作为单调快照标记，取当前最大值+1 与时钟的较大者，阻止同毫秒往返排序掩盖冲突；不改事件时间、拍摄时间或导入幂等 |
| 时间轴日期 | 用户可见日期升序，首次选最近记录日，返回保留已选日；沿用 Asia/Shanghai/UTC 与未知时区 UTC 标注，按到达时间/ID 升序和 50 条游标分页，不改跨天/编辑校验 |
| 媒体摘要 | 当前页最多 50 个事件批量读取；同一事务验证全部父记录，限定候选集合聚合有效 IMAGE 计数，按主键取每事件最多 3 张。卡片不逐个发全表查询，不读取原图像素、不给查询失败写 0 张；不新增结构或迁移 |
| 返回刷新 | 事件/预览返回重读必要日期、已加载页数及摘要，恢复合理偏移并在列表缩短时夹紧；图 05 选中旅程和原位置由既有机制保留 |

本批保守初值是实现策略，不代表 A06 全部媒体规则已经用户最终确认。缓存由平台临时目录管理、可被系统移除，损失不影响原图；全库原图删除与磁盘回收继续属于 E05

1920 上限约束的是输出像素。[Flutter 解码说明](https://api.flutter.dev/flutter/dart-ui/instantiateImageCodec.html)指出缩放会发生在解码后，引擎和具体格式可能保留原尺寸中间缓冲；未测量整个进程峰值，不能把 14.1 MiB 写成总内存上限。二任务上限、原尺寸/字节上限、当前单图持有与及时释放共同控制本批范围，低内存真机表现仍须实测

## 页面与视觉自检

共 **34 张**真实 Flutter 页面截图。覆盖 390×844 / 1.0 与 360×800 / 1.3，每组包含：详情首屏、照片网格、预览初始/切换/缩放、排序草稿/保存、末行照片及添加、文字底部、时间轴照片/无照片/另一日期/61 条分页末尾、详情读取错误、摘要错误、缺失/坏图片与真实空照片。尺寸、大小、SHA-256、路径、偏移见 [截图清单](./E02/logs/screenshots.json)，运行与数据库/素材位置见 [元数据](./E02/logs/visual-render.json)

平台为 Windows NT 10.0.26200.0，Flutter 3.44.9 / Dart 3.12.2 flutter-tester 真实运行引擎；Android 样式覆盖不改变引擎平台。字体为本机 `C:/Windows/Fonts/msyh.ttc` 加载为 Roboto，不复制/分发；DPR 1，PNG 尺寸等于逻辑视口；24 像素测试标记条，页面安全区上 24/下 34。四幅素材为 Canvas 自绘 1600×1200 PNG，哈希见 [来源清单](./E02/logs/test-sources.json)，未使用真实用户照片或设计稿照片

正式导入服务复制和提交后关库重开供页面读取，预览/排序/摘要运行真实实现。错误场景仅注入媒体读取故障或破坏本次隔离目录中的两份新文件。截图脚本用 widget 回调、ScrollPosition 与缩放控制器操作，不将其写成触摸、Android 系统选图或原生进程恢复验证。两种视口连续使用同一隔离库，前一组的排序提交在后一组读取中保持

[图 04/06 目标/实际对照](./E02/comparison.html)保留目标布局与真实能力差异。图 04 继续三列、圆角、真实计数与最后添加格，增加排序入口；图 06 具有真实旅程、升序日期、左侧时间点、地点卡、文字与前三张照片。中性图标替代尚无数据来源的封面；完整到离日期、原分类与来源使卡片比设计稿更疏。未伪造封面、城市、天气、里程、星级或视频。现有地点编辑/删除仍在顶栏，地图、视频、分享与图 04/06 整体未验收

实现方查看标准与窄屏截图及两组 [浏览缩略页](./E02/logs/contact-360-1.3.png)，重点核对照片可见、序号切换、保存后的颜色顺序、窄屏箭头/保存按钮、最后添加格、摘要异常文案、末页补记入口和三入口选中态。未发现本批已检查视口的文字/操作溢出；这个结论仅为视觉自检，待独立复审

## 验证、产物与交付清单

以下均为本轮执行；临时原探针不计入正式测试数。完整 [失败记录](./E02/logs/failures.txt)和首次日志保留，没有把失败抹去或改称独立验收

| 执行位置与实际命令 | 退出码与结果 |
| --- | --- |
| 根：`pwsh -NoProfile -File .\scripts\app.ps1 -Action check`（基线） | 0，232/232；原历史 232 重新执行 |
| 根：同一 check（交付最终） | **0，272/272**，原 232 + 新增 40；格式 68 文件/0 改动，analyze `No issues found`；[最终日志](./E02/logs/full-check-final-272.log) |
| app：`flutter.bat --no-version-check test test/qa_e02_original_e01_probes_test.dart`，原探针字节不改 | **0，4/4**，已提交/失效日志结算及部分副本回退均保持；[原 E01 探针](./E02/logs/original-e01-probes.log) |
| app：原 U1 探针副本直接执行 | 1，0/2，启动停在已有首次引导，未进入业务断言场景；[原失败](./E02/logs/original-u1-probes.log) |
| app：U1 兼容副本执行 | **0，2/2**，timeline/tracks 都为 **1981.0→1981.0**；只补 `hasSeenOnboarding:true`，原文件与业务断言保持；[兼容源码](./E02/probes/a02-u1-compatible-probes.dart)、[结果](./E02/logs/compatible-u1-probes.log) |
| app：原四组 I02 + U3 fix 临时副本 | **0，11/11**（I02 9、U3 2），没有改断言；[初始化相关原探针](./E02/logs/original-initialization-probes.log) |
| app：原 U3 首访副本，`--plain-name '新应用空库先展示可跳过的能力说明'` | **0，1/1**，没有隐式原生调用；[原首访](./E02/logs/original-first-use-probe.log) |
| app：`flutter.bat --no-version-check --show-test-device run -d flutter-tester -t test/support/e02_preview.dart --no-pub` | **0，34 张**，最终源码再次运行、Flutter 异常列表为空；[最终运行](./E02/logs/visual-current-sources.log) |
| 根：`pwsh -NoProfile -File .\scripts\app.ps1 -Action apk` | **0**，最终 Android debug，25.6 秒 Gradle；[正式构建](./E02/logs/production-apk-fixed.log) |
| 根：`pwsh -NoProfile -File .\docs\qa\E02\build-android-qa.ps1` | **0**，完整工作区隔离副本重建，最终 26.9 秒；[隔离构建](./E02/logs/android-qa-build-fixed.log)。首次隔离构建 172.5 秒日志保留 |
| 根：bundled Python `docs/qa/E02/inspect-screenshots.py`、`inspect-apk.py` | **0**，34 张尺寸与 SHA-256；两份固定 APK 均含 E02 缓存/预览/排序/时间轴 kernel 标记；[PNG 核对](./E02/logs/screenshots-inspect.log)、[APK 内部核对](./E02/logs/apk-content-checks.json) |
| 根：`adb devices` | **0**，列表为空；[设备证据](./E02/logs/android-devices.log)，未安装或操作设备数据 |
| 根：`git diff --check` | **0**，仅既有 LF/CRLF 提示；[差异检查](./E02/logs/diff-check.log) |

40 项新增正式测试位于 `e02_media_test.dart`（23）与 `e02_page_test.dart`（17）。覆盖按需派生/导入后可展示、请求去重、共用并发槽、四类缓存重建/写入失败/原图保护、缓存与原图缺失区别、显示前缓存移除显式重试与旧错误隔离；稳定 mediaId、切换/缩放重置/返回、查询/解码/父失效、切目标及销毁后迟到像素释放；排序持久化/稳定并列/幂等、非法及外来集合、导入/软删除/其他排序冲突、同毫秒往返冲突和事务回滚；计数/有限摘要/无照片与失败、跨旅程/跨天/同时间分页、末尾返回位置及文件库关闭重开。原 E01 全部正式回归与 C05/C06、U1 等原正式测试继续在 272 项中执行

原 13 个正式测试文件哈希没有改变。所有临时 `app/test/qa_e02_*` 副本已移除，E01/U1/I02/U3 原探针保持原字节。E01 `image_import_service.dart` SHA-256 为 `16C7BEF97E89A45B512F704339F56936C58635CF6A6708E07A9BB57216AC58DB`，与改前快照一致；没有重写导入日志或补偿恢复

固定交付目录为 [.runtime/e02-delivery-20261008](../../.runtime/e02-delivery-20261008/)，两份工作 APK 与固定副本哈希匹配，**71 个生产/平台/入口文件**有对应源码副本与 SHA-256。隔离副本 **45 个 app/lib 文件**与当前库源码一致，仅隔离包名/标签、无密钥 local.properties 和专用测试入口不同；详见 [产物与源码清单](./E02/logs/artifacts.json)。首轮构建另存 `.runtime/e02-pre-final-20261008`，不将它当最终固定交付

| 固定产物 | 包名 | 大小与 SHA-256 |
| --- | --- | --- |
| [yixing-e02-debug.apk](../../.runtime/e02-delivery-20261008/yixing-e02-debug.apk) | `com.yixing.app` | **270172028 bytes**；`5EB4B3A4490496780CFD63B2539801726640649F3F16F1F01A559CFFA36311BC` |
| [yixing-e02-qa-debug.apk](../../.runtime/e02-delivery-20261008/yixing-e02-qa-debug.apk) | `com.yixing.app.e02qa` | **234532464 bytes**；`41C701FFCD05C79EF00C5E594156E0CF91967E3AA85B0A9492F4A59BBD06F702` |

隔离 APK 使用独立 `e02_qa.db`，两天、62 个标记测试事件和四张 Canvas 自制图片；新建素材经正式导入服务复制/提交，重启保留顺序。不复制密钥/签名材料，不读取用户照片或正式库，不主动调用地图/轨迹采集。该包可供后续设备补验，本轮只有构建及包内容验证，没有安装、触控或系统选图证明

## 准确文件范围与最终状态

生产修改 **8** 个：`app/lib/app.dart`、`app/lib/main.dart`、`app/lib/features/journeys/presentation/place_event_detail_page.dart`、`place_timeline_page.dart`、`trip_tab_page.dart`、`app/lib/features/media/data/media_repository.dart`、`app/lib/features/media/domain/image_media.dart`、`app/lib/features/media/presentation/event_photo_section.dart`

生产新增 **4** 个：`app/lib/features/media/data/thumbnail_cache.dart`；`app/lib/features/media/presentation/photo_thumbnail.dart`、`photo_preview_page.dart`、`photo_order_page.dart`

正式测试新增 **2** 个：`app/test/e02_media_test.dart`、`app/test/e02_page_test.dart`；隔离辅助新增 **3** 个：`app/test/support/e02_fixture.dart`、`e02_preview.dart`、`e02_android_preview.dart`

文档与证据：本文，`docs/qa/E02/` 的两种视口截图/对照/构建与核对脚本/日志/兼容探针；`docs/open-source.md` 依赖评估；本地 `开发计划.md` 顶部/总览/E02 行与 `conductor/tracks.md`。规划文档快照仍放既有忽略 `.runtime`，未更改忽略规则、上传范围、依赖、数据库、平台配置或底部导航。完整改前差异与保留项见 [范围核对](./E02/logs/scope-audit.json)

| 验证维度 | 实际范围与未覆盖项 |
| --- | --- |
| 本地业务 | Windows SQLite 文件库、原 232 + 新 40 正式回归、原探针均已执行；E02 实现交付，待独立复审 |
| 视觉 | Windows flutter-tester 34 张真实页面与图 04/06 本批对照完成自检；390×844/1.0、360×800/1.3；仍待独立视觉复审，整图不关闭 |
| Android 构建 | 正式/隔离 debug APK 已重建、固定、SHA-256 与源清单核对；没有将 build 当真机业务验收或 Lint/release 通过 |
| Android 真机 | 无 ADB 设备；安装、真实触控/缩放/排序/返回、真实相册/权限、Activity/进程恢复、低内存及 API 24/25 未验证 |
| iOS | 本轮未编译、签名、安装或做真实相册/缩放/排序操作，单列未验证 |

**E02 已实现，待验收，待主 agent 独立复审。** E01 已关闭的两项 P2 与全部历史审查保持；E03/E04/E05、图 04/06 整体、A02、D 阶段、I02/I05、登录/上传/同步/分享/后端不随本批关闭。未提交、未推送
