# E04 封面修复第二轮独立复审

日期：2026-10-16（客户端 UTC-8）。工作区：`D:\yixing-app`

**结论：E04 继续待修复，本轮独立复审未通过。上轮“已显示封面后离页缺失再返回”的原样探针已通过，确认这一场景得到修复；但 P2-1 在进行中缓存请求跨刷新复用时仍有残留，不能完整关闭。Android 15 隔离包初始化超时继续待查，本轮无设备，没有新启动、迁移或原生门禁运行证据。**

主报告输入为 `docs/qa/E04-fix-checks.md`，交付源码/APK 为 `.runtime/e04-fix-20261015/delivery`。本轮独立执行验证，不将开发自检当验收；未修改生产源码、正式测试、旧/本轮开发交付证据或固定产物。复审证据仅写入本目录，另按项目约定同步三份任务状态文档并保存修改前副本。未构建/安装 APK，未提交、未推送，也未向开发聊天发送工具消息。

## 1. P2-1 残留：新投影仍会共用刷新前正在处理的文件状态

定位：`app/lib/features/journeys/presentation/journey_cover.dart:19` 的 `ObjectKey(item)`；关联行为在 `app/lib/features/media/data/thumbnail_cache.dart:115–139` 的进行中请求去重、`:289` 原文件 stat、`:309` 返回先前计算的 `originalMissing`。

`ObjectKey` 确实能使新查询投影替换子 `PhotoThumbnail`，本机 Flutter framework 的实现按对象身份比较，普通重建和追加分页可继续复用。问题是替换 Widget 不等于完成刷新后的文件校验：`ThumbnailCache.get` 仍按同一媒体 ID/path/specification 复用 `_pending` 的 Future。旧请求在异步解码前读取文件状态，新投影的新请求可能接上同一 Future；即使旧需求正确释放，迟到结果仍带着刷新前的状态。

独立生产页探针：[page_both_test.dart](./page_both_test.dart)，原始结果：[page-both.log](./page-both.log)，退出 1，**0 通过/2 失败**。另一个先行单方向生产页探针：[page_race_test.dart](./page_race_test.dart)、[page-race.log](./page-race.log)，0/1，同样确认缺失方向。二者是同一残留缺陷，不重复计为多项 P2。

复现步骤：

1. 在隔离 SQLite 中保存稳定照片封面，预生成真实有效缩略图。
2. 进入生产 `JourneyListPage`，让现有缓存执行真实文件读取与解码；探针仅将第一次真实解码后的交付时刻暂停，保留进行中任务，不伪造 `originalMissing` 返回值。
3. 在旧任务仍进行中时删除原图，或在原图原本缺失时恢复原文件。
4. 调用生产 `RefreshIndicator.onRefresh`，确认 SQL 已产生新 `TripHistoryItem`、新需求已创建、旧需求已释放；同一投影的普通重建没有新增需求。
5. 放行旧任务，等待页面稳定，再对照执行第二次刷新。

| 刷新前已发生的文件变化 | 首次新投影刷新结果 | 旧任务完成后再刷新对照 |
| --- | --- | --- |
| 原图由存在变为缺失 | 缺失提示 0，应为 1 | 提示 1，正确 |
| 原图由缺失恢复 | 缺失提示 1，应为 0 | 提示 0，正确 |

两项日志均明确记录 `新投影=true`、`旧需求释放=true`、`共用Future=true`。封面关联始终保持原媒体 ID。所有控制断言和第二次刷新对照均通过，失败点是首次刷新最终提示仍过期；没有超时或夹具准备失败混入这两项生产页结果。

用户影响：在慢文件读取、缓存校验/解码或请求尚未结束时主动刷新，文件状态的变化可能仍不反映在界面；需要额外再次刷新才能正确显示。这个探针是 Windows 服务/组件层的确定性竞态验证，不声称已经在 Android 真机测得出现频率。

**修复要求：明确刷新应获得刷新后的文件状态校验结果，不能仅靠替换 Widget 或重新登记需求保证新鲜度。** 允许复用有效像素/缓存与同代请求，但不能将更早一代已采样的文件状态直接作为新刷新最终结果。保留稳定媒体 ID、缺失不自动改选/清除、同投影普通重建/追加分页不重复读取及可释放需求。如何隔离旧任务或重验由实现方选择，本轮不替代实现方修改缓存或生产代码。

