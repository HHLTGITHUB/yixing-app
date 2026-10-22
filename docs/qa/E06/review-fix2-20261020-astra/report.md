# E06 第三轮 Astra 独立复审

日期：2026-10-19（客户端 UTC-8；目录编号沿用交接指定的 `20261020`）。工程 `D:\yixing-app`，分支 `codex/b02-ios-testflight`，HEAD `6cb91c1de1f273931b0c9de46876d5e2c6d914fd`。

**结论：passed。E06 Windows 本地功能范围独立复审通过，本次 E06 任务结束。** 原 P2-1/P2-2 的限定关闭保留，本轮关闭 P2-3（导出遗漏）与 P3-1（长路径恢复失败）。没有发现新的阻断功能或数据保全问题；另有下文明确列出的非阻断 P3-2 小型锚点残留。

用户最新要求为“审查如果通过，E06 任务结束，开发会话也结束”。本轮按此停止接续，不生成下一任务提示词、不创建新开发/审查聊天；`nextPromptPath=null`、`nextTaskStatus=stopped_by_user`。本结论不将 Android/iOS、E07 或 E 阶段标为完成。

## 1. 修复验收与真实闭环

**P2-3 关闭。** `local_backup_service.dart` 在同一快照事务中以内部 rowid 分批，每批 256，首批不设下界；每行先取得游标，移除内部列后按原范围排除，再交业务校验器。NULL/空/空白业务 ID 不再被 SQL 游标过滤掉；源库错误明确失败，不补造 ID、不修库、不返回缺内容的成功包。已删除内容、未选媒体与已删除父事件的媒体继续排除，业务 ID、sort_order、时间/时区和父子关联不变。内部游标不进入备份格式。

第二轮原十二项探针原样 **12/12**，四项原遗漏复现现在均在导出时拒绝，见 [second-independent.log](./second-independent.log)及 [second-independent-artifacts](./second-independent-artifacts/source-empty-trip.json)。本轮另独立验证 513 个轨迹点跨批读写，包括 rowid 的 signed 64-bit 两端、零值及反向业务 ID；按业务时间/ID 回读逐字段一致。连续 513 条未选 NULL 图片之后，末尾有效视频仍被导出，媒体排序和未选旅程隔离保持，见 [新增探针](./independent_test.dart)及 [rowid 结果](./probe-artifacts/rowid-extremes.json)、[排除后推进](./probe-artifacts/skipped-pages.json)。

**P3-1 在本轮所测 Windows 本地路径关闭。** 父锚点改用既有原子 mkdir，SQLite 打开使用同一 Windows 扩展路径。原长路径恢复探针通过，正式新增测试验证完整恢复、关闭/重开和重复目标拒绝。第三轮独立探针进一步在 278 字符目标路径完成：恢复→关闭/重新打开→现有 repository 回读→再次备份并真实保存→另一个新目录恢复→E05 删除恢复后的两份媒体。两行媒体元数据和原源照片/视频均保留，见 [long-path-lifecycle.json](./probe-artifacts/long-path-lifecycle.json)。这不是仅确认 mkdir 成功。

第一轮原十项探针原样 **10/10**，维持恢复字段、实体关联、目标认领、取消/失败/同目标互斥的既有保护。两轮原探针使用当前源码逐字节一致的新沙盒运行；固定相对输出均在沙盒内，随后复制到本轮。126 项源码/夹具前后核对一致，旧报告、失败日志和复现包未覆盖，见 [independent-origin.json](./independent-origin.json)。

正常正式闭环和四份页面保存产物均使用真实 v7 SQLite、受管理媒体目录及既有 repository。版本/清单/大小/SHA-256、有界 NDJSON、选定照片视频、删除排除、源文件错误、运行状态排除及 E05 门禁/占用回归仍成立。源绝对路径和账号/远程对象不会原样导入，不恢复 tracking_session 或采集意图，不提供覆盖/合并用户库入口。

## 2. 非阻断 P3-2 与首次失败的处理

位置：`app/lib/features/backup/data/restore_directory_claim.dart:128–141`，`release()` 中的普通长路径 `anchor.listSync`。

第三轮新增五项探针首次 **4 通过/1 失败**。失败发生在测试自身的 `parent.list().toList()`，普通 Windows 长路径枚举抛 `PathNotFoundException`，尚未执行“父目录只剩目标”断言；此时此前对未知 WAL 保全、主库不存在的断言已成立。原源码、断言和日志全部保留，见 [independent.log](./independent.log)，没有改记 5/5。

