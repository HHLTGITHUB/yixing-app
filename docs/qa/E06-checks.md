> 最新第二轮复审后修复：**E06 待验收，待主 Agent 独立复审**。P2-3/P3-1 修复自检及最终证据见 [本轮报告](./E06-fix2-checks.md)，下文保留历史

> 最新修复交付：**E06 待验收，待主 Agent 独立复审**。原两项 P2 修复及补充数据库归属边界已自检，见 [本轮修复报告](./E06-fix-checks.md)。以下保留初次实现历史，不代替最新验证

# E06 本地备份导出与隔离恢复自检

状态：**E06 待验收，待主 Agent 独立复审**

本轮基于 2026-10-19 完整当前工作区，分支 `codex/b02-ios-testflight`、HEAD `6cb91c1de1f273931b0c9de46876d5e2c6d914fd`。保留最新仓库同步/密钥配置、后端及 E01～E05 既有范围，没有从旧 E05 快照重做。无提交、推送、忽略规则或上传范围变更。

## 已实现与使用方式

正式入口为“我的 → 本机记录 → 本地备份”。选择未删除的已结束旅程，分别选择照片/视频原件，然后“生成并保存备份”。未结束旅程显示禁用和先结束说明。Android 准备后调用系统保存窗口，取消不会显示导出成功；系统目标写入后须重新读取核对长度和 SHA-256。桌面适配器独占保存到页面显示的下载目录；本轮实际页面以显式隔离目录适配器测试真实保存文件。iOS 正式备份入口暂不启用。

结果显示实际字节数、MiB、保存位置和包含的媒体类型。备份未加密，页面明确提示私人文字、精确位置和媒体。照片/视频未选择时不写入对应媒体行或原件，相关封面关联被排除并在成功反馈中计数说明。选中的原件缺失、不可读、大小不符、存储写入失败均导致整次失败，不报告完整成功。

| 包含 | 排除或转换 |
| --- | --- |
| 所选有效旅程、地点事件、备忘录/评价、轨迹点及记录段、时区、毫秒时间、城市标签、稳定 ID、排序、视频属性、有效照片封面关联 | 逻辑删除旅程/事件/媒体、失效/未选素材封面、未选媒体行与文件 |
| 所选照片/视频原件，清单相对名→实体映射、大小、SHA-256 | 原设备绝对路径、owner_id、远程 object_key；恢复为本地 LOCAL、无账号归属 |
| 业务版本/更新时间等回看字段 | tracking_session、定位采集意图/运行状态、播放器占用、缩略图/封面缓存、导入日志、清理游标、配置/密钥 |

v1 `.yxb` 为非压缩顺序容器，包含清单哈希、格式/schema 版本、选择范围、文件清单和 NDJSON 元数据。逐批 256 行快照、64 KiB 文件流；不复制正在写入的 SQLite 主文件/WAL。复用 E05 导入门禁和路径占用，未结算导入日志（含 .tmp）阻止备份；媒体复制在事务外执行。上限为每批 500 旅程、10,000 文件、1,000,000 记录、20 GiB 数据、4 MiB 清单、128 KiB 单记录。具体字节布局、关联与生命周期见 [方案/格式和恢复契约](./E06/20261019-implementation/contract.md)。

## 隔离恢复方法

本轮没有开放覆盖、合并或替换用户库的页面。真实服务为 `IsolatedBackupRestore.restore(archive, target)`：只允许不存在的新目录，检查祖先链接/联接；先校验容器，再写隔离操作日志和自有文件；在新建真实 v7 SQLite 中按父子顺序事务插入，提交前验证列、主键/外键、跨旅程分段、封面和媒体映射。媒体重新绑定到新根目录的 `media/images`、`media/videos` 下 UUID 文件，可继续使用 E05 命名/归属规则。

只有 `restore-operation.json` 的 complete 状态和正常返回共同代表成功。失败保留可识别私有现场，既有库、共享原件和未知文件不删除；中断目标不被自动续用。重启使用新的不存在目录重试。重复恢复同一目标直接拒绝，包内重复 ID 事务失败，不 silently overwrite。恢复后用现有 TripRepository、PlaceEventRepository、MediaRepository、TrackingRepository 回读，不启用定位或宣称仍在采集。

重现闭环：在 `D:\yixing-app\app` 执行 `D:\yixing-tools\flutter\bin\flutter.bat --no-version-check test --concurrency=1 --reporter expanded test/e06_backup_test.dart`。全部为临时新库和自制素材，不读取用户库。设置 `E06_ARTIFACT_DIR` 可保留测试 `.yxb`、哈希与规模记录；已留存 [最终测试包](./E06/20261019-implementation/final-artifacts/synthetic-roundtrip.yxb)和 [回读核对](./E06/20261019-implementation/final-artifacts/roundtrip.json)。

## 实际验证

统一日志器为 [run.py](./E06/20261019-implementation/run.py)，在项目根执行 `python -X utf8 docs/qa/E06/20261019-implementation/run.py <组名>`；每组 `.command.json`、`.log`、`.exit.txt` 保存实际参数、cwd、输出和退出码。旧探针全部原路径运行，未改旧断言。