这是 E04 封面刷新契约的残留边界；原 E02 的普通预览、旋转、释放和既有关闭范围不因本项重新扩大。

## 2. 原修复效果与其他审查结果

- 上轮 `review-20261015/cover_return_test.dart` **原样 1/1 通过**：[cover.log](./cover.log)。返回提示现在为 1，完整重建对照也为 1，确认已有像素的普通返回场景已修复，不抹去这一改进。
- 唯一生产变化是 `JourneyCover` 为子组件增加 `ObjectKey(item)` 及中文说明。`PhotoThumbnail`、`ThumbnailCache`、媒体导入/日志/播放器、SQL、v7 结构、城市契约与原生门禁均与修复入场基线一致。
- 三个调用侧读取时创建新投影，历史追加分页保留既有列表项，普通重建保留对象身份；修复方案在旧请求已经完成的条件下有效。新正式 7 项包含在本轮默认 408 项中，涵盖首页/历史/旅记缺失与恢复、无/坏缓存回退、主动刷新、普通重建和分页。
- 原六项独立边界探针 **6/6** 通过：468 行、12 条件×4 页长的独立日历对照，真实开工 v5→v7 和 v6→v7，慢统计/城市结果竞态，以及保存校验期间销毁后的需求释放。没有因这次键变化发现新的数据库、SQL 或稳定归属问题。
- E03 原样最新/首轮探针为 **4/4、5/5**。历史原样组 **11 通过/2 失败**仍停在 U1 多个 Scrollable 的选择器；仅收紧纵向定位的旧适配组 **13/13**。本轮没有修改这些源文件或放宽位置断言。
- 抽看开发方本轮 24 张专项原图中的 3 张：窄屏大字首页缺失提示、窄屏无缓存回退、旅记恢复后封面；与已显示场景的修复行为相符。所有 24 张哈希随本轮证据索引复算。此为原图审阅，不是本轮新生成 24 张，更不作为 Android/完整整图验收。

## 3. 实际执行命令与结果

入口脚本：[run.py](./run.py)。Flutter cwd 为 `D:\yixing-app\app`，每组完整命令另存对应 `.command.json`，退出码为 `.exit.txt`。默认与各探针组串行执行。

| 命令/组 | 实际结果 | 原始日志 |
| --- | --- | --- |
| `flutter --no-version-check test --reporter expanded` | 首次 408/408，退出 0 | [default.log](./default.log) |
| 原样封面 probe，`run.py cover` | 1/1，退出 0 | [cover.log](./cover.log) |
| `run.py latest first` | 4/4、5/5，均退出 0 | [latest.log](./latest.log)、[first.log](./first.log) |
| `run.py original` | 11 通过/2 U1 选择器失败，退出 1 | [original.log](./original.log) |
| `run.py adapted` | 13/13，退出 0 | [adapted.log](./adapted.log) |
| `run.py boundary` | 6/6，退出 0 | [boundary.log](./boundary.log) |
| `run.py page-race` | 0/1，确认进行中任务的缺失方向残留 | [page-race.log](./page-race.log) |
| `run.py page-both` | 0/2，缺失/恢复双向确认，控制断言通过 | [page-both.log](./page-both.log) |
| `flutter --no-version-check analyze` | 无问题，退出 0 | [analyze.log](./analyze.log) |
| `dart format --output=none --set-exit-if-changed app/lib app/test`，项目根目录执行 | 104 文件，0 改动，退出 0 | [format.log](./format.log) |
| `git diff --check` | 退出 0；有既有 LF/CRLF 提示 | [diff-check.log](./diff-check.log) |
| `adb devices -l` | 无设备，仅自动启动 adb daemon | [adb-devices.log](./adb-devices.log) |

探针组实际使用 `flutter --no-version-check test --concurrency=1 --reporter expanded <探针绝对路径>`。默认 408/408 不代表新增竞态已通过，也不消除 E01/E02 历史稳定性观察。