随后新增独立 [long_path_observation_test.dart](./long_path_observation_test.dart)，用扩展路径枚举实际现场，不改原探针。1 项观察检查通过，覆盖成功和冲突两种路径：287 字符目标恢复成功且日志 complete；未知 WAL 冲突明确拒绝、日志 failed、未知文件内容不变且主库未建。两种情况下都保留一个随机 `.yixing-restore-claim-*` 目录，内仅 `.restore-owner`，其 token 与本次日志一致。见 [原始观察日志](./long-path-observation.log)和 [现场结果](./long-path-observation.json)。

这说明生产的最佳努力锚点清理也受普通长路径枚举限制：**正常结束也可能保留小型归属锚点**，并非只有崩溃才会残留。没有丢记录、误覆盖、未知文件删除或把失败恢复标为成功，也不妨碍新目标重试。按既有“清理未确认时保留”的策略将其记作非阻断 P3-2，不继续扩大本轮修复；不得据此宣称长期残留空间维护已完成。未来如单独处理，可让已验证归属的锚点枚举也使用扩展路径，不能扫删未知目录。

续办时权限切换为 workspace-write，首个原十项流水线没有产生 Flutter 输出，停止工具会话后退出 1；没有确认业务测试已开始。空日志、参数和 [中断说明](./sandbox-interruption.json)保留。经自动批准的沙盒外隔离测试命令使用新组名 `old-independent-retry`，才取得 10/10。本轮没有把空日志当成功，也没有覆盖首次输出。

## 3. 本轮独立验证

执行入口：[run.py](./run.py)，完整参数/cwd、原始日志、退出码分别保存为 `.command.json`、`.log`、`.exit.txt`。默认和测试组串行运行；中断前已完成的组在续办时没有重复执行。续办 [resume-input-audit.json](./resume-input-audit.json) 确认 3,435 项入场文件未变化，126 项沙盒输入一致。

| 组/命令 | 本轮实际结果 |
| --- | --- |
| default → scripts/app.ps1 -Action check | 首次 **512/512**、退出 0，格式无变化、analyze 无问题；见 [default.log](./default.log) |
| e06 | **74/74**、退出 0；见 [e06.log](./e06.log) |
| old-independent-retry / second-independent | 原两轮 **10/10、12/12**、退出 0；见 [第一轮](./old-independent-retry.log)、[第二轮](./second-independent.log) |
| independent / long-path-observation | **4 通过/1 观察代码失败**、退出 1；另起观察 1/1、退出 0，保留小锚点限制，不改记全通过 |
| e05 / e05-independent | **22/22、原七项 7/7**，均退出 0 |
| latest / first | E03 **4/4、5/5**，退出 0 |
| cover / race / boundary / refresh | E04 **1/1、2/2、6/6、3/3**，退出 0 |
| original / adapted | 历史原样 **11 通过/2 个既有 U1 选择器失败**、退出 1；旧适配 **13/13**、退出 0，分列保留 |
| windows | **18 张、20/20 检查、Flutter 错误 0**，退出 0；四份页面保存包真实恢复 |
| pre-crash / pre-resume | 工具 0/0，实际进程退出/重启结果见下文 |
| crash / resume | 工具 2/2，早退后 DDS 未附着；实际现场结果成立，不记工具成功 |
| adb | 退出 0，无在线设备；启动 ADB daemon 后列表为空，未安装包 |
| aapt / 隔离输入核对 | 双固定包身份正确，94 项输入符合预期 appId/应用标签替换 |
| diff-check / diff-check-final | 退出 0，既有行尾提示保留 |

实现自检的默认 509/3、旧 E01 定向 13/13 后再次默认 512/512，以及更早 495/2、静态提示、数据库归属失败、长路径分阶段失败均原样保留。历史 U1 两项在多 Scrollable 选择器处失败，尚未执行后续位置断言。**本轮默认一次通过不解释旧 E01/E02 间歇失败，不关闭稳定性观察。** 本轮生产修改只有备份相关两文件，既有导入/缩略图生产与旧正式测试未改，相关独立回归通过；没有确认可归因于这次修复的新回归。

规模复跑：12,001 点、16 MiB 合成字节视频负载、19,205,742 字节容器，导出/恢复 9,103 ms；RSS 起点 223,252,480、终点 227,692,544、进程历史峰值 283,897,856，见 [scale.json](./e06-artifacts/scale.json)。合成负载不是可播放视频，不能外推单操作峰值、手机或百万点/20 GiB 限额性能。

## 4. 实际进程与页面证据

本轮驱动只使用新的自制隔离目录和本轮正常包：

- beforeCommit marker 后直接退出，不主动关闭库：PID **28404→25648**，旧日志 preparing、旧目标拒绝、回滚 0 旅程，新目标照片/视频各 1，见 [pre-commit-result.json](./pre-commit-result.json)。
- committed marker 后直接退出：PID **29512→28876**，旧日志 preparing、已提交 1 旅程保留、旧目标拒绝，新目标旅程/照片/视频各 1，见 [post-commit-result.json](./post-commit-result.json)。两条 Flutter 工具均退出 2，判断基于 marker、不同 PID、真实数据和回读，不基于工具成功码。

