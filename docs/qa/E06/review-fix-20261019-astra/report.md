# E06 修复后的 Astra 第二轮独立复审

日期：2026-10-19（客户端 UTC-8）。工程：`D:\yixing-app`。分支 `codex/b02-ios-testflight`，HEAD `6cb91c1de1f273931b0c9de46876d5e2c6d914fd`。本轮审查完整修复工作区，以 `.runtime/e06-fix-20261019` 的开工及交付清单为基线，没有从旧 HEAD 重建。

**结论：changes_requested，E06 继续待修复。** 第一轮 P2-1（恢复字段）和 P2-2（目标认领）的原复现已在 Windows 本地范围通过并关闭；本轮确认新增 **P2-3：源库空/NULL ID 被分页静默跳过，仍生成成功备份**。另记录 **P3-1：Windows 长路径在父锚点创建时失败**，该项单独不构成本轮阻断。生产源码、正式测试和旧证据均未修改。

## 1. 新增 P2-3：在游标过滤之前识别异常稳定 ID，避免成功备份漏数据

位置：`app/lib/features/backup/data/local_backup_service.dart:310–320`，特别是 317 行 `AND $key > ?`。导出器把初始游标设为 `''`，随后才对查出的行调用 `BackupRecordValidation.validate`。

SQLite 允许当前非 STRICT 表的 TEXT PRIMARY KEY 存在 NULL 或空字符串。`id > ''` 会排除这两类值，因此新校验器根本没有机会检查它们。选中旅程的第一次数量/状态查询也未验证该旅程的 ID；空 ID 旅程会通过查询，但在真正导出时被排除。正常应用入口生成的 UUID 不受此问题影响；触发条件是已经存在异常 ID 的旧库或损坏源库，本轮未声称当前真实用户库存在这些数据。

新增独立探针使用真实临时 SQLite、自制原件，保留导出和恢复实现，得到以下首次结果：

| 源库情况 | 导出/保存 | 实际恢复 |
| --- | --- | --- |
| 新增已结束旅程 `id=''`，明确选择该 ID | 返回 BackupArtifact，`recordCount=0`，真实保存及目标哈希校验成功 | 拒绝：旅程范围与清单不符 |
| 选中旅程新增事件 `id=''` | 返回成功包 | 源事件 3 条→恢复 2 条，无错误 |
| 选中旅程轨迹点 ID 改为 NULL | 返回成功包 | 源轨迹 1 条→恢复 0 条，无错误 |
| 所选照片 ID 改为 NULL，移除其封面以排除外键干扰 | 返回成功包 | 源媒体 2 条→恢复 1 条，无错误 |

后三项包的容器、计数和哈希全部自洽，但所选源数据已经被遗漏。第一项的正式保存函数也正常返回，因此当前页面可以显示“已导出并校验”，拿到的包却无法恢复。这违反了坏源数据明确失败、选中内容不悄然丢失的备份语义；不是 SHA-256 算法或恢复器拒绝坏包的问题。

证据：[独立源码](./independent_test.dart)、[首次原始失败日志](./independent.log)、[空旅程](./probe-artifacts/source-empty-trip.json)、[事件](./probe-artifacts/source-place_event.json)、[轨迹](./probe-artifacts/source-track_point.json)、[媒体](./probe-artifacts/source-media.json)。实际 `.yxb` 复现包保留在 `probe-artifacts/`；没有读取或修改真实用户库。

修复要求：在同一个一致性快照事务内，使选定范围中的应导出记录先经过 ID 校验，不能用分页过滤悄然去除非法主键。可以增加受范围约束的异常 ID 前置检查，或调整首批查询使非法 ID 必定被检查，但仍需保持批量读取效率。对异常源库应明确失败、不返回成功产物；不自动修库、不补造 ID、不修改 schema，不改变已删除内容和未选媒体的排除规则。补正式回归，并原样重跑本轮四项失败探针及既有兼容测试。

## 2. P3-1：Windows 长路径尚未覆盖父锚点创建

位置：`app/lib/features/backup/data/restore_directory_claim.dart:22`。`_createExclusive` 虽然为 Windows 目标 mkdir 使用扩展长度路径，但此前 `target.parent.createTempSync('.yixing-restore-claim-')` 仍以普通长路径创建父锚点。

