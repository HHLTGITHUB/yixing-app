> 最新独立复审（2026-10-14）：**P2-2 追加修复通过并关闭；P2-1 本地关闭保留，E03 本地功能范围复审通过**。主 agent 默认一次 377/377、最新 4/4、原审查 5/5、历史 13/13 通过。新 APK 未安装，真机/iOS 等边界及 E02 稳定性观察保留，见 [最新独立复审](./E03-journal-review.md)。以下历史正文与失败记录保留，不作为当前未关闭状态

# E03 最新恢复日志保护追加修复自检

日期：2026-10-14。状态：**E03 待验收，待主 agent 独立复审 P2-2 的追加修复**。P2-1 在本地代码范围已由 [修复独立复审](./E03-fix-review.md)关闭，本轮保留该结论和播放器实现。原 P2-2 用例通过范围、两轮未通过报告、失败日志与固定产物保留，本报告不自行关闭剩余 P2，也不关闭 E 阶段、整图 03/04/06、A02、I03 或双端验收。未提交、未推送

## 现状核对与工作区保护

分支为 `codex/b02-ios-testflight`，HEAD 仍为 `26a39921539ce9571fe49dcd11b22ee92a52ac3b`。读取 AGENTS、开发计划、技术路线图、tracks、最新独立复审和媒体恢复代码。开工前保存当前 205 项源码/测试/相关文档、工作区 diff/status、6 个工作与历史固定 APK 哈希，并备份两份工作 APK，位于 `.runtime/e03-journal-fix-baseline-20261014`，见 [基线脚本](./E03/journal-fix-20261014/save-baseline.ps1)

本轮生产修改只有 [video_import_service.dart](../../app/lib/features/media/data/video_import_service.dart) 的恢复失败分支。新增 [e03_latest_journal_fix_test.dart](../../app/test/e03_latest_journal_fix_test.dart) 共 9 项正式回归；原 37 项正式测试及夹具保持原样。播放器、依赖、数据库 v5、原生代码、权限、页面和正常导入接口不变，没有 reset、restore、clean、stash、清库、改忽略规则或更新上传范围