| 命令/组 | 实际结果 | 证据 |
| --- | --- | --- |
| `run.py default-first` → `scripts/app.ps1 -Action check` | 退出 0，首次全量 **466/466**；后续新增 2 项边界测试，故不是最终计数 | [首次默认](./E06/20261019-implementation/default-first.log) |
| `run.py e06-final` | 退出 0，**30/30** | [E06 定向](./E06/20261019-implementation/e06-final.log) |
| `run.py default-complete` | 退出 0，116 个 Dart 文件格式无变化、analyze 无问题、**468/468** | [最终默认](./E06/20261019-implementation/default-complete.log) |
| `run.py e05 e05-independent` | 退出 0，**22/22、7/7** | [E05 正式](./E06/20261019-implementation/e05.log)、[七项独立边界](./E06/20261019-implementation/e05-independent.log) |
| `run.py latest first` | 退出 0，E03 **4/4、5/5** | [日志边界](./E06/20261019-implementation/latest.log)、[创建/恢复边界](./E06/20261019-implementation/first.log) |
| `run.py original` | 退出 1，**11 通过/2 个历史 U1 选择器失败** | [原样组](./E06/20261019-implementation/original.log) |
| `run.py adapted` | 退出 0，**13/13**；与原样组分列 | [既有适配组](./E06/20261019-implementation/adapted.log) |
| `run.py cover race boundary refresh` | 退出 0，E04 **1/1、2/2、6/6、3/3** | [返回](./E06/20261019-implementation/cover.log)、[竞态](./E06/20261019-implementation/race.log)、[边界](./E06/20261019-implementation/boundary.log)、[共享刷新](./E06/20261019-implementation/refresh.log) |
| `run.py windows-final` | 退出 0，**18 张页面、20 项检查通过、Flutter 错误 0**；四个实际页面保存产物完成真实隔离恢复 | [页面证据](./E06/20261019-implementation/windows-final/evidence.json) |
| `run.py crash-second resume-second` | 提交前实际退出的探针工具退出 2（进程提前结束，DDS 未附着）；第二个进程退出 0，PID 不同、旧目标拒绝、未提交旅程 0、新目标照片/视频各 1 | [重启结果](./E06/20261019-implementation/crash-resume-second.json)、[退出日志](./E06/20261019-implementation/crash-second.log)、[重启日志](./E06/20261019-implementation/resume-second.log) |
| `run.py apk-complete isolated-apk` | 均退出 0，正式和独立 `com.yixing.app.e06qa` debug 构建通过，未安装；正式包在最后风格修正后重建 | [最终正式构建](./E06/20261019-implementation/apk-complete.log)、[隔离构建](./E06/20261019-implementation/isolated-apk.log)、[包身份/编译符号](./E06/20261019-implementation/apk-identity.json) |
| `run.py adb diff-check` | 均退出 0，ADB 无设备；差异检查无新增空白错误 | [ADB](./E06/20261019-implementation/adb.log)、[差异检查](./E06/20261019-implementation/diff-check.log) |

30 项覆盖：完整元数据/照片/视频与不同媒体选择；空选择/空数据/未结束；缺失/不可读原件与大小错误；取消、写目录故障和保存失败；未结算导入日志、清理/预览占用及记录删除并发；已删除内容、无效视频封面和运行时会话；未知格式/schema、损坏清单、截断/尾部垃圾、哈希错误、路径越界/绝对路径、重复条目、数量/容量/负大小；重算外层哈希后的重复 ID、跨旅程关联、非法运行表/删除行/绝对媒体映射；文件阶段、提交前与提交后故障现场、新服务重试及重复目标拒绝；Windows 链接/联接目标；准备文件只释放自有两文件而保留未知/用户保存文件。

规模观测为 **12,001 轨迹点、16 MiB 自制字节视频负载、19,205,742 字节容器**；定向导出+恢复 **12,524 ms**，进程 RSS 起点 174,104,576、终点 181,350,400 字节，进程历史峰值 235,479,040。见 [规模记录](./E06/20261019-implementation/final-artifacts/scale.json)。测试另核对了恢复负载哈希；该规模负载不伪装为可播放视频，正常视频闭环使用已有有来源的自制 MP4。RSS 是同一测试进程的观测，不能据此认定单操作独占峰值，更不外推真机、20 GiB 或百万轨迹性能。

## 首次失败与页面核查