本轮 12 项新增独立测试中的 Unicode 长路径恢复失败。另增 [分阶段诊断源码](./long_path_diagnostic_test.dart)，保留原失败探针不改：157 字符目标完整执行目录认领、媒体目录、SQLite 和 complete；305 字符目标在 `prepare` 阶段创建临时锚点时抛 `PathNotFoundException`，尚未创建目标，也尚未进入 SQLite。父目录由同一测试实际创建且存在。见 [分阶段日志](./long-path-diagnostic.log)和[结果](./long-path-diagnostic.json)。

影响是深层 Windows 目标目录恢复失败；未出现写入错误目标或伪成功。建议父锚点也使用兼容长路径的独占创建机制，或在入口明确检查并提示路径限制。该项优先级低于 P2-3，单独不作为本轮阻断；本轮不得宣称 Windows 任意合法长路径全部支持。诊断命令退出 0 只表示诊断完成，**不把首次长路径失败改记为通过**。

## 3. 第一轮问题的限定关闭与代码检查

第一轮十项探针以原绝对文件路径、原源码和原断言运行，首次 **10/10、退出 0**，见 [old-independent.log](./old-independent.log)。其固定相对输出写入新的 `.runtime/e06-review-fix-20261019-astra/sandbox`，随后复制到本轮 `old-independent-artifacts/`；第一轮目录未覆盖。125 项当前源码/夹具与沙盒副本在创建、运行前和收尾均比对一致，来源及 package 配置见 [old-independent-origin.json](./old-independent-origin.json)、[sandbox-source.json](./sandbox-source.json)。

- **原 P2-1 在恢复输入范围关闭**：文本、小数和超范围时间、空媒体 ID 均在提交前拒绝，日志 failed；不会返回不可回读的完成库。校验器按实际 v7 列集合、必填性和标量类型核对，要求有限 REAL、非空稳定 ID和 DateTime 可表示整数毫秒，并调用既有 Trip/PlaceEvent/ImageMedia/VideoMedia 读取器。正式测试验证未知时区、非 UUID 历史 ID、可空时间及全未知视频属性兼容。本轮另验证非有限 REAL 和部分视频属性拒绝。导出端分页前遗漏属于上述新增 P2-3，不能被本项关闭掩盖。
- **原 P2-2 在 Windows 本地阶段间并发范围关闭**：校验期间出现的目标不再被认领，原标记/未知文件不变，未建新库。实际 CreateDirectoryW 失败会中止认领；父锚点、根/媒体标记及日志 token 检查阻止本轮可控阶段间的替换。原子 mkdir 与 Dart 的幂等 create 不再混同。
- 正式组验证父目录/链接或联接/根/日志/未知媒体子树替换、有效数据库冲突。新增独立组另证实 `-wal`、`-shm`、`-journal` 未知文件保全；beforeCommit 丢失根归属时回滚 0 旅程，committed 丢失归属时保留已提交 1 旅程，两者都不覆盖原日志。此结论不包含同权限恶意进程在每个原生调用之间抢占替换。
- 备份格式、SQLite v7、原 E01～E05 业务、删除/导入/播放占用边界未改；`ffi 2.2.0` 仅由已锁定传递依赖提升为直接依赖，版本和发布哈希未变。本轮读取实际缓存 pubspec/LICENSE，确认官方来源、SDK 范围、无运行时依赖和 BSD 条款；原网络评估及 OSV 结果属于实现证据，本轮未重新做联网漏洞扫描。

## 4. 本轮独立命令与结果

统一入口：[run.py](./run.py)，项目根执行 `python -X utf8 docs/qa/E06/review-fix-20261019-astra/run.py <组名>`。完整参数/cwd、原始输出和退出码分别保存在每组 `.command.json`、`.log`、`.exit.txt`。默认与测试组串行执行；先前因额度中断的已完成组没有重跑或覆盖。续办时核对 3,093 项入场文件零变化、125 项沙盒一致、暂存区不变，见 [resume-input-audit.json](./resume-input-audit.json)。