本次是既有恢复契约的失败补偿修复，沿用此前评估并固定的官方 package，不增加第三方库，不提取或修改上游代码；来源、版本与许可证继续见 [E03 开源依赖说明](../open-source.md#e03-视频依赖与原生能力评估2026-10-12)。本轮不重新声明完整供应链漏洞审计

## 缺陷、方案与修复后行为

入口旧日志可能只有源路径或选择状态。保存层在本轮写入副本路径和长度后，内层局部对象发生更新，外层仍是入口快照。当原目标在提交前失效，且副本引用查询或删除不能确认时，保存层保留新日志；旧恢复 catch 却拿空 localPath 推断无需清理，再删除新日志

修复在恢复 catch 中重新读取磁盘日志，同时核对 **operationId、tripId、eventId** 与原操作一致。只有最新日志归属一致，且按其副本路径确认清理或已有引用保护之后，才清日志；原对象不再作为判断磁盘副本状态的依据。最新日志无法读取、日志属于另一操作或目标，以及引用或删除无法确认时，保留现场并继续反馈原始恢复错误，避免新的日志读取异常覆盖 target_invalid。额外日志 IO 只发生在目标明确失效的失败补偿分支，不做全目录扫描

正常引用查询可确认时仍清理本次未提交副本。清理条件恢复后，再次调用现有恢复入口即可继续结算，第三次调用返回无待恢复操作。没有增加数据迁移、新恢复入口或生产测试重置 API

新增正式回归使用真实隔离 SQLite、真实复制和日志写入，在持久副本复核阶段软删除原地点，覆盖以下范围：

- “已有源路径”与“系统 lost-data”两种起点，本轮才写入副本路径
- 每种起点分别验证正常结算、引用查询失败、文件删除失败；失败后原操作仍可继续清理
- 最新日志读取失败、另一 operationId、相同 operationId 但不同目标时，不清日志、不删除副本、不覆盖原错误
- 保留源文件、不提交无效媒体行、不重新打开选择器、失效后释放服务 busy 状态

元数据和文件删除/读取故障边界使用明确标记的替身，不能作为视频解码或系统故障实测证据。**这些是服务层故障注入**；正式 main 在 runApp 前执行恢复，本轮未把用户在启动恢复期间操作页面删除目标视为已发生的手机触发方式

## 实际验证命令与结果

证据独立保存在 `docs/qa/E03/journal-fix-20261014`，原复审的脚本、探针与日志未覆盖。正式检查与临时探针分开执行，探针原样复制并核对哈希，finally 只删除脚本创建的绝对路径副本

| 命令或检查 | 实际结果 | 证据 |
| --- | --- | --- |
| `run-probes.ps1 -Group latest -Label before` | 修复前新增原样探针 **2 通过、2 失败，退出 1**；两个起点均复现日志消失 | [修复前日志](./E03/journal-fix-20261014/before-latest.log)、[哈希](./E03/journal-fix-20261014/before-latest-hashes.json) |
| 同一脚本 `-Group latest -Label after` | 修复后原样 **4/4，退出 0**，引用未知时新路径/长度日志保留且下一次可继续清理 | [修复后日志](./E03/journal-fix-20261014/after-latest.log)、[哈希](./E03/journal-fix-20261014/after-latest-hashes.json) |
| `flutter --no-version-check test --concurrency=1 --reporter expanded`，指定 E03 导入、上一轮恢复、新日志和两项播放器回归文件 | **68/68，退出 0**，包括新增 9 项和已关闭播放器故障回归 | [定向日志](./E03/journal-fix-20261014/targeted-check.log) |
| `pwsh -NoProfile -File scripts/app.ps1 -Action check`，首次 | 格式/分析通过；**376 通过、1 失败，退出 1**；原 E02 时间轴测试 pumpAndSettle 超时 | [首次默认日志](./E03/journal-fix-20261014/default-check-initial.log) |
| `flutter --no-version-check test --reporter expanded --plain-name '时间轴日期升序、媒体真空与错误、照片点击不打开事件' test/e02_page_test.dart` | 未修改该测试，单项复跑 **1/1，退出 0**，与基线哈希一致 | [单项日志](./E03/journal-fix-20261014/e02-single.log) |
| 同一默认 `scripts/app.ps1 -Action check`，第二次单独执行 | 格式/分析通过；**377/377，退出 0**，原 368 加新增 9 项 | [最终默认日志](./E03/journal-fix-20261014/default-check.log)、[退出码](./E03/journal-fix-20261014/default-check.exit.txt) |
| `run-probes.ps1 -Group review -Label after` | 原 5 项审查探针 **5/5，退出 0** | [日志](./E03/journal-fix-20261014/after-review.log)、[哈希](./E03/journal-fix-20261014/after-review-hashes.json) |
| 同一脚本 `-Group original -Label after` | E01/E02/兼容 U1/旋转原样 **13/13，退出 0** | [日志](./E03/journal-fix-20261014/after-original.log)、[哈希](./E03/journal-fix-20261014/after-original-hashes.json) |
| `pwsh -NoProfile -File scripts/app.ps1 -Action apk` | 正式 Android debug 构建成功，退出 0 | [日志](./E03/journal-fix-20261014/apk.log) |
| `build-android-qa.ps1 -PrepareOnly` 后隔离 app 内 `flutter --no-version-check build apk --debug -t test/support/e03_android_preview.dart` | 隔离 Android debug 构建成功，退出 0 | [准备](./E03/journal-fix-20261014/qa-prepare.log)、[构建](./E03/journal-fix-20261014/qa-apk.log) |
| `device-audit.py` | 旧隔离包停止状态只读导出，库 v5、2 照片/5 视频、完整性/外键通过；媒体行、文件哈希、旧安装包和方向设置与复审记录一致 | [设备只读审计](./E03/journal-fix-20261014/device-audit.json) |
| `freeze-delivery.ps1` 与 `audit-delivery.py` | 新工作/固定 APK 与源码对应；原测试/探针、4 份旧固定 APK、118 张历史截图保留 | [固定日志](./E03/journal-fix-20261014/freeze-delivery.log)、[审计](./E03/journal-fix-20261014/delivery-audit.json) |
| `git diff --check` | 退出 0，仅既有换行符提示 | [日志](./E03/journal-fix-20261014/diff-check.log) |

最终默认结果与首次失败均保留，不能用单项或定向通过替代首次默认失败。E02 原有测试稳定性观察继续保留，本轮没有修改其等待、断言、lints 或检查脚本，也没有称已修复该超时。各次执行存在重叠，不相加为独立测试总数

## 产物、状态与验证边界

新固定产物位于 `.runtime/e03-journal-fix-delivery-20261014`，包含正式/隔离 debug APK、最终生产代码、测试、交付文档和相关脚本。工作与固定 APK 的完整大小/哈希见 [delivery-apks.json](./E03/journal-fix-20261014/delivery-apks.json)，对应源码清单见 [delivery-source-manifest.json](./E03/journal-fix-20261014/delivery-source-manifest.json)，本轮唯一生产差异见 [production-fix.diff](./E03/journal-fix-20261014/production-fix.diff)

旧 `.runtime/e03-delivery-20261012` 和 `.runtime/e03-fix-delivery-20261013` 保留。**本轮新 APK 未安装**；设备上仍为上一轮已安装隔离包，SHA-256 `992EF349005C9C5EE901A78D2F6000EFEAACD22A8E10CB2C265052A73E6C1D9F`，只读核对不表示它含有本轮修复。没有新截图或模拟器选择器/播放/后台/旋转交互，没有操作正式包或真实用户数据，118 张图片匹配仅表示历史文件保护

Windows 验证覆盖恢复服务、真实 SQLite 和文件/日志流程及故障边界；Android 范围为新 debug 构建和旧设备状态只读核对。真机、Android 24～26、权限撤销、选择期间回收、资源耗尽、iOS/macOS 编译/设备能力仍未验证；上一轮未取得有效新证据的中途暂停保持继续不计通过。未追加 Android Lint/release/签名或完整供应链审计。播放器 3 秒等待和视频 60 秒、100 MiB、1080p 仍为工程初值

开发计划顶部/总览/E03 编号行、tracks 摘要、交接和两个旧自检入口已同步：**P2-1 本地关闭范围保留，P2-2 追加修复待独立复审，E03 待验收**。下一轮复审请原样重跑本轮 4 项最新探针、原 5 项审查、13 项历史探针及默认正式检查，重点确认最新日志读取/归属保护和清理失败后的可重试性，再决定是否关闭 P2-2
