# E06 Astra 主 Agent 独立复审

日期：2026-10-19（客户端 UTC-8）。工程：`D:\yixing-app`。审查基线：`codex/b02-ios-testflight`，HEAD `6cb91c1de1f273931b0c9de46876d5e2c6d914fd`，完整当前未提交工作区。

**结论：changes_requested，E06 待修复，本轮独立复审未通过（2 项 P2）。** 默认与既有回归通过不能关闭下述恢复输入和目标归属缺陷。本轮只新增审查材料、同步三份状态文档；生产源码、正式测试和原交付证据未改。修复交由协调会话处理，之后必须原样重跑本轮失败探针并重新独立复审。

## 1. 必须修复的问题

### P2-1：按列校验恢复字段，不能把不可回读的数据库标为 complete

位置：`app/lib/features/backup/data/local_backup_service.dart:593–599`，后续插入及完成标记在同一 `restore` 中。

现有检查只保证键集合与 SQLite 列一致、值属于 `null/String/num`，未按列约束类型、必填稳定 ID 或可回读的毫秒范围。SQLite 非 STRICT 表的 INTEGER 列会接受文本和小数，TEXT PRIMARY KEY 也可接受 NULL；外键和 `PRAGMA foreign_key_check` 不能替代这些校验。

独立构造四个重新计算清单、元数据和文件哈希的测试包，均先通过 `BackupContainer.read`。恢复全部正常返回并写 `state=complete`，随后现有 repository 回读失败：

| 仅修改的业务值 | 恢复结果 | 现有回读结果 |
| --- | --- | --- |
| `trip.started_at = "not-a-time"` | 返回新库，complete | `TripRepository.listEnded()` 抛 String→int 类型错误 |
| `trip.updated_at = 1000.5` | 返回新库，complete | 同上，double→int 类型错误 |
| `trip.started_at = 8640000000000001` | 返回新库，complete | `DateTime` 毫秒超限 RangeError |
| 照片 `media.id = null`，同时移除其封面并更新记录数 | 返回新库，complete | `MediaRepository.listImages()` 报“照片读取失败，请重试” |

影响：损坏或自行构造的包可以通过所有哈希校验并被认作恢复成功，却不能完成承诺的 repository 回读。SHA-256 不提供来源认证这一限制，不能使接受非法内层字段成为成功恢复。

修复要求：在事务提交之前按实际 v7 列和现有领域读取契约校验必填/可空、整数/实数/文本、稳定 ID、时间可表示范围等；必要时通过现有转换器验证读取安全。保持历史允许的未知时区和可空字段，不迁移/清洗用户库，不擅自增加与旧数据不兼容的业务规则。四个坏包必须拒绝，不能产生 complete；正常包及原 E01～E05 回归仍须通过。

证据：[独立探针源码](./independent_test.dart)、[首次原始日志](./independent.log)、[文本时间](./probe-artifacts/trip-time-text.json)、[小数时间](./probe-artifacts/trip-time-fraction.json)、[超限时间](./probe-artifacts/trip-time-out-of-range.json)、[空媒体 ID](./probe-artifacts/media-null-id.json)。同目录保留四份实际 `.yxb` 输入。

### P2-2：长时间校验后必须重新确认恢复目标的独占归属

位置：`app/lib/features/backup/data/local_backup_service.dart:532–537`；前一次 `_checkTarget` 在 526 行，二者之间要完整读取、哈希校验整个包。

`Directory.create()` 遇到已经存在的目录不会自动失败，当前代码却立即设置 `ownsTarget=true`，随后 `writeAsString` 覆盖 `restore-operation.json`。目标在第一次检查时不存在，并不代表完整容器校验结束后仍由本次操作独占。静态 `_active` 仅阻止当前 isolate 内的恢复调用，不能证明目录的文件系统归属。

独立探针在真实源文件第一次 `open` 前建立可控屏障：此时目标预检已经结束，由另一个操作创建目标目录、写入 `restore-operation.json = existing-owner-marker` 和 `unknown.txt = keep`，然后继续实际文件读取和实际恢复。结果：恢复正常返回，已有标记被替换成 complete，目标中新增 `yixing.db`；未知文件仍保留。因此“仅使用不存在的新目录、既有目标不写入”的承诺已被确定性打破。探针没有改生产代码，也没有模拟数据库或文件写入结果。

修复要求：把归属认领做成可以确认独占成功、且不会覆盖既有目标/标记的操作；在开始写入前重新检查目标及祖先身份，无法确认即拒绝。可以调整为独占创建的私有恢复目录再安全交付，但应明确 API 和失败现场规则。不能仅凭幂等 `Directory.create()` 设置所有权，也不能在没有归属的目标里写 failed 标记或执行清理。保留本探针；补足目标/祖先被替换及并发占用边界。

证据：[独立探针源码](./independent_test.dart) 中“初次检查后出现的目标目录”场景、[原始失败](./independent.log)、[实际标记覆盖结果](./probe-artifacts/target-appeared.json)。测试只操作临时自制目录，没有触及用户数据库。

## 2. 独立执行结果

