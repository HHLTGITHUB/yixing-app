# E03 日志保护追加修复后的独立复审

日期：2026-10-14。结论：**P2-2 最新日志保护遗漏在本地代码范围复审通过并关闭；P2-1 原本地关闭结论保留。E03 本地功能范围已完成，独立复审通过。** 本轮未发现本次追加修复引入的新已确认阻断问题。

关闭范围为 Windows 上可独立验证的服务、真实 SQLite、文件与日志补偿，以及既有页面/播放器回归；**新 Android APK 仅完成构建交付与产物核对，仍未安装，不能记为新包设备验收通过**。真机、Android 24～26、iOS 等边界不扩大，E 阶段、整图 03/04/06、A02、I03 或双端验收不随本次关闭。未提交、未推送。

## P2-2 关闭依据

核对 [video_import_service.dart](../../app/lib/features/media/data/video_import_service.dart) 第 373～386 行与修复前基线，生产修改仅限恢复失败分支：重新读取磁盘日志，同时匹配操作 ID、tripId 和 eventId，然后按最新副本路径执行原有引用与清理规则。入口快照只用于核对原操作身份，不再作为是否存在待清理副本的依据。

最新日志为空时不再做额外清理；日志无法读取、操作/目标不一致、引用查询失败或文件删除失败时保留现场。日志读取失败不会替换原始恢复错误。已确认结算后才清日志，后续恢复仍能按同一操作继续清理；没有新增扫描目录、迁移或全局回收规则。

上一轮 [4 项独立探针](./E03/fix-review-20261014/e03-latest-journal-probes.dart) 原样复制运行，**4/4 通过**。两个此前失败的用例均确认 `persistedNewPath=true, fileExists=true` 且 `journalPath` 为本轮新副本路径；引用条件恢复后继续清理，副本与日志最终都消失。正常引用可查的两个对照用例仍正常结算。已有源路径起点不消费 lost-data，系统丢失结果起点消费 1 次，没有重新打开选择器，原源文件保持。

新增正式 [e03_latest_journal_fix_test.dart](../../app/test/e03_latest_journal_fix_test.dart) 的 9 项回归已逐项审查并包含在默认全量中通过，覆盖两种恢复起点的正常结算、引用失败、删除失败，以及最新日志不可读、另一操作、同操作不同目标等保护。原有目标软删除、已有副本、引用保护和恢复校验后的异步失败测试也保留通过。

以上属于服务层故障注入。生产 main 在 runApp 前恢复；没有将用户在恢复期间操作 Flutter 页面删除目标称为本轮手机实测，也没有把测试元数据替身计为原生解码证据。

## P2-1 与历史回归

播放器生产文件与本轮基线一致，没有追加修改。原真实控制器故障探针再次通过：当前和下一页均有错误反馈，加载圈均为 0，创建次数仍为 1，原生 dispose 次数为 0。3 秒释放预算、超时后未知占用保护、迟到完成和重复 release 的原正式回归均包含在默认检查内通过，P2-1 本地关闭结论保留。

原 E01/E02/U1/旋转 13 项探针原样运行通过：日期仍保留在主动选择的 05-02；照片队列序列仍为 `[384, 384, 1920]`；两路返回滚动均为 1981→1981；普通及覆盖返回后的旋转错误数均为 0。本轮没有修改任何原探针或正式断言。

## 本轮独立执行结果

工作目录 `D:\yixing-app`。先独立执行默认检查，结束后才复制运行探针，避免临时文件影响 analyze。日志存于 `docs/qa/E03/journal-review-20261014`，此前实现、自检、复审与失败日志未覆盖。

