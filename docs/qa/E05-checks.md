# E05 删除与磁盘清理实现自检

日期：2026-10-17 开工，2026-10-18 续办及交付（客户端 UTC-8）。工程：`D:\yixing-app`。角色：E05 实现 Agent。

**交付状态：E05 待验收，待主 Agent 独立复审。** 本报告中的命令结果按实际日志填写；实现 Agent 不作独立验收结论。主 Agent 需基于完整当前工作区独立复审，用户自行转交，本轮不向其他聊天发送消息。

## 目标、入口与局部契约

本轮接入已有 `TripRepository.deleteEnded` 与 `PlaceEventRepository.delete`，保留原事务、状态限制、时间回拨保护、重复操作语义及返回类型。没有物理删除业务行、修改同步删除标记、重写迁移或新增依赖；SQLite 仍为 v7，v6 封面与 v7 手动城市独立增量不动，原生 TrackingStore v4～v7 门禁不动。

- 在已结束旅程详情选择“删除旅程”，或在地点事件详情选择删除图标，确认后先提交记录的逻辑删除。ACTIVE/PAUSED 旅程仍禁止删除。
- 生产启动注入清理服务；业务事务失败时不调用文件清理。成功后清理失败不会把已删除记录误报成“删除失败”。旧的未注入清理服务构造仍只删记录，确认文案明确不清磁盘；原 C07 断言不改。
- 删除确认说明无法恢复、仅清理本应用管理且不再被使用的素材、相册原件不受影响；删除成功反馈与“本批完成/保留/部分待重试”分别显示。事件删除成功时清理旧 SnackBar，避免旧提示遮住本次结果。
- “我的 → 本机记录 → 重试文件清理”执行下一批，之后重新读取本机统计。每次最多 100 条候选；页面明确分批与保留规则，不将当前批成功表述成整个媒体库全部清理完毕。
- 启动在原图片/视频恢复处理之后异步尝试一批，不等待其完成才显示应用，不自动循环、定时扫描或无限重试。

候选只来自媒体行自身、同归属父事件或父旅程已经持久化的删除标记。有效引用要求媒体、事件与旅程均未删除；有效封面通过稳定媒体 ID 指向有效素材，因此受同一引用保护。失效封面关联仍保留，页面安全回退“封面已失效”，不自动清除或改选。文件释放与元数据保留是不同状态，后续 E06/G 不得将保留的逻辑删除行误当作有效文件引用。

## 文件安全、恢复与媒体占用

只接受目录提供者返回的应用 support 目录下 `media/images`、`media/videos` 的直接子文件，且文件名符合现有 UUID v4 导入命名；图片缩略图、标记、临时文件及视频封面按现有稳定 ID 编码和版本规则计算，不从数据库取得任意清理目录，不枚举目录，也不递归删除父目录。

路径必须是规范绝对路径。可信平台目录锚点允许系统别名；锚点以下的媒体/缓存子树逐级核对实际路径并拒绝符号链接、目录联接及目录伪装。实际路径不符、归属未知则保留。其他有效记录即使通过别名引用同一文件也保留；派生文件本身被有效记录用作媒体路径时也保留。相册、外部目录、历史证据及其他应用文件不在候选范围。

清理每个候选前在独立数据库读事务内重新查询有效引用，阻止数据库写入在引用复核与该候选清理之间插入。文件删除不可回滚；该事务不写业务数据，也不把文件删除失败包装成事务回滚成功。查询、路径解析、权限或 IO 未确认时保留/待重试；已缺失文件视为幂等完成。部分文件已删除后失败仍保留媒体行，下一次只处理仍存在的文件。

删除标记及关联行是恢复依据：业务提交后退出、部分删除后退出都可重建候选。本机数据库旁的 `.media-cleanup-cursor` 仅保存批次位置和之前批次的未确认数，防止大量旧候选始终占据第一批；不是清理授权。游标损坏可丢弃并重建，拒绝覆盖链接游标。失败项随下一轮重新检查，不能仅因最后一批成功而清空前批的待重试反馈。新删除可能位于当前轮游标之前，后续一轮仍会重新覆盖；不承诺一次按钮清空所有历史文件。

导入与清理共用现有 picker gate。任何图片/视频导入日志或其 `.tmp` 存在、损坏或无法打开时整批延后，不主动改写日志、不改变 E01/E03 最新日志归属、未知引用与清理未确认保护。清理前拿到路径独占权；媒体提交、照片缩略图需求与真实解码任务、当前预览、视频封面和播放器分别持有文件占用。取消需求不等于运行中任务已结束；播放器释放失败仍保留未知占用，重启前不会借此删除文件。安全释放后可在本机记录中重试。