## 4. 新探针的准备失败与证据使用边界

最初直接挂载 `JourneyCover` 的独立投影探针存在准备时序问题：[new.log](./new.log) 有等待 gate 的 TimeoutException；调整 fake-async/I/O 推进后的 [new-corrected.log](./new-corrected.log) 又停在 gate 未进入的准备断言。这两轮没有被用作验收缺陷的证据，也没有称为通过。初始源码保存在 [projection-initial.dart](./projection-initial.dart)，调整后的源码为 [projection_test.dart](./projection_test.dart)。

随后改用真实 `JourneyListPage` 的查询、布局和生产刷新回调，先验证单方向，再验证双方向。生产页探针只导入 `GatedCache` 类，不执行上述直接组件测试的 main；它们明确断言 gate 已进入、新投影生成、需求释放以及后续刷新对照，通过这些前提后才在最终文件状态断言失败。缓存继承真实实现，唯一延迟点在真实解码完成后，未替换 `_get`、stat 或状态值。

准备过程中一次补丁因格式化后的上下文不匹配被拒绝，后按实际文件内容重试；一次 rg 的 Windows 通配路径写法错误，改为目录加 `-g`。均仅涉及本轮独立探针，未修改生产或正式测试。原始失败日志没有覆盖。

## 5. 产物与既有工作保全

独立复算：[audit.py](./audit.py)、[audit-before.json](./audit-before.json)，以及 [extra_audit.py](./extra_audit.py)、[extra-audit.json](./extra-audit.json)。

- 当前/固定 **230 项源码**一致；本轮 **90 项证据**、修复入场前 **498 项旧证据**一致。
- 修复入场的 199 项基线中仅 1 项生产文件和 3 项任务状态文档变化，与声明一致；旧正式测试未改，新增 Dart 只有 `e04_cover_refresh_test.dart` 与专项截图驱动。
- 原 E04 固定 `source` 和 `source-initial-229` 共 **458 项**独立核对一致。
- **137 项隔离构建源码**逐项复核，只允许 applicationId/label 两处预期文本差异，全部匹配。
- 本轮正式和隔离工作/固定 APK 各自一致，正式 SHA-256 为 `9eeed077909dbe86fa14235bfbe44a7e3e379bebe1e4e821ecfad369aed1d5b6`，隔离为 `55e07002f4ff34d376093c06e2b32ceaaf8bb9de1f8025412a71008797c6c3e0`。
- 入场的 42 项 APK 记录逐一复核：工作正式包的预期替换与旧包可恢复备份单独对应，其他历史包均匹配。没有将另一轮 Android 启动排查生成的工作包误认为原 E04 工作包，也没有覆盖其成果。
- 三份状态文档修改前保存在 `status-before/`。收尾审计 [audit-after.json](./audit-after.json) 单列这三份文档的预期变化，保留全部固定源与原证据；差异见 [status-update.diff](./status-update.diff)，本轮证据索引为 [artifact-index.json](./artifact-index.json)。

## 6. Android 与平台边界

本轮枚举无设备，未构建、重装、启动、备份或修改设备数据，未重启/清理共享模拟器，未操作正式包及旧隔离包。原 Android 15 隔离包三次初始化超时、空归档且无 yixing.db 的事实与上轮归因边界保留；没有新证据定位其根因。

另一轮 Android Studio 构建恢复与正式包在 Android 12/i6310 Pro 首页启动的记录保留，但不是本轮新隔离 APK 的启动、迁移或功能证据，本报告未独立认证那轮设备成果。Windows 通过也不能替代本轮设备验证。

E01～E03 原关闭范围、E02 稳定性观察与整图/A02/I03/D06/A09 整体/E 阶段边界不变。Android 原生 v4～v7 门禁、旧库设备迁移、真实手机文件访问/返回、权限/进程恢复、低版本 Android、iOS/macOS、release/签名与手机长列表性能不计本轮通过。

下一轮请保留上轮原样通过探针，并补本目录 `page_both_test.dart` 原样通过，证明明确刷新不会复用旧文件状态，同时回归同投影复用、分页、释放和稳定关联。实现交付仍先记待验收，再由主 Agent 独立判断关闭。