| 命令或核对 | 本轮结果 | 证据 |
| --- | --- | --- |
| `pwsh -NoProfile -File scripts/app.ps1 -Action check` | **一次执行 377/377，退出 0**；格式和静态分析通过 | [默认日志](./E03/journal-review-20261014/default-check.log)、[退出码](./E03/journal-review-20261014/default-check.exit.txt) |
| `pwsh -NoProfile -File docs/qa/E03/journal-review-20261014/run-probes.ps1 -Group latest` | 原新增审查探针 **4/4，退出 0** | [日志](./E03/journal-review-20261014/latest-probes.log)、[复制哈希](./E03/journal-review-20261014/latest-probe-hashes.json) |
| 同一脚本 `-Group review` | 原首轮审查探针 **5/5，退出 0** | [日志](./E03/journal-review-20261014/review-probes.log)、[复制哈希](./E03/journal-review-20261014/review-probe-hashes.json) |
| 同一脚本 `-Group original` | 原 E01/E02/U1/旋转探针 **13/13，退出 0** | [日志](./E03/journal-review-20261014/original-probes.log)、[复制哈希](./E03/journal-review-20261014/original-probe-hashes.json) |
| `python docs/qa/E03/journal-review-20261014/audit-review.py` | 当前及固定源码 **212 项匹配**；生产差异只有视频导入服务；原 37 项测试及夹具不变 | [审计](./E03/journal-review-20261014/evidence-audit.json)、[独立差异](./E03/journal-review-20261014/verified-production.diff) |
| 新正式/隔离工作 APK 与固定 APK | 两组大小和 SHA-256 均匹配；4 份旧固定 APK 保留 | [审计](./E03/journal-review-20261014/evidence-audit.json) |
| 118 张历史截图 | 尺寸/哈希匹配，没有计作本轮新页面交互 | [审计](./E03/journal-review-20261014/evidence-audit.json) |
| 旧隔离包停止状态只读核对 | v5、2 照片/5 视频、完整性通过、外键无错误；媒体行/文件哈希/旧安装包/方向设置与上轮复审一致 | [设备审计](./E03/journal-review-20261014/device-audit.json) |
| `git diff --check` | 退出 0，仅原换行符提示 | [日志](./E03/journal-review-20261014/diff-check.log) |

默认 377 项已经包含新增 9 项正式回归及原播放器故障回归，没有将实现方 68 项定向执行记作本轮额外执行。探针运行后脚本仅移除自身创建的临时副本，最终无遗留；本轮未修改生产代码、正式测试、依赖或检查脚本。

实现方曾记录默认首次 376 通过/1 个 E02 pumpAndSettle 超时，单项及再次默认通过。这些日志继续保留。本轮默认一次通过不构成该历史不稳定已经修复的证明，E02 测试稳定性观察继续保留。

## Android 产物与平台边界

独立核对的新正式固定 APK 为 270172375 bytes，隔离固定 APK 为 270817075 bytes，位于 `.runtime/e03-journal-fix-delivery-20261014`；完整哈希见 [交付产物清单](./E03/journal-fix-20261014/delivery-apks.json)与本轮审计。当前工作 APK 和固定副本一致，固定源码也与交付清单一致。

**新包没有安装。** 模拟器 `emulator-5554` 中 `com.yixing.app.e03qa` 的 SHA-256 仍为 `992EF349005C9C5EE901A78D2F6000EFEAACD22A8E10CB2C265052A73E6C1D9F`，属于上一轮包。本轮只读核对已停止隔离包，没有启动/停止应用、覆盖安装、改变方向设置或操作正式包。旧库数据一致不能代替新包运行验证。

Windows 没有真实视频后端，本轮没有新渲染页面或新操作模拟器选择器、播放、后台、旋转。真实手机、Android 24～26、权限撤销、选择期间 Activity/进程回收、低内存、资源耗尽、iOS/macOS 编译与设备能力仍未验证。上一轮未取得有效新证据的中途暂停保持继续不计通过；原 E03 初交付的有效动态证据保留。未新增 Lint、release、签名或供应链完整审计。

## 状态同步与变更范围

已同步开发计划顶部/总览/E03 编号行、tracks 摘要及交接，并在历史自检与复审报告增加最新入口，历史正文与失败证据保留。统一状态为 **E03 本地功能范围已完成（独立复审通过），两项 P2 在本地代码范围均已关闭；新包未安装，真机/iOS 等平台范围待验**。

E01/E02 原范围和稳定性观察、E04～E07、整图、A02、I03 及双端验收均未扩大。规划仍仅本地维护，忽略规则和上传范围不变。文档更新前备份位于 `.runtime/e03-journal-review-20261014/docs-before`，本轮最终变更范围见 [scope-audit.json](./E03/journal-review-20261014/scope-audit.json)。未提交、未推送。
