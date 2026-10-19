# E05 主 Agent 独立复审

日期：2026-10-19（客户端 UTC-8）。工程：`D:\yixing-app`。角色：主 Agent。

**结论：E05 Windows 本地功能范围已完成（独立复审通过）。本轮未发现新的可确认阻断缺陷。** 验收覆盖现有事件/已结束旅程删除后的文件清理、保留规则、恢复与分批重试，以及 Windows Flutter 引擎中的生产页面反馈。Android/iOS、原 Android15 初始化超时根因、设备迁移、原生门禁与交互仍待验；不作双端或 E 阶段完成结论。

审查对象是 10 月 18 日交付的完整工作区，入口为 [原自检](../../E05-checks.md)及[原交接](../20261017-043244/handoff.md)。本轮独立读取源码、执行默认检查与旧探针，另写 7 项独立边界探针并重新运行原生产页面驱动。原自检的“待验收”属于当时交付记录，全文保留；最新状态以本报告、开发计划顶部及 tracks 为准。

## 1. 删除与文件安全结论

- `TripRepository.deleteEnded` 和 `PlaceEventRepository.delete` 都先等待原数据库事务成功，再进入清理。原删除状态限制、时钟回拨保护、重复调用规则和返回类型保留；本轮默认检查、E05 正式组与新增事件事务失败探针共同覆盖该边界。业务失败时文件保留，清理部分失败不撤销逻辑删除。
- 候选来自媒体行或同归属父事件/父旅程的删除标记。有效引用要求媒体、事件、旅程均有效，父事件与媒体所属旅程一致。稳定封面 ID 及业务行不物理删除；失效封面由现有投影回退为“封面已失效”。共享原件及被有效记录引用的派生文件保留。
- 原件限制为可信应用 support 目录中 `media/images` 或 `media/videos` 的直接子文件，并验证绝对规范路径、现有 UUID v4 命名、实际路径和子树类型。派生路径由稳定 ID、类型及现有版本规则计算。没有目录扫描、递归删除或从记录中取得任意删除目录。
- 平台目录锚点允许系统别名，锚点以下的链接/联接拒绝删除。有效引用会解析实际路径；相对、无法解析或查询失败的引用不会被当作“无引用”。正式 E05 组独立复跑了共享引用、派生引用、平台目录别名、媒体子树目录联接、未知命名和缺失幂等场景。
- 每个候选在清理前重新核对引用，并持有文件清理独占权；引用复核和该候选的文件操作在同一数据库事务内完成。文件操作不可回滚，失败以保留/待重试处理。没有把数据库回滚解释成文件已经恢复。
- 图片/视频导入日志及临时日志存在、损坏或不可确认时，整批延期。生产清理与导入共用 picker gate；未更改旧导入恢复的日志归属或补偿规则。
- 媒体提交、缩略图需求/实际任务、照片预览、视频封面任务及播放租约接入占用登记。取消界面需求不提前释放运行中工作的占用；播放器释放失败继续保留未知占用。新增探针另验了取消后的预览解码及视频封面生成，最终文件状态符合保留/重试契约。
- SQLite 仍为 v7；本轮实现没有新增迁移、依赖、原生门禁或同步字段变更。既有锁定依赖与来源说明保留，见[原开源评估](../20261017-043244/open-source.md)。复审没有新增应用功能或第三方依赖。

本轮根据实现开工快照重新生成的生产差异保存在 [production.diff](./production.diff)。新增生产文件为 `local_media_cleanup.dart` 与 `media_file_access.dart`；其余影响集中在删除入口、媒体占用、启动注入及反馈页面。

## 2. 主 Agent 新增独立探针

源码：[independent_test.dart](./independent_test.dart)。结果：[independent.log](./independent.log)，首次 **7/7，通过，退出 0**；没有准备、编译或断言失败后改断言的过程。

仅复用正式测试的临时目录、SQLite 与种子数据构造，场景和断言独立编写。所有删除均作用于新建的 `yixing-e05-isolated-test-` 临时目录、自制字节或已有明确测试图片；未使用真实用户记录。

