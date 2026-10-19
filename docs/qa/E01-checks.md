# E01 图片导入与地点事件详情照片区交付检查

> 最新修复交付（2026-10-07）：首轮独立审查的两项 P2 已修复，原探针 4/4、本轮正式 232/232、重建正式/隔离 APK 和新固定副本核对通过，E01 待验收，待主 agent 独立复审。新产物清单见 [修复交付检查](./E01-fix-checks.md)。本文以下保留初次交付和初次产物信息，原审查失败记录不覆盖

日期：2026-10-07。交付状态：**E01 已实现，待主 agent 独立复审**。本记录是实现交付与主 agent 最终代码/证据核对，不将 E01、整张图 04、A02、D/E 阶段或双端平台标为已完成。未提交、未推送

## 目标与修改前基线

主动进入地点事件详情并点击“添加照片”，单张选择、复制到应用管理目录、事务关联原 `tripId/eventId`，显示真实照片和已提交数量；返回重进及文件数据库关闭重开可继续读取。范围只包含图 04 照片区和必要的详情布局衔接

起始分支 `codex/b02-ios-testflight`，HEAD `26a39921539ce9571fe49dcd11b22ee92a52ac3b`。工作区已有大量修改、未跟踪文件，完整输出见 [基线 status](../../.runtime/e01-baseline-20261007/status.txt)，相关文件副本及哈希见 [baseline](../../.runtime/e01-baseline-20261007/)。快照含只在本地维护的计划，因此整体放在既有忽略目录 `.runtime`，保持上传边界。直接使用当前完整工作区，没有 reset、restore、clean、stash、清库或另起旧 HEAD 实现环境。`gradle.properties` 修改前为 Git 干净文件，其原内容另从同一 HEAD 保存作为参考

已读取 AGENTS、开发计划顶部/A06/E01～E04/UI 门槛、技术架构、大纲第五节、tracks、tech-stack、U3 第二轮及 U2 最新复审、图 04 与相关代码。U1/U2/U3 已通过的局部范围保留，U3 历史 166 项不当成本轮执行结果：本次开发前重新运行根目录 check，退出 0，**166/166** 通过，见 [baseline-check.log](./E01/logs/baseline-check.log)

## 规则、依赖与平台要求

| 项目 | 本批实现策略 |
| --- | --- |
| 选择 | 用户主动点击后单次选择一张；无视频、相机、编辑、压缩或上传业务 |
| 格式 | JPEG、PNG、静态 WebP；校验文件签名、完整结束标记/RIFF 长度、原始尺寸、帧数及实际解码，不能只看扩展名 |
| 上限 | 默认 20 MiB、最长边 8192、总像素 2400 万；`ImageImportLimits` 可注入配置，这是 A06 本批保守初值，不代表全部媒体限制经用户最终确认 |
| 解码 | 超限尺寸在完整像素解码前拒绝；验证最长边至多 256；列表按网格显示尺寸/DPR 的 `ResizeImagePolicy.fit` 同时限制解码宽高，保持比例、各最多 1024，避免极窄长图仍完整解码，SliverGrid 按视口创建 |
| 文件 | `getApplicationSupportDirectory()/media/images/<UUID>.<真实类型扩展名>`，完整复制系统返回文件内容，不存临时路径/URI，不使用用户文件名作目标名 |
| 元数据 | 大小、MIME、路径来自保存文件；拍摄时间未知时 `captured_at=null`，`object_key=null`，不伪造拍摄时间/云地址 |
| 重复 | 同一操作/恢复/失败重试复用一个媒体 ID；不同主动导入操作选择同一照片各保存一份，不做内容去重 |
| 失败 | 取消无失败提示、无媒体行；拒绝/选择器异常/平台不支持分别映射中文错误；读取失败、损坏/不支持/超限均可理解并允许再次操作 |