| 组 | 实际结果 | 证据 |
| --- | --- | --- |
| default → scripts/app.ps1 -Action check | 首次退出 0；119 文件格式无变化、analyze 无问题，498/498 | [default.log](./default.log) |
| e06 | 原 30 + 修复新增 30，60/60，退出 0 | [e06.log](./e06.log) |
| e05、e05-independent | 22/22、原七项 7/7，均退出 0 | [正式](./e05.log)、[独立](./e05-independent.log) |
| latest、first | E03 4/4、5/5，退出 0 | [latest.log](./latest.log)、[first.log](./first.log) |
| original / adapted | 原样 11 通过、2 个既有 U1 选择器失败，退出 1；旧适配 13/13、退出 0 | [original.log](./original.log)、[adapted.log](./adapted.log) |
| cover、race、boundary、refresh | E04 1/1、2/2、6/6、3/3，退出 0 | [返回](./cover.log)、[竞态](./race.log)、[边界](./boundary.log)、[共享刷新](./refresh.log) |
| old-independent | 第一轮十项原样 10/10，退出 0 | [old-independent.log](./old-independent.log) |
| independent | 首次 7 通过、5 失败，退出 1；四项归 P2-3，一项归 P3-1 | [independent.log](./independent.log) |
| long-path-diagnostic | 1 项诊断完成、退出 0；短路径成功，长路径 prepare 失败 | [诊断](./long-path-diagnostic.log) |
| windows | 18 张、20/20 检查、Flutter 错误 0，退出 0；四份页面保存包完成真实新库恢复 | [页面证据](./windows/evidence.json) |
| pre-crash / pre-resume | 工具均退出 0；实际提交前退出/不同 PID 回读，详见下节 | [退出](./pre-crash.log)、[续读](./pre-resume.log) |
| crash / resume | 工具均退出 2（早退后 DDS 未附着），实际提交后现场成立，不能记工具成功 | [退出](./crash.log)、[续读](./resume.log) |
| adb | 退出 0，无在线设备 | [adb.log](./adb.log) |
| 固定双 APK 的 aapt/符号/构建输入核对 | 两份 aapt 退出 0，94 项隔离输入符合声明差异 | [extra-audit.json](./extra-audit.json)、[新增符号](./ffi-apk-symbols.json) |
| diff-check 与收尾 diff-check-final | 退出 0；既有行尾提示保留 | [diff-check.log](./diff-check.log)、[diff-check-final.log](./diff-check-final.log) |

新独立组没有编译/准备失败，第一次即执行 12 项，五个失败原样保留。长路径诊断另起文件，不宽化原断言。原 U1 两个失败仍是多 Scrollable 下 `scrollUntilVisible` 报 `Bad state: Too many elements`，旧适配不替代原样结果。实现自检首次 495/2、静态失败、数据库归属修复前失败和中断命令均未改写，E02 稳定性观察继续保留。

本轮正式正常包 644,566 字节，六类业务表、四类 repository 回读成立，见 [roundtrip.json](./e06-artifacts/roundtrip.json)。规模复跑 12,001 轨迹点、16 MiB 合成字节视频负载、19,205,742 字节容器，导出/恢复 8,405 ms；RSS 起点 223,223,808、终点 232,800,256、进程历史峰值 285,609,984，见 [scale.json](./e06-artifacts/scale.json)。合成负载不是可播放视频，不能外推单操作独占内存、百万点/20 GiB 或手机性能。

## 5. 真实进程中断与实际页面

本轮两个驱动均使用新的隔离根和本轮正常包；原驱动/现场保留。

- [pre-commit-result.json](./pre-commit-result.json)：beforeCommit 写 marker 后直接 `exit(75)`，不主动关闭库；PID 3420→51548，旧日志 preparing，旧目标拒绝，SQLite 回滚为 0 旅程，新目录照片/视频各 1。工具退出 0 与这些数据共同记录，不能仅从退出码判断成功。
- [post-commit-result.json](./post-commit-result.json)：committed 写 marker 后直接 `exit(76)`；PID 32248→37964，旧日志 preparing、已提交 1 个旅程保留，旧目标拒绝，新目录旅程/照片/视频各 1。两次 Flutter 工具均退出 2，原日志说明 DDS 附着失败；据 marker、不同 PID、旧数据和新回读确认时序，不虚构工具退出 0。