- `analyze-first` 退出 1：新增代码的 10 项括号风格提示及 1 项无效非空断言；`analyze-second` 退出 1：后续新增一项括号提示、测试的冗余 import 与空 Map 类型推断。只修新增代码。
- `e06-first` 退出 1：新增测试源码中 Uint8List/List 类型和 Sqflite import 两项编译错误，尚未执行业务断言。修正后 `e06-second` 28/28，再新增两项边界后 `e06-final` 30/30。
- `default-final` 退出 1：新增源关联边界的两项多行 if 括号风格提示，静态阶段终止，未运行测试；日志保留，最终使用另名 `default-complete`。
- 首次 `crash`/`resume` 均退出 2：探针固定 Windows 路径未规范化，被恢复目标检查拒绝，没有达到退出检查点；仅修探针并使用新隔离目录，旧现场保留。第二轮在 beforeCommit 写入 PID/阶段标记后直接 `exit(75)`，不关闭数据库；Flutter 工具因 DDS 尚未附着返回 2，不能按退出码 0 记通过。第二进程的独立读取确认旧日志 preparing、SQLite 回滚为 0 旅程、旧目标拒绝和全新目录重试成功，才计作 Windows 进程中断/重启证据；本地标记在 `.runtime/e06-20261019/crash-probe-v2`。
- 原样 U1 的两项失败均为多 Scrollable 下 `scrollUntilVisible` 抛 `Bad state: Too many elements`，未执行后续位置断言；不能改记原样通过。E02 原并行稳定性观察继续保留。

Windows 以 `flutter run -d flutter-tester` 运行正式 YixingApp 路由、页面、SQLite 与文件服务。390×844/文字 1.0、360×800/文字 1.3、DPR 1，Microsoft YaHei 注册为 Roboto，不复制字体。驱动从正式“本机记录”按钮 push 备份页；证据中 router 的底层 currentConfiguration 仍标记 `/records`，图像和当前组件为其上 push 的正式备份页。

场景含正常/处理中、准备取消、保存取消、系统交接失败、仅元数据成功及封面排除提示、照片视频成功、缺失原件失败、空数据。准备等待和保存取消/失败是明确测试注入；其他读取/生成/落盘/校验/恢复为真实实现。已实际查看两种视口的正常、取消、失败、元数据与媒体成功等截图，长中文/保存路径按行换行、可滚动，未见所看内容横向溢出；滚动截图仅展示当前视区，不代表整图设计或系统手势验收。首次与最终图分别保留，不把文件存在或工具退出 0 单独当通过。

## 固定材料与范围审计

开工基线在 `.runtime/e06-20261019/before`，2680 项当前文件 SHA-256、HEAD/分支、原暂存与工作区差异、原工作 APK 均有保存。规划原文和快照只在被忽略的本地目录；没有新增可上传的完整计划差异。

最终固定源码/证据及双 APK 入口为 `.runtime/e06-20261019/delivery`；[sources.json](./E06/20261019-implementation/sources.json)、[apks.json](./E06/20261019-implementation/apks.json)、[scope-audit.json](./E06/20261019-implementation/scope-audit.json)、[fixed-audit.json](./E06/20261019-implementation/fixed-audit.json)和 [artifact-index.json](./E06/20261019-implementation/artifact-index.json)记录收尾实算结果。当前合法密钥配置/后端变化以本轮开工基线为准，不与旧 E05 当前源码哈希硬比较；旧固定副本和旧证据按原清单单独核对。

主要修改为新增 `features/backup` 三文件和 Android `BackupDocumentBridge.kt`，最小接入 `app.dart`、`main.dart`、“本机记录”页及 MainActivity；新增 `e06_backup_test.dart`。crypto 3.0.7 只提升为直接依赖，锁文件无版本升级；补充 open-source、tech-stack、三份状态与本轮 QA。SQLite v7、原 E01～E05 正式测试、后端、原生采集门禁及密钥配置保留。依赖来源、许可证/安全核对见 [依赖评估](./E06/20261019-implementation/dependencies.md)。

## 已知限制与交接

- 仅已结束旅程；不支持正在采集/暂停的混合状态快照。按用户选择省略媒体是明确范围，不宣称为全媒体备份。
- 不开放覆盖/合并现有库；隔离失败目标整体拒绝复用，保留日志/自有文件，重试须新目标。崩溃遗留准备文件不会启动扫描删除，可能占用额外空间；正常终态释放本次大准备文件，未知文件继续保留。
- 非压缩、未加密、未签名；不保证恶意重签清单的来源可信。不能重读的 Android 文档提供者按保存失败处理。桌面下载目录适配与 Android 原生系统保存交接仍须实际平台补验。
- 无在线设备，本轮不安装 APK、不读写真实用户包；Android15 初始化超时根因、旧库迁移、原生门禁、权限/回收、实际播放占用、后台与系统杀进程行为继续待验。Windows 退出探针不等于 Android 系统回收测试。
- iOS 保存能力未实现、入口不启用；iOS/macOS 构建和设备、Android 真机/其他版本、release/签名、大于本轮规模和接近容量限额的真实磁盘耗尽未验。写入错误使用可控故障/不可写路径，不填满用户磁盘。
- E01～E05 原本地关闭范围及 E02 稳定性观察保留。本轮不关闭 E07、整图、A02、I03、D06、A09 整体、E 阶段或双端平台范围。

可直接转交 [中文交接说明](./E06/20261019-implementation/handoff.md)。按用户后续要求，自检交付后另开 GPT-6 Astra / xhigh 独立审查；本实现会话不自行作出独立通过结论。