E02 两槽、优先级、普通请求复用和 E04 显式刷新机制保持。没有清空全局图片缓存、停止采集、删除其他旅程或扩展账号/服务器操作。

## 实际修改与共享影响

| 文件 | 本轮改动 |
| --- | --- |
| `app/lib/features/media/data/local_media_cleanup.dart`（新） | 局部候选查询、所有权与有效引用复核、单文件清理、分批恢复及结果 |
| `app/lib/features/media/data/media_file_access.dart`（新） | 主 isolate 的同步路径占用登记和清理互斥 |
| `app/lib/features/journeys/data/trip_repository.dart`、`place_event_repository.dart` | 可选清理注入，原删除事务提交后调用；返回类型不变 |
| `app/lib/features/media/data/media_repository.dart` | 两个提交入口持有路径到提交结束；原补偿引用查询不变 |
| `app/lib/features/media/data/thumbnail_cache.dart`、`video_cover_cache.dart` | 对需求及实际工作包裹路径占用，不改原调度/刷新规则 |
| `app/lib/features/media/data/video_playback_lease.dart`、`presentation/video_playback_page.dart` | 可选本地路径及释放确认后的解锁；原失败/超时保护保留 |
| `app/lib/main.dart`、`app/lib/app.dart` | 共享服务生产注入、启动有限重试及本机记录页传递 |
| `app/lib/features/journeys/presentation/journey_detail_page.dart`、`place_event_detail_page.dart` | 确认与清理反馈，保持原导航返回值 |
| `app/lib/features/profile/presentation/local_record_page.dart` | 分批重试与结果，重读统计；移除已过时的 50 条列表提示 |
| `app/test/e05_cleanup_test.dart`、`e05_playback_cleanup_test.dart`、`e05_page_test.dart`（新） | 22 项针对性回归，旧测试文件保持原字节 |
| `app/test/support/e05_cleanup_preview.dart`（新） | 实际 Flutter 引擎、生产页面、隔离数据与自制素材的截图驱动 |
| 三份状态文档、本报告和本轮证据目录 | 状态/交接/命令/失败/源码与产物索引 |

本地构造函数和媒体占用是兼容性扩展，无共享 DTO/数据库/API 格式变更。没有修改数据库迁移、native、pubspec/lock、server/admin、忽略规则、上传范围或签名材料。后续 E06/G 若增加媒体引用/文件写入，需要复用占用边界并核对真实文件，不能绕过当前导入/恢复保护。开源复用、固定版本、许可与基本安全评估见 [open-source.md](./E05/20261017-043244/open-source.md)，局部方案见 [plan.md](./E05/20261017-043244/plan.md)。

## 自检结果与复现入口

证据目录：[E05 本轮目录](./E05/20261017-043244)。默认检查与独立探针串行执行，没有同时跑两类测试。所有破坏性测试使用新建临时 SQLite、自制字节/原有明确测试 PNG，目录前缀为 `yixing-e05-isolated-test-` 或截图夹具的 `yixing-e02-test-`；未读取真实用户数据库、照片或轨迹。

| 实际命令/组 | 结果 | 证据 |
| --- | --- | --- |
| `python -X utf8 docs/qa/E05/20261017-043244/deliver.py check-complete` → 默认 `scripts/app.ps1 -Action check` | 退出 0；112 文件格式无改动、analyze 无问题、**438/438** | [check-complete.log](./E05/20261017-043244/check-complete.log) |
| `run.py e05-final` | 退出 0，**22/22**；最终默认也包含全部 22 项 | [e05-final.log](./E05/20261017-043244/e05-final.log) |
| `run.py latest-final first-final` | E03 原样 **4/4、5/5**，退出 0 | [latest-final.log](./E05/20261017-043244/latest-final.log)、[first-final.log](./E05/20261017-043244/first-final.log) |
| `run.py original-final` | **11 通过/2 失败，退出 1**；U1 多 Scrollable 选择器原已知问题 | [original-final.log](./E05/20261017-043244/original-final.log) |
| `run.py adapted-final` | 旧纵向适配组 **13/13**，退出 0；未改原断言 | [adapted-final.log](./E05/20261017-043244/adapted-final.log) |
| `run.py cover-final race-final` | E04 两轮原探针 **1/1、2/2**，退出 0 | [cover-final.log](./E05/20261017-043244/cover-final.log)、[race-final.log](./E05/20261017-043244/race-final.log) |
| `run.py boundary-final new-final` | 原边界 **6/6**、第三轮共享刷新 **3/3**，退出 0 | [boundary-final.log](./E05/20261017-043244/boundary-final.log)、[new-final.log](./E05/20261017-043244/new-final.log) |
| `run.py e01-retry` | 原 E01 页面组单独 **13/13**，退出 0 | [e01-retry.log](./E05/20261017-043244/e01-retry.log) |