| 独立场景 | 观察与断言 |
| --- | --- |
| 事件 UPDATE 事务失败后重试 | SQLite trigger 阻止提交时文件删除调用为 0；撤掉故障后原件清理；媒体与旅程行完全保持，事件仅删除/更新时间变化 |
| 105 条已删候选及游标前新增候选 | 第一批成功 99、失败 1，第二批成功 5 仍报告前批失败；另一旅程的低 ID 媒体在第一批后被删除，下一轮覆盖；最终 106 个文件均清理且 106 行媒体元数据保留 |
| 损坏游标 | 负数计数导致游标重建；只删已删除记录文件，有效旅程媒体保留 |
| 日志路径为目录 | 不能作为“无日志”放行；文件保留，移除测试目录后显式重试成功 |
| 预览取消但实际解码未结束 | 清理返回待重试且原件存在；实际解码完成后迟到像素不交付，随后清理成功 |
| 视频封面需求释放但任务未结束 | 原件保持占用；任务完成后真实缓存文件与 marker 已形成，再次清理删除原件、封面和 marker，无迟到重建 |
| 两个范围并发删除 | 暂停第一个文件操作时第二个文件存在；恢复后两个删除各自结算，文件均删除、删除标记均保留，最后结果为第二批 |

视频封面探针延迟的是注入的 `VideoPlatform`，返回自制 PNG，使用真实生产缓存写入和文件清理；它验证 Dart 占用与缓存时序，不代表 Android/iOS 原生解码已实测。105/106 条场景验证分页及失败反馈，不是海量媒体性能认证。

## 3. 独立验证命令和实际结果

执行入口：[run.py](./run.py)。默认与各探针组串行运行；各组 `.command.json`、`.log` 和 `.exit.txt` 保存完整参数、cwd、原始输出和退出码。Flutter cwd 为 `D:\yixing-app\app`，SDK 使用项目脚本原有的 `D:\yixing-tools\flutter`。

| 命令或组 | 本轮实际结果 | 证据 |
| --- | --- | --- |
| `python -X utf8 docs/qa/E05/review-20261019/run.py default` → `scripts/app.ps1 -Action check` | 首次 **438/438**，退出 0；112 文件格式 0 改动，静态分析无问题 | [default.log](./default.log) |
| `run.py e05` | 原正式组 **22/22**，退出 0 | [e05.log](./e05.log) |
| `run.py independent` | 新独立组 **7/7**，退出 0 | [independent.log](./independent.log) |
| `run.py latest first` | E03 最新日志 **4/4**、原审查 **5/5**，退出 0 | [latest.log](./latest.log)、[first.log](./first.log) |
| `run.py original` | **11 通过/2 失败**，退出 1；原 U1 选择器失败 | [original.log](./original.log) |
| `run.py adapted` | 旧纵向适配组 **13/13**，退出 0 | [adapted.log](./adapted.log) |
| `run.py cover race` | E04 已显示封面 **1/1**、双向竞态 **2/2**，退出 0 | [cover.log](./cover.log)、[race.log](./race.log) |
| `run.py boundary refresh` | E04 六项边界 **6/6**、共享刷新 **3/3**，退出 0 | [boundary.log](./boundary.log)、[refresh.log](./refresh.log) |
| `run.py windows` | 独立重生成 **18 张**，**18/18** 场景检查通过、Flutter 错误 0，退出 0 | [evidence.json](./windows/evidence.json)、[windows.log](./windows.log) |
| `run.py adb` → `adb devices -l` | 退出 0，**无设备** | [adb.log](./adb.log) |
| `extra_audit.py` → 两份固定包 `aapt dump badging` | 均退出 0，包名分别为 `com.yixing.app`、`com.yixing.app.e05qa` | [extra-audit.json](./extra-audit.json) |
| `run.py diff-check` → `git diff --check` | 退出 0；既有 LF/CRLF 提示保留 | [diff-check.log](./diff-check.log) |

定向/独立探针使用 `flutter --no-version-check test --concurrency=1 --reporter expanded <原路径>`。旧探针原字节读取，没有临时复制到正式测试目录或改写旧断言。U1 两项均在 `scrollUntilVisible` 的多元素选择器处报 `Bad state: Too many elements`，尚未执行位置断言；与旧适配组结果分列，不据此宣称原样组全通过。

一次默认全通过不关闭 E01/E02 历史并行稳定性观察；原实现首次 415/1、433/2、静态失败、夹具失败，以及历史未通过报告均保留。

本轮收尾索引脚本首次因提前检查其尚未生成的 `artifact-index.json` 而退出 1，记录见 [finish-first.log](./finish-first.log)。仅调整该生成文件的检查顺序后重跑；其他报告链接及工作区保全校验保留。这是证据整理脚本的问题，不计为业务测试失败，也没有通过修改业务断言解决。

## 4. 实际页面复核

独立重跑原生产入口驱动 `e05_production_flow_preview.dart`，输出写入本轮 `windows/`，原驱动及原截图不变。运行的是 Windows `flutter-tester` 实际引擎与生产 `YixingApp` 页面，使用隔离真实 SQLite、文件操作和自制素材；IO 失败场景仅注入删除错误。