这些仅为 Windows 进程退出测试，不等于 Android 系统回收或 iOS 生命周期验证。

页面由原正式入口驱动重新启动 Windows 实际 Flutter 引擎，正式 YixingApp/组件/SQLite/文件服务真实执行，输出仅写本轮 `windows/`。准备暂停及保存取消/失败是明确测试注入，其他生成/保存/哈希/恢复是真实流程。router 底层 `/records` 与其上 push 的备份页分列，不误判当前组件。

390×844/文字 1.0、360×800/文字 1.3、DPR 1，本机 Microsoft YaHei 注册为 Roboto。实际查看八张：390 宽正常、含媒体成功；360 宽正常、仅元数据成功、含媒体成功、交接失败、素材缺失、空数据。中文和长保存路径正常换行，长页滚动展示结果与按钮，所看视区未见横向溢出；不扩大为七图或手机系统手势验收。行为见 [evidence.json](./windows/evidence.json)，人工范围、尺寸和哈希见 [screenshots.json](./screenshots.json)。

## 5. 工作区与证据保全

[audit-before.json](./audit-before.json) 和 [audit-after.json](./audit-after.json) 独立核对：本轮修复开工 **3,240 项**副本、固定交付 **431 项**源码/证据、实现证据索引 **229 项**、旧固定源码/证据/APK **4,021 项**保持。第三轮相对 3,435 项入场文件仅三份状态文档变化，新增材料仅在本审查目录；完整规划差异和沙盒在被忽略的 `.runtime/e06-review-fix2-20261020-astra`。

后端 `application.yml` 的并行配置变动按交接中的精确观察哈希核对，当前值和私有副本保持，本轮不输出配置值、不归因、不扩大后端验证。它不属于 E06 Flutter 构建输入。暂存区、密钥配置、其他未提交成果、旧 QA/探针/失败与固定材料均保全；未改忽略或上传范围。

正式固定 APK：`com.yixing.app`，SHA-256 `3b72ec348a310d51e7f5e453f76e90393937498cd677376972bf1ed4400ce373`；QA：`com.yixing.app.e06qa`，SHA-256 `b0ba51bd6677384c0a76a91fc962b1d84a3507eb78ff346e66399bd8ad0cc19b`。本轮只读核对工作/固定包、编译符号和 94 项隔离输入，保留原实现 debug 构建成功证据；没有重建或安装 APK。

无新依赖、SDK/Maven 升级、SQLite 迁移或格式版本变化；本轮源码差异独立从修复开工副本生成，见 [production.diff](./production.diff)。复用既有 SQLite/sqflite 与已评估 ffi，不把旧 OSV 结果当作本轮重新进行的供应链认证。

## 6. 限定完成与流程收尾

E06 的正式选择→真实可取得备份→版本/清单/大小/哈希校验→隔离 v7 库及受管理媒体→既有 repository 回读，在本轮 Windows 本地功能范围完成独立验收。P2-1、P2-2、P2-3、P3-1 的已验证范围关闭；非阻断 P3-2 小锚点残留明确保留。

Android 系统保存和 mkdir 实机调用、Android15 初始化超时根因、设备迁移/原生门禁/交互、权限/回收/真实播放占用、真机/iOS/macOS/release/签名均未新增验证；iOS 保存入口仍不启用。UNC/网络目录、任意长路径、同权限恶意进程逐原生调用抢占、真实超大磁盘耗尽及长期残留容量维护不在本轮通过范围。未加密/未签名限制保留。

E01～E05 原关闭范围及 E02 稳定性观察不扩大；E07、整图、A02、I03、D06、A09 整体、E 阶段及双端仍不关闭。已同步开发计划顶部/总览/E06 行、tracks 和 handoff；未提交、未推送。按用户最新指示结束 E06，开发会话已归档，本地接续状态设为结束，不生成下一提示词。应用层收尾结果见 [closure.json](./closure.json)。

2026-10-20 收尾补记：首次发布因原自动化配置文件不存在退出 1，见保留的 [publish.log](./publish.log)。沙盒内外复核均未找到该配置，应用查询只返回渲染卡片，未提供当前状态；故仅保留此前观察到的 PAUSED，不宣称本次重新确认暂停。未重新启用或新建自动化，本地流程已显式设置 `stopAfterCurrentTask=true`、`automaticContinuation=false`。修订发布流程记录此核验限制，业务复审结论不变。

机器结论：[review-result.json](./review-result.json)。完整证据哈希：[artifact-index.json](./artifact-index.json)。收尾验证：[finish-result.json](./finish-result.json)。