`run.py` 的定向/原探针使用 `flutter --no-version-check test --concurrency=1 --reporter expanded <原路径>`；每组 `.command.json` 和 `.exit.txt` 保存完整参数、cwd 和退出码。早期工具直接执行的命令在过程说明中列出，不能把缺少原始独立日志的会话摘要冒充日志。

| 页面、构建与检查命令 | 实际结果 | 证据 |
| --- | --- | --- |
| `deliver.py windows-final` | 退出 0；16 张、16/16 检查、Flutter 错误 0 | [最终页面证据](./E05/20261017-043244/windows-final/evidence.json) |
| `deliver.py windows-production-flow`（10 月 18 日补充） | 退出 0；18 张、18/18 检查、Flutter 错误 0；旅记实际日期/卡片入口删除后记录日由 2→1、稳定封面失效 | [真实入口页面证据](./E05/20261017-043244/windows-production-flow/evidence.json) |
| `deliver.py formal-apk` → `scripts/app.ps1 -Action apk` | 退出 0，正式 debug 构建通过；保留 SDK XML 版本提示 | [正式构建](./E05/20261017-043244/formal-apk.log) |
| `deliver.py isolated-apk` → `build-android-qa.ps1` | 退出 0，独立 appId、生产 main 的 debug 构建通过 | [隔离构建](./E05/20261017-043244/isolated-apk.log) |
| `aapt dump badging` 两包与 kernel 检查 | 退出 0，包名/新增清理符号确认 | [APK 内核核对](./E05/20261017-043244/apk-kernel-audit.json) |
| `adb devices -l` | 退出 0，无设备；未安装新包 | [设备列表](./E05/20261017-043244/adb-devices.log) |
| `git diff --check` | 退出 0；原有行尾提示保留 | [差异检查](./E05/20261017-043244/diff-check.log) |

已执行的过程结果与首次失败见 [process-notes.md](./E05/20261017-043244/process-notes.md)，不得删除或以最后一次通过覆盖。

## 页面证据

截图由 `flutter run -d flutter-tester -t test/support/e05_cleanup_preview.dart` 启动实际 Flutter 引擎，挂载正式 `YixingApp` 和生产页面；不是 golden、设计图或静态模拟页面。390×844/文字 1.0 与 360×800/文字 1.3，DPR 1，本机 Microsoft YaHei 注册为 Roboto，不复制字体。截图顶部明确标记隔离测试。

场景包括旅程确认与正常删除、事件确认与删除后待重试、注入 IO 失败、重试成功、稳定封面失效回退和空本机记录。真实页面操作、真实 SQLite 和文件操作；仅失败场景的删除函数注入 IO 异常。第二轮 16 张和最终 `windows-final` 16 张均通过，Flutter 错误为空。10 月 18 日另补 `windows-production-flow` 18 张：通过正式日期 ChoiceChip 和事件卡片的回调进入详情，删除返回后实际旅记仅剩 1 个记录日并显示“封面已失效”。初始驱动直接 push 详情不能证明旅记原入口的返回刷新，因此仅将补充这一组作为该行为的实际页面证据。没有为补充截图修改生产代码或 APK 输入。

已实际查看最终窄屏大字的旅程确认、待重试、成功、空状态、封面失效，以及 390 宽失败页；另查看真实入口删除后旅记的失效封面与单日期图。未见所查看页面溢出，长页面仍可滚动；Snackbar 可暂时覆盖底部按钮，内容可在提示消失后滚动访问。不是整图设计验收。不能把 Flutter 工具退出 0 单独当作驱动成功，须同时查看 `evidence.json` 的检查与错误。

![真实旅记入口删除后的失效封面和单记录日](./E05/20261017-043244/windows-production-flow/journal-cover-invalid-360-800-1.3.png)

## 基线、固定产物与范围核对