统一入口为 [run.py](./run.py)，在项目根执行 `python -X utf8 docs/qa/E06/review-20261019-astra/run.py <组名>`。每组保存 `.command.json`、完整 `.log`、`.exit.txt`；组间串行执行，未修改或复制旧断言来消除失败。

| 组/命令 | 本轮结果 | 证据 |
| --- | --- | --- |
| `default` → `pwsh -NoProfile -File scripts/app.ps1 -Action check` | 首次退出 0；116 文件格式无变化、analyze 无问题、468/468 | [default.log](./default.log) |
| `e06` | 30/30，退出 0 | [e06.log](./e06.log) |
| `e05`、`e05-independent` | 22/22、原七项独立边界 7/7，退出 0 | [e05.log](./e05.log)、[e05-independent.log](./e05-independent.log) |
| `latest`、`first` | E03 4/4、5/5，退出 0 | [latest.log](./latest.log)、[first.log](./first.log) |
| `original` | 11 通过、2 个历史 U1 选择器失败，退出 1 | [original.log](./original.log) |
| `adapted` | 既有适配 13/13，退出 0 | [adapted.log](./adapted.log) |
| `cover`、`race`、`boundary`、`refresh` | E04 1/1、2/2、6/6、3/3，退出 0 | [返回](./cover.log)、[竞态](./race.log)、[边界](./boundary.log)、[共享刷新](./refresh.log) |
| `independent` | 首次 5 通过、5 失败，退出 1；四个字段失败归 P2-1，一个目标归属失败归 P2-2 | [independent.log](./independent.log) |
| `windows` | 退出 0；18 张实际页面、20/20 检查、Flutter 错误 0 | [evidence.json](./windows/evidence.json)、[windows.log](./windows.log) |
| `crash`、`resume` | 两个 Flutter 工具均退出 2（进程结束后 DDS 无法附着）；实际现场和第二 PID 结果见下文，不记工具成功 | [crash.log](./crash.log)、[resume.log](./resume.log) |
| `adb` | 退出 0，无在线设备 | [adb.log](./adb.log) |
| 两份固定 APK 的 `aapt dump badging` | 均退出 0；包身份及 E06 Dart/native 符号匹配 | [extra-audit.json](./extra-audit.json) |
| `diff-check` | 退出 0，既有 LF/CRLF 提示保留 | [diff-check.log](./diff-check.log) |

历史原样的两个失败都是 `scrollUntilVisible` 的多 Scrollable 选择器报 `Bad state: Too many elements`，未执行后续位置断言，与旧适配 13/13 分列。新增独立探针首次即完成编译并执行十项业务断言；失败后未改探针、断言或生产代码，也未用重跑成功覆盖失败。

独立通过的五项新边界分别是：原件哈希后同长度内容变化必须拒绝且可重试；文件落盘后取消保留 failed、事务内旅程 0 行、新目录重试；两个服务实例同目标互斥；声明记录数不符导致回滚；哈希正确的超长单行在提交前拒绝。只复用了原正式测试的隔离库/自制媒体夹具，包重写、时序及断言独立编写。

E06 正式组本轮实际取得 644,566 字节完整包，校验后恢复六张业务表并从四类现有 repository 回读，见 [roundtrip.json](./e06-artifacts/roundtrip.json)。规模复跑为 12,001 点、16 MiB 自制字节负载、19,205,742 字节容器，导出/恢复 10,625 ms；RSS 起点 224,808,960、终点 230,510,592、进程历史峰值 285,745,152，见 [scale.json](./e06-artifacts/scale.json)。不将合成负载称为可播放视频，也不外推到容量上限、单操作峰值或手机性能。

## 3. 提交后真实进程中断

本轮新增 [post_commit_crash.dart](./post_commit_crash.dart)，使用本轮正式测试生成的包和新的 `.runtime/e06-review-20261019-astra/post-commit-crash`。在 `committed` 检查点、写 complete 之前保存阶段/PID，然后直接 `exit(76)`，不主动关闭数据库。第二个进程读取现场、拒绝旧目标，并在新目录恢复后用 Trip/Media repository 回读。

[post-commit-result.json](./post-commit-result.json) 显示：退出 PID 57252，重启 PID 60184；旧日志仍为 preparing、已提交的 1 个旅程保留；重复目标拒绝；新目录旅程/照片/视频各 1。两次 Flutter 工具均因进程早于 DDS 附着结束返回 2；本轮据落盘 marker、不同 PID、现场数据与新恢复结果确认这些行为，不声称工具退出 0，也不将其当 Android 系统杀进程验证。收尾脚本独立检查结果字段及 marker，见 [finish-result.json](./finish-result.json)。

原实现的 beforeCommit 进程退出证据原样保留，只作为历史材料；本轮未用它代替新的提交后检查。

## 4. 正式页面与保存闭环