双视口为 390×844/文字 1.0 与 360×800/文字 1.3，DPR 1。本机 Microsoft YaHei 注册为 Roboto，未复制字体；截图顶部标有隔离测试。两组均覆盖旅程确认/删除、事件确认/删除待重试、旅记失效封面、清理失败/成功、历史封面回退和空本机记录。

本轮逐图查看 9 张：窄屏大字的旅程确认、事件确认、旅记封面失效、清理失败、清理成功、空本机记录；390 宽的旅程确认、事件删除后旅记、历史封面失效。所查看图中未见溢出，长页面可滚动；SnackBar 暂时遮住部分底部内容的现象保留，不把全页面所有元素同时可见作为结论。

旅记通过正式日期/卡片回调进入事件详情，删除返回后显示 **1 个记录日**与**封面已失效**；驱动内核对其从 2 日降为 1 日。正式页面测试另验证搜索、杭州城市筛选、第二页、滚动位置和目标外记录保持。本轮没有整图视觉或平台手势验收。

截图哈希、尺寸见 [screenshots.json](./screenshots.json)，场景断言和 Flutter 错误见 [evidence.json](./windows/evidence.json)。

## 5. 工作区、固定产物与历史证据保全

入场完整 Git 工作区身份见 [workspace-before.json](./workspace-before.json)，暂存区二进制 diff 见 `staged-before.patch`。三份状态文档修改前副本在 `status-before/`，本轮状态变化见 [status-update.diff](./status-update.diff)。

- 入场 [audit-before.json](./audit-before.json) 独立复算 **399 项**交付源码/证据：当前文件、固定副本、清单 SHA-256 全部一致。收尾 [audit-after.json](./audit-after.json) 中只有三份状态文档的当前文件随本次结论更新；399 项固定副本保持，其他 396 项当前文件保持。
- 原 **2856 项**旧证据、旧固定源码和历史 APK 独立复算无变化；旧失败与旧构建记录保持。原交付 artifact-index 的 **193 项**证据另在收尾复算，全部一致。
- 两份固定 APK 与对应工作 APK 均与原清单一致。正式 SHA-256：`379d6f8035bb0a7d483b62ce1437461a5c5e460c873f7d87253926ec2d7244f2`；独立 QA：`e733ea8006961b52d05307bd8aaccfd464896d9775d7355e40512cdd11fb7e29`。
- [额外审计](./extra-audit.json) 独立核对 **145 项隔离构建输入**，只允许 applicationId 和应用标签两处预期替换，全部符合。包名通过本轮 aapt 读取确认；原正式/QA debug 构建成功日志与固定包身份对应。
- 实现开工 **2444 项**基线再次比较，原已有文件变化限制在声明的 12 份生产文件及 3 份状态文档。后端、旧正式测试、数据库迁移、依赖/native 文件保持开工状态；实现开工暂存区及本轮入场暂存区都保持。
- 本轮只新增本目录下的复审报告、探针、脚本和证据，并修改 `开发计划.md`、`conductor/tracks.md`、`docs/agent-handoff.md` 的本次状态。没有修改生产代码、正式测试、原交付证据、忽略规则或上传范围。

本轮没有从旧 HEAD 重建工程，没有提交、推送、reset、clean、stash、APK 构建/安装或向其他聊天发消息。完整本轮证据索引见 [artifact-index.json](./artifact-index.json)。

## 6. 保留边界与后续使用

- Android debug 仅保留原实现的双包构建通过和本轮身份核对结论；本轮无在线设备，未安装/启动候选包。Android15 `INITIALIZATION FAILURE / start timeout` 根因、设备旧库迁移、原生门禁、交互及原启动待查范围继续保留；另一轮 Android12 正式包首页启动不能替代本轮候选包验收。
- Android 真机/iOS、系统权限与回收、实际媒体占用、低版本 Android、iOS/macOS 构建/设备、release/签名尚未覆盖。
- 未确认路径/引用、未结算导入日志或未知播放器释放时，保留文件是既定行为；可在原导入恢复或重启后，从“本机记录”分批重试。每批最多 100 条不是全库清空或严格耗时承诺。
- 每候选重新读取有效引用并做文件路径核对；海量媒体和真机 IO 性能未认证。占用协调针对当前主 isolate 的既有入口，不证明跨进程恶意目录替换安全。未来 E06/G 增加文件写入/引用/恢复时必须单独扩展一致性验证。
- E01～E04 原关闭范围保留，E02 稳定性观察不关闭。**E06、整图、A02、I03、D06、A09 整体、E 阶段及双端平台范围均未关闭。** 本次只关闭 E05 的 Windows 本地功能验收。