开工分支 `codex/b02-ios-testflight`，HEAD `26a39921539ce9571fe49dcd11b22ee92a52ac3b` 仅用于标识，实际实现基于完整未提交工作区。开工快照 `.runtime/e05-20261017-043244/before` 保存 2444 项现有文件，`baseline.json`、`git-status.txt`、`staged.patch` 和 `work-apk` 保存对应身份/暂存/工作 APK。没有从旧 HEAD 创建环境、reset、clean、stash、提交或推送。

旧 E01～E04 1881 项证据、51 项历史 APK、924 项旧固定源码另有哈希核对；合计2856项检查无变化，旧固定源码与历史清单匹配。3个开工工作 APK 备份按正式/原 androidTest 类型分别核对，见 [工作 APK 基线](./E05/20261017-043244/working-apk-baseline.json)。145项隔离源码只存在两处预期 appId/名称差异，见 [隔离源码比较](./E05/20261017-043244/isolated-source-comparison.json)。收尾通过 `audit.py` 核对所有开工文件、后端、暂存区与旧产物，实际差异见 [implementation.diff](./E05/20261017-043244/implementation.diff)。

最终源码/证据和正式/隔离 APK 保存到新的 `.runtime/e05-20261017-043244/delivery`。隔离 APK 使用生产 `main.dart`，仅 applicationId 改为 `com.yixing.app.e05qa`、名称改为“忆行E05测试”，没有预装测试记录或操作既有包。固定源码/工作源码、固定/工作 APK 和隔离源码差异由 [sources.json](./E05/20261017-043244/sources.json)、[apks.json](./E05/20261017-043244/apks.json) 及 [audit-final.json](./E05/20261017-043244/audit-final.json) 核对。截图尺寸/哈希见 [screenshots.json](./E05/20261017-043244/screenshots.json)，全部证据索引见 [artifact-index.json](./E05/20261017-043244/artifact-index.json)。

## 平台与已知限制

- Windows 自检不替代 Android/iOS 验收。10 月17日构建收尾及18日续办的 ADB 均无设备（[续办只读核对](./E05/20261017-043244/adb-resume.log)）；本轮新 APK 未安装，未启动/重置共享模拟器，未改设备数据。
- Android15 `INITIALIZATION FAILURE/start timeout` 根因、设备迁移、原生门禁与交互仍待查；另一轮 Android12 正式包首页启动不替代本轮证据。iOS/macOS 构建与设备、真机媒体权限/占用、系统回收、低版本 Android 仍未验证。
- 未确认归属、损坏/不可读日志、未知引用、平台释放失败时优先保留。部分情况需要先完成原导入恢复或重启以解除未知占用，再手动重试。不会为释放空间自动丢弃恢复现场。
- 每批最多 100 条并非严格耗时上限。每个候选重新读取有效引用并解析路径；海量媒体下的耗时和真机 IO 性能尚未测量。没有增加常驻扫描或无限启动重试。
- 占用协调覆盖本轮主 isolate 的既有媒体入口；不宣称能防止其他进程恶意替换沙盒目录的竞争。未来跨 isolate、同步或备份写入需要扩展一致性契约。文件系统操作不可事务回滚。
- E01～E04 原本地关闭范围保留，E02 稳定性观察不关闭；E06、整图、A02、I03、D06、A09 整体、E 阶段及双端范围均不因此关闭。

## 给主 Agent 的独立复审重点

1. 从入场快照对照完整工作区，确认后端/暂存区/旧证据保全；不要仅与 HEAD 比较。
2. 复核候选与有效引用的父对象条件、稳定封面关联、原件及派生路径别名和未知引用保护。
3. 验证事务提交先于不可逆文件操作，DB 失败不删，部分文件失败后元数据仍足以恢复。
4. 独立注入导入日志、权限/IO/查询故障、异常播放器释放、进行中解码、并发删除/提交及重启恢复。
5. 特别检查可信平台锚点的别名与媒体子树链接/联接的区别、游标状态不提供删除授权，以及分批成功反馈没有扩大为全库成功。
6. 独立运行默认检查和旧探针，区分 U1 原样选择器失败、旧适配与 E01/E02 稳定性观察；检查双视口实际页面、筛选/分页/滚动和失效 tripId 回退。
7. 核对最终源码与双 APK 哈希，仅将 APK 标为构建通过；平台启动/迁移/门禁和真机交互仍单独验收。

可直接转交的中文说明已放在 [handoff.md](./E05/20261017-043244/handoff.md)。主 Agent 独立复审通过之前，交付状态只能为 **“E05 待验收，待主 Agent 独立复审”**。