采用 [Flutter 官方 image_picker 1.2.0](https://pub.dev/packages/image_picker/versions/1.2.0)与 [path_provider 2.1.5](https://pub.dev/packages/path_provider/versions/2.1.5)，来源 [Flutter packages GitHub](https://github.com/flutter/packages)。采用原因、完整解析依赖、LICENSE 哈希及安全核对记录在 [open-source.md](../open-source.md)、[dependency-licenses.json](./E01/logs/dependency-licenses.json)与 `app/pubspec.lock`

锁定的平台组件：image_picker_android **0.8.13+25**、image_picker_ios **0.8.13+9**、path_provider_android **2.3.1**、path_provider_foundation **2.6.0**。顶层和平台源码保留 BSD-3-Clause 声明，image_picker LICENSE 另含 aFileChooser Apache-2.0；未复制第三方示例。Android 当前 minSdk 24、JVM 17、iOS Runner 13.0 均与选用组件相容，没有调整 Flutter/Gradle/APP 最低系统版本。首次 Gradle 为 jni_flutter 的编译要求自动安装 **SDK Platform 35 revision 2**，保留 APP 原 compileSdk/targetSdk 与既有 Platform 36

核对 [CVE-2024-54462](https://github.com/flutter/packages/security/advisories/GHSA-98v2-f47x-89xw)：0.8.12+18 已修复，锁定 Android 组件在修复范围之后。进一步检查外部文件名、私有 FileProvider、复制/删除路径和依赖来源；这不是完整供应链或全部漏洞已排除声明。实际 APK 的 [权限清单](./E01/logs/apk-permissions.txt)没有 READ_EXTERNAL_STORAGE、READ_MEDIA_IMAGES、相机或麦克风权限

首次 Android Kotlin 编译因工程 D 盘和 Pub 缓存 C 盘的增量缓存路径失败；只在工程 `gradle.properties` 加入 `kotlin.incremental=false`，重新构建通过。该设置会减少 Kotlin 编译缓存收益，不改变业务能力。iOS 只补 `NSPhotoLibraryUsageDescription`，选择传 `requestFullMetadata:false`；iOS 构建、安装及真实操作均未验证

## 存储、一致性与异步边界

继续使用 SQLite v4 的 `media` 表，**不迁移结构**。读取和提交都在 SQLite 事务内检查事件属于指定旅程，且事件和旅程未软删除；有效图片按 `sort_order, id` 排列，排除媒体软删除和非 IMAGE。不存在/已删除父对象不会查询成正常空状态

导入顺序是：校验目标 → 将操作 ID/原旅程/原事件写入数据库路径旁 `.image-import` 日志并刷盘原子替换 → 用户选图 → 保存源路径 → 限制与内容校验 → 日志记录本次持久路径 → 独占创建与复制 → 再校验持久副本和原内容一致 → 事务复核父状态并提交 → 清理操作日志。数据库提交失败时，只删除本次尚未被任何 media 行引用的文件；无法确定引用时保留，已有图片不受影响。复制自身失败只清理独占创建成功的本次文件；同名已存在文件不会覆盖或删除

同日志的服务实例共享操作锁；页面有重复点击保护。复制/数据库失败保留同操作日志供原事件重试；另一个事件不能接管。提交成功但日志删除失败仍返回成功，下次通过原操作 ID 幂等识别。取消后的日志清理失败，再次主动点击也可尝试清理并重新选择

Android 启动仅调用官方 `retrieveLostData`，没有启动选择器或请求权限。恢复必须有原目标日志；缺少目标时丢弃结果，不能默认挂到当前事件。恢复重新验证父对象，已失效目标不产生有效媒体。无法恢复时用中文提示，不阻断整个数据库/应用启动。该逻辑有隔离文件/SQLite 正式测试，真实 Android 进程恢复仍未验证

页面使用目标代次、读取代次和 mounted 检查；返回、页面销毁或切事件后，结果只提交原目标，旧异步结果不更新新事件。导入服务完成后通知重新进入的详情重读数量。主 agent 最终核对中补修“导入未完成就退出并重进同事件时，计数停留在旧值”边界，并增加正式回归

只实现本次失败补偿，不扫描或回收全库。E05 的统一删除/磁盘清理继续待开始；地点/旅程逻辑删除暂不释放照片文件空间，隐私说明已如实更新

## 详情页与权限语义

地点白卡、真实分类/来源/确认状态、完整到离日期、真实时长、照片标题/真实数量、三列真实图片及最后添加格、备忘录和文字评价均来自现有记录。保留编辑与删除确认，未增加地图、视频、分享、上传、星级样例、全屏预览或排序入口

真实空状态与查询失败分开；失败显示“数量未读取”并保留重新读取。文件缺失和解码失败各保留异常格，数量仍为已提交媒体行数，不隐藏坏文件为 0 张。加载/导入有进度，失败后可重试

授权与隐私页根据媒体服务真实注入更新说明；没有改变 `AuthorizationSession`、定位权限读取、采集 token 或原生生命周期。系统选择器的一次文件访问不等于整个相册已授权，首访、首页和进入详情不会打开选择器或请求相册权限。旧测试/隔离无媒体服务的应用仍保留原未接入说明，原断言未修改

## 实际验证命令与结果

全部来自本轮执行，日志保留在 `docs/qa/E01/logs`，临时独立探针不计入正式数量

| 执行位置与命令 | 退出码和实际结果 |
| --- | --- |
| 根：`pwsh -NoProfile -File .\scripts\app.ps1 -Action check`（开发前） | 0，166/166，本轮基线重新核对 |
| app：`flutter.bat --no-version-check test test/e01_media_test.dart test/e01_page_test.dart`（定向） | 0，45/45 初批通过；之后补 3 项补偿/重试保护，纳入最终全量，非历史数 |
| 根：`pwsh -NoProfile -File .\scripts\app.ps1 -Action check`（最终） | 0，格式 59 文件/0 改动，analyze 无问题，**214/214**（原 166 + E01 新增 48）；[交付最终日志](./E01/logs/full-check-delivery.log)，[前轮全量](./E01/logs/full-check-final.log)保留 |
| app：原四组 I02 探针与 U3 fix 副本原样运行 | I02 **9/9**、U3 fix **2/2**；同次旧 U1 两项启动前提不匹配而失败，组合命令退出 1，原失败保留；[日志](./E01/logs/original-probes.log) |
| app：U1 兼容副本两项 | 0，2/2，timeline/tracks 都为 **1981.0 → 1981.0**；[日志](./E01/logs/compatible-u1-probes.log) |
| app：原 U3 首访探针，用 `--plain-name '新应用空库先展示可跳过的能力说明'` | 0，原探针 **1/1**；[日志](./E01/logs/original-first-use-probe.log) |
| 根：`pwsh -NoProfile -File .\scripts\app.ps1 -Action apk`（最终） | 0，Android debug APK 构建，约 65.6 秒；[日志](./E01/logs/production-apk-final.log) |
| app：`flutter.bat --no-version-check --show-test-device run -d flutter-tester -t test/support/e01_preview.dart --no-pub` | 0，18 张实际 Flutter 运行截图；[最终日志](./E01/logs/visual-final-run.log) |
| 根：`pwsh -NoProfile -File .\docs\qa\E01\build-android-qa.ps1` | 隔离包构建通过，完整当前工作区副本，不用旧 HEAD；[最终日志](./E01/logs/android-qa-build-final.log) |
| ADB：`adb install -r <隔离 APK>` | 1，`no devices/emulators found`，没有安装或操作设备数据；[日志](./E01/logs/android-install.log) |
| ADB：`adb devices` | 0，最终无设备；[日志](./E01/logs/android-devices-final.log) |
| 根：`git diff --check` | 0，只保留既有 LF/CRLF 提示；[日志](./E01/logs/diff-check.log) |

U1 原探针位于首次引导之前，未注入已看过引导状态，直接寻找底部导航时停在现有 U3 首访页；这是启动夹具与当前基线不匹配。原文件/断言保持不变，兼容副本只在 `YixingApp` 加一行 `hasSeenOnboarding:true`，所有业务与滚动断言原样保留，见 [兼容副本](./E01/probes/a02-u1-compatible-probes.dart)。没有为本批重做已关闭 U1 问题。临时 app/test 探针全部移除

新增正式回归覆盖真实三种格式、错扩展名、动画 WebP/损坏/读取失败/字节和尺寸超限，多事件多旅程归属，取消、拒绝、选择器异常/不支持，重复点击和共享锁，同操作补偿重试，复制/数据库失败与已有文件保护，选图及复制期间父删除，关闭重开、恢复原目标/无目标丢弃/成功后清日志失败幂等，软删除与缺文件区分，页面销毁/旧异步结果隔离/返回重进，数量/顺序/显示解码尺寸，以及原编辑和删除行为

失败诊断保留：初始 analyze 的 11 项代码风格提示与后续动态错误文案的 const 错误已修复；初始新 widget 夹具的无效短 ID 在审查时改为隔离 SQL 数据；后续真实文件 IO/解码等待及标题滚出 Sliver 视口的失败，使用真实 IO zone 和实际滚回标题修复，原断言保留。最后宽高解码保护重跑时有一项仅在 teardown 删除测试图片目录时遭遇 Windows 文件占用，见 [失败日志](./E01/logs/full-check-render-cleanup-failure.log)；夹具改为先销毁图片组件并等候读取完成，再关库/删除本次目录，产品断言未删减。首次 APK 的 Kotlin 缓存错误及旧 U1 启动失败均保留。一次全量启动在临时探针未清理时主动中止，最终重新完整运行的 214 项才是正式结果。C07 既有屏幕外负向点击警告仍保留，不能据此声称真机点击覆盖通过

## 截图、视觉与测试素材

18 张运行图覆盖 **390×844 / 1.0** 与 **360×800 / 1.3**，两组均包含：真实空、照片首屏、照片区、最后照片/添加入口、底部文字、查询错误、缺失/坏文件、导入错误。来自正式 `YixingApp` 路由和真正复制/提交后的 SQLite 文件库，库关闭再打开供截图读取，不读取用户旅程库

Windows NT 10.0.26200.0、Flutter 3.44.9 / Dart 3.12.2 flutter-tester；平台样式覆盖 Android，运行引擎仍是 Windows；本机 Microsoft YaHei `C:/Windows/Fonts/msyh.ttc` 加载为 Roboto，未复制/分发字体；DPR 1，PNG 尺寸与逻辑视口一致；上方 24px 测试数据标识条，页面 MediaQuery 安全区上 24/下 34。记录、字体、视口、文件尺寸、SHA-256、滚动位置见 [截图清单](./E01/logs/screenshots.json)与 [运行元数据](./E01/logs/visual-render.json)。查询错误仅注入 listImages 故障；图片真实读取，缺失/损坏只作用于本次临时目录

预览 PNG 来自 Canvas 自绘四幅插画，格式/超限素材来自本机 bundled Pillow 12.3.0（元数据许可证 MIT-CMU，来源见 open-source）纯色图，Android 备选素材由 [PowerShell 几何素材脚本](./E01/create-test-images.ps1)生成；[格式素材脚本](./E01/create-format-fixtures.py)可重建 JPEG/WebP/超限图。均不使用第三方照片、真实用户照片或设计稿照片。Windows 注入选择结果不等于真实 Android 选择器

主 agent 复核照片区、空/异常状态及窄屏最后添加格；[图 04 局部目标/实际对照](./E01/comparison-04.html)用原设计图 CSS 裁切展示，不把设计照片当素材。差异如实保留：三列与圆角/主题沿用，添加格多一行中文标签；地点信息含完整日期/来源并纵排；照片为测试插画。原图地图、视频、星级/标签、分享及固定底部编辑不在本批，现有编辑删除在顶栏。整张图 04 未验收，E02 的全屏预览、缩略图文件体系、排序与时间轴仍待开始

## 产物与未验证范围

正式 APK：`app/build/app/outputs/flutter-apk/app-debug.apk`。隔离 QA APK：`.runtime/e01-androidqa/app/build/app/outputs/flutter-apk/app-debug.apk`，applicationId `com.yixing.app.e01qa`，仅改变副本包名/标签，测试入口使用沙箱 `e01_qa.db` 和两条标明测试数据的事件。脚本不复制 local.properties/签名材料；不调用地图/轨迹采集。大小与 SHA-256 见 [产物清单](./E01/logs/artifacts.json)

接手时曾发现 Android 12 / i6310 Pro；安装前设备已断开，最终列表为空。**本轮没有完成安装、真实系统选图/取消/返回/重启回看、真实拒绝权限或 Activity/进程恢复操作，没有 Android 真机截图**。未往手机相册写测试图片，未读取或修改用户照片、原应用库。iOS 编译、安装与真实相册操作分别未验证；Windows 截图和 Android APK 均不替代这些证据

E02/E03/E04/E05、D 阶段、I02/I05 真机、A02 整体、登录/云同步/分享/后端保持原状态。实际可用入口为地点详情的单张添加与已保存图片显示；媒体预览、排序、视频、拍摄、压缩、上传、自动 EXIF 地点识别和统一磁盘回收均不在本批

## 准确文件范围与交接

生产修改：`app/lib/app.dart`、`app/lib/main.dart`、`app/lib/features/journeys/presentation/place_event_detail_page.dart`、`app/lib/features/profile/presentation/authorization_page.dart`、`app/lib/features/profile/presentation/privacy_page.dart`、`app/pubspec.yaml`、`app/pubspec.lock`、`app/android/gradle.properties`、`app/ios/Runner/Info.plist`

生产新增：`app/lib/features/media/data/image_import_service.dart`、`image_picker_adapter.dart`、`local_image_store.dart`、`media_repository.dart`；`app/lib/features/media/domain/image_import_exception.dart`、`image_media.dart`；`app/lib/features/media/presentation/event_photo_section.dart`

测试新增：`app/test/e01_media_test.dart`、`app/test/e01_page_test.dart`、`app/test/support/e01_preview.dart`、`app/test/support/e01_android_preview.dart`

文档/证据：本文、`docs/qa/E01/` 格式与几何素材/脚本/截图/对照/日志/兼容探针；本地 `.runtime/e01-baseline-20261007` 保存基线副本；`docs/open-source.md`、`conductor/tech-stack.md`、`conductor/tracks.md`、本地 `开发计划.md`。改前/改后范围与未缺失核对见 [scope-audit.json](./E01/logs/scope-audit.json)，真实数据库与 APK 均按现有忽略规则保留本地

同步计划顶部、E 总览、E01 编号行与 tracks 为 **E01 已实现，待主 agent 独立复审**；A06 只记录本批保守图片策略。原独立探针、原正式测试、历史 QA/截图、范围外原生采集与既有未提交成果保留。没有调整忽略规则、上传范围或提交/推送