重新运行原 `page_preview.dart`，输出仅写本轮 `windows/`。实际 Windows `flutter-tester` 引擎、正式 `YixingApp` 路由/组件、SQLite 和文件服务；页面从“本机记录 → 本地备份”进入。底层路由记录仍为 `/records`，当前 push 的组件和截图均为正式备份页。准备等待、保存取消/失败由测试适配器明确注入；实际备份、目录保存、目标重读校验及四份页面产物的新库恢复是真实执行。

390×844/文字 1.0 与 360×800/文字 1.3，DPR 1，Microsoft YaHei 注册为 Roboto，不复制字体。20 项检查均通过，18 张图，Flutter 错误数组为空。实际查看九张：390 宽正常、保存取消、含媒体成功；360 宽正常、含媒体成功、仅元数据成功、交接失败、原件缺失、空数据。所看页面的中文、长路径和容量提示换行正常，未见横向溢出；窄屏长页通过滚动到按钮/结果，截图只代表当前视区。未将这批页面验证扩大为七张设计图或平台手势验收。文件、尺寸、哈希和人工核查范围见 [screenshots.json](./screenshots.json)。

源码核对：Android 通过 ACTION_CREATE_DOCUMENT 接收 `content://` 目标，后台流式复制、重读长度/SHA-256 后返回成功，取消返回 null；当前锁定 path_provider_android 2.3.1 的 applicationSupport 实际映射到 `Context.filesDir`，与桥接允许根一致。这里只完成代码检查；桌面页面使用显式隔离目录适配器，没有以它冒充 Android ContentProvider 或真实 Downloads 目录实测。

## 5. 范围、依赖和原成果保全

- 入场 [workspace-before.json](./workspace-before.json)、[audit-before.json](./audit-before.json) 确认 HEAD/分支及完整工作区；354 项交付源码/证据的当前文件和固定副本一致，双工作/固定 APK 一致，157 项实现证据一致。入场核对 3,255 项旧证据/固定源码；收尾另外纳入 E05 双固定 APK，共 3,257 项旧材料核对。
- [audit-after.json](./audit-after.json) 以本轮入场清单核对：仅 `开发计划.md`、`conductor/tracks.md`、`docs/agent-handoff.md` 随复审结论变化，生产/正式测试/后端/旧 QA/固定材料/暂存区保持。开工 2,680 项快照及副本也再次核对；原 11 份声明范围内变化保留，未拿旧 E05 当前源码哈希误判 10 月19日合法配置和后端变化。
- 正式 APK SHA-256 `2f7a71400f3e6401cf2ef98d8f46d350a5c5cde4dcc02bfb3e4b0a0123089ddd`；独立 QA `123d6eb72a984ccb03e86786745e0a4b0b07bf5df21f041d3741ae47754c75f5`。本轮只读核对包名 `com.yixing.app` / `com.yixing.app.e06qa` 及符号。92 项隔离构建输入只存在预期 appId/应用标签替换。原构建成功日志保留，本轮没有重建或安装 APK。
- E06 生产差异独立从这次开工副本生成：[production.diff](./production.diff)。新增模块及路由/启动/本机记录/原生活动接入符合声明范围；未修改 SQLite v7、原生 TrackingStore 门禁、服务端或密钥环境变量配置。
- `crypto 3.0.7` 仅从传递依赖提升为直接依赖，锁文件版本/包哈希不变；本轮读取实际缓存 pubspec/LICENSE，确认为已有 Dart 官方包及 BSD 条款，复用流式 SHA-256，没有新解析包或新依赖。原 GitHub/官方方案比较和定向 OSV 响应见 [实现依赖评估](../20261019-implementation/dependencies.md)，本轮未重新联网运行漏洞库扫描，不作新增供应链认证。
- 三份状态文件修改前副本和完整状态差异保存在被忽略的 `.runtime/e06-review-20261019-astra`，不新增可上传的规划全文或差异，不改变忽略规则/上传范围。审查证据索引见 [artifact-index.json](./artifact-index.json)。未提交、未推送、未向其他聊天发消息。

## 6. 限定结论与修复交接

正常导出/保存/新库恢复/现有回读在本轮 Windows 测试和实际页面中成立；不可信业务字段与目标归属两项缺陷阻止 E06 Windows 本地功能整体通过。按上述两项修复后，保留全部首次失败，增加对应正式回归，再原样重跑本轮十项独立探针、默认检查与受影响回归；不得通过宽化断言或关闭完整性检查消除失败。

Android debug 构建仅保留原实现的构建证据和本轮身份核对。ADB 无在线设备，Android 系统保存实际交接、取消/读回、权限/回收/播放占用、Android15 初始化超时根因、设备迁移/原生门禁/交互均未验。iOS 保存未实现且正式入口不启用，iOS/macOS 构建/设备、release/签名及超过本轮规模的真实磁盘耗尽也未验。崩溃残留准备文件不自动扫描清理的既有空间限制保留。

E01～E05 原关闭范围及 E02 稳定性观察保留；不关闭 E07、整图、A02、I03、D06、A09 整体、E 阶段或双端。机器结论见 [review-result.json](./review-result.json)。由于本轮未通过，`nextPromptPath=null`，不生成下一任务提示词、不启动下一开发会话。协调会话修复后再安排 Astra 独立复审。