这些是 Windows 真实进程退出验证，不代表 Android 系统回收或 iOS 生命周期。中断锚点/失败目录未自动清理，保留可检查现场。

页面使用原生产入口驱动重新运行实际 Windows Flutter 引擎，输出仅写本轮 `windows/`。正式 YixingApp/路由/备份页面、SQLite 与文件服务真实执行；准备暂停和保存取消/失败为显式测试注入，保存目录为明确的隔离目录。四个实际页面取得的包均恢复成功，20 项检查和 Flutter 错误数组已独立核对。

视口为 390×844/文字 1.0、360×800/文字 1.3，DPR 1，Microsoft YaHei 注册为 Roboto。本轮实际查看八张：390 宽正常、交接失败；360 宽正常、媒体成功、元数据成功、交接失败、素材缺失、空数据。所看中文和长路径可换行，窄屏通过滚动展示结果/按钮，未见横向溢出；截图只代表当前视区，不扩展为整图或系统手势验收。人工范围及全部截图尺寸/哈希见 [screenshots.json](./screenshots.json)。底层 router 记录 `/records` 与其上 push 的正式备份页分列，不把该路由字段误作当前组件缺失。

## 6. 保全审计和平台限制

[audit-before.json](./audit-before.json) 确认 406 项修复交付源码/证据、205 项交付证据、双工作/固定 APK 一致；[audit-after.json](./audit-after.json) 再核对修复开工 2,922 项副本、3,613 项旧固定源码/证据/APK，均保持。本轮相对 3,093 项入场文件只有三份状态文档变化；新增材料仅位于本轮审查目录，沙盒和完整状态差异位于被忽略的 `.runtime/e06-review-fix-20261019-astra`。

未改生产源码、正式测试、第一轮报告/复现包、原 E06 实现/修复材料、后端、密钥环境变量配置、暂存区、忽略规则或上传范围。规划正文及其完整状态 diff 仍仅在本地维护。源码差异从本次修复开工副本独立生成，见 [production.diff](./production.diff)，不是从旧 E05 HEAD 推断。

本轮只读核对原修复构建的固定 APK：正式 `com.yixing.app` SHA-256 `c2cfcfc96eda14917c2619d5dbd07ab2e2bd453244b439b102e341968927f179`；QA `com.yixing.app.e06qa` SHA-256 `636eb658db0ddef7d326e3801966f12c9279a7dedb68263cd85323fe7f9f1e32`。94 项隔离构建输入仅允许 appId/应用标签替换；新增校验器、目录认领和系统函数符号存在。**本轮未重建或安装 APK，无在线设备。** 原 debug 构建成功不替代 Android 系统文档保存、mkdir 实机调用、权限/回收、真实媒体占用或设备迁移。

Android15 初始化超时根因、原生门禁、设备交互和真机范围保留；iOS 保存未实现且正式入口不启用，iOS/macOS 构建/设备、release/签名未验。超大容量与实际磁盘耗尽、任意长路径、同权限恶意进程逐调用抢占不在通过范围。备份未加密，长期中断现场空间维护限制保留。

E01～E05 原关闭范围及 E02 稳定性观察保持；不关闭 E07、整图、A02、I03、D06、A09 整体、E 阶段或双端。本轮未提交、未推送、未发消息到其他聊天、未创建新聊天。

## 7. 修复交接

请协调/实现会话修复 P2-3，处理或明确记录 P3-1，然后交付新证据再回本 Astra 会话独立复审。保留本轮五项首次失败，不修改旧探针和断言；复跑原十项和本轮新增场景、正常备份及受影响回归，输入继续基于完整当前工作区。

机器结论见 [review-result.json](./review-result.json)，证据哈希见 [artifact-index.json](./artifact-index.json)，收尾验证见 [finish-result.json](./finish-result.json)。本轮未通过，`nextPromptPath=null`、`nextTaskStatus=not_generated_review_failed`，没有生成下一开发任务提示词或启动后续开发。
