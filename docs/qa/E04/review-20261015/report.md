# E04 主 Agent 独立复审

日期：2026-10-15（客户端 UTC-8）

**结论：E04 待修复，本轮独立复审未通过。新增 1 项 P2：已显示封面在返回刷新时未重新反映原图缺失。Android 启动未通过/根因待查项保留，本轮没有连接设备，无法完成新的启动复现或设备迁移/交互验收。**

审查对象为 `D:\yixing-app` 完整当前工作区；不以开发 Agent 自检代替验收，也未以旧 HEAD 创建缺少未提交功能的环境。生产源码、正式测试、原交付报告与证据、固定 APK/源码、初始快照均未修改；未构建或安装 APK，未提交、未推送，未向开发聊天发送消息。复审文件均在本目录，另按项目约定仅同步计划、tracks 与交接的任务状态，并保留修改前副本。

## 1. 优先结论：Android 启动证据与归因

独立脚本：[android_audit.py](./android_audit.py)，输出：[android-audit.json](./android-audit.json)、[APK 信息](./apk-badging.log)、[本轮设备枚举](./adb-devices.log)。

- 固定隔离 APK 与交接时从设备提取的 `installed.apk` 均为 SHA-256 `ddfae0c7f3d4c51a70fb39de265c61d5510fdc9f4d77bdbffe116d0aaf45bc20`。这是本轮对留存提取文件的离线复核，不能写成重新从在线设备提取。
- ZIP 完整性检查未发现坏条目；`aapt dump badging` 退出 0，包名 `com.yixing.app.e04qa`，入口 `com.yixing.app.MainActivity`，minSdk 24、targetSdk 36，包含 x86_64/arm64-v8a/armeabi-v7a 原生库。这些只排除了部分明显打包问题，不证明可以启动。
- 两份 2560 字节归档 SHA-256 均为 `891406eb29f4462e0440cb79752d99c6179366993f4176e9865d4501001218e3`，成员只有 `.`、`./cache`、`./code_cache`，没有 `yixing.db`。因此没有设备建库/迁移成功证据。
- 原 `final-exit-info.log` 的三个 PID 12573、12622、12665 均为 reason 7、`INITIALIZATION FAILURE`、`description=start timeout`。对应进程日志主要为 ART/GC/CPU variant 初始化片段；第三次还记录框架 connectivity JNI 加载。未出现可验证的 Flutter 前台页面。
- 第二/三次 `am start -W` 的 `Status: ok` 同时伴随 `LaunchState: UNKNOWN`，不能替代页面已渲染。退出记录也没有支持将其归为普通 Dart 异常、数据库迁移异常或 Java/native crash 的堆栈。
- Android 官方对 reason 7 的定义包括启动时连接系统过慢或初始化出错；该分类本身不指出哪个组件有错。`pss/rss=0` 也可能只是退出前没有采样，不能证明没有资源压力。[Android ApplicationExitInfo 官方说明](https://developer.android.com/reference/android/app/ApplicationExitInfo#REASON_INITIALIZATION_FAILURE)

**能够确认的故障层次：应用进程启动初始化超时。不能确认的根因：模拟器/宿主负载、ART/系统调度、应用或打包配置中的哪一项导致超时。** 缺少 Dart 日志与数据库，使 E04 SQL 成为已证实根因的说法缺乏证据；同样不能反过来宣称 APK 或应用一定无关。x86 CPU variant 警告也不足以独立定因。

本轮 `adb devices -l` 返回空列表。没有重启、清理、恢复共享模拟器，没有触碰正式包或 E01～E03 旧包。后续需要在保全同一隔离包及数据的前提下补充启动窗口的系统日志与进程状态/堆栈，取得有效 Flutter 页面后再验城市输入、封面操作、持久重开和原生门禁。此项为独立保留的验收阻塞，不虚构一个已经定位到生产源码的 P1。

## 2. P2-1：封面返回刷新没有重新反映原图缺失

定位：[journey_cover.dart](../../../../app/lib/features/journeys/presentation/journey_cover.dart) 第 17 行；[journey_list_page.dart](../../../../app/lib/features/journeys/presentation/journey_list_page.dart) 第 206～222 行。相关既有组件行为见 `PhotoThumbnail.didChangeDependencies` 第 52 行与 `didUpdateWidget` 第 69～75 行。本项属于 E04 新封面接入的刷新契约，不重新打开 E02 已关闭范围。

复现使用真实 Flutter widget、文件 SQLite、真实照片文件及现有缩略图缓存，全部为隔离样例：

1. 为 `trip-a` 保存照片封面，进入历史列表并等待图片实际显示。
2. 打开“更换封面”页；在离页期间删除该测试照片的原文件，保留已生成缓存和数据库关联。
3. 返回历史列表，等待生产 `_editCover → _reload` 完成。
4. 新的 `cache.get(photo)` 正确报告 `originalMissing=true`，同一封面组件仍存在，但历史卡片没有“原图缺失”提示。
5. 对照：使用同一数据库、同一媒体 ID、同一缓存完整重建页面，提示立即出现。

证据：[探针源码](./cover_return_test.dart)、[首次失败日志](./cover-return.log)、[带重建对照的失败日志](./cover-return-control.log)。对照输出为：`原图缺失=true, 页面缺失提示=0, 同封面组件=true`；`同一数据库完整重挂载后的缺失提示=1；仅返回刷新提示=0`。带对照探针退出 1，最后的期望值为 1、实际值为 0；重建对照和关联不被清除的断言均已通过。

原因：E04 重读 SQLite 后仍传入相同媒体 ID/path/cache；`JourneyCover` 没有提供显式刷新文件状态的机制。既有 `PhotoThumbnail` 在已有像素的路由返回中只 resume，且只有 ID/path/cache 变化才重建请求，所以旧 `CachedThumbnail.originalMissing=false` 被保留。数据库摘要刷新成功不等于文件状态刷新成功。

影响：原图已经丢失，界面仍把缓存封面当正常文件显示，直到组件被销毁后重建。允许使用有效缓存继续展示本身符合约定，**缺失状态不更新**不符合本次“有效缓存可继续显示并明确提示”的交付行为。

修复要求：在 E04 明确返回/主动刷新路径重新核对当前封面的文件状态，更新缺失提示或失败回退；保留稳定媒体 ID 和用户封面关联，不因文件失效自动改选/清除。保持按需加载、可释放需求及 E02 普通返回不重复解码的已有约定，不要求遍历全库或每帧检查文件。修复后原样运行本探针，并补原图恢复、无有效缓存及跨首页/历史/旅记一致性的相应回归。

## 3. 已独立核对的实现范围

| 范围 | 结论与证据边界 |
| --- | --- |
| v6/v7 | 开工基线实际为 v5；当前升级链 `<6` 新增封面及索引、`<7` 单独新增城市，未把城市塞入 v6。`source-initial-229` 与当前 `_addHistoryMetadata` 内容一致。新增探针从开工真实 v5 建库代码创建文件库，覆盖 v5→v7 与应用固定 v6 SQL 后 v6→v7，填充六类业务表并逐旧列比对；v6 封面关联保留、city_name 为 NULL、外键开启及非法引用拒绝均通过 |
| 原生门禁 | 与开工基线相比，TrackingStore 仅两行注释/版本区间修改，读取路径校验、外键、采集事务保持原样；代码接受 v4～v7、拒绝其他版本。没有设备执行证据，不记原生运行通过 |
| SQL 与游标 | 全部有效旅程查询，无先取 50 条后过滤；排序与游标是 `started_at DESC/id ASC`。字面参数转义、有效事件搜索、软删除过滤、真实全量统计及候选归属由代码审阅与正式测试重跑核对；独立 oracle 使用 468 行、12 组条件、1/7/30/100 四种页长逐 ID 与城市计数对照，通过 |
| 时区/日期 | 独立 oracle 不调用生产日期转换函数，按日历日比较，覆盖闰日、跨年、月界、日界前后 1ms、上海/UTC/未知与空时区回退、单边自定日期、相对周/月/年；UI `_queryTime` 在重读时固定，后续分页复用。未知时区卡片明确标注 UTC 回退 |
| 真实城市 | 只有有效旅程已保存的手动标签作为来源，NULL 单独入口；不由标题/地点推测。手动标签恰为“未标注城市”等保留字时，通过 record 类型 value 与 NULL 入口区分；独立查询对照及正式页测通过。未关闭 A09 整体 |
| 刷新/分页竞争 | 正式 5 类迟到查询与分页重试用例独立重跑通过；新增针对统计查询、城市选项查询这两个更晚阶段的延迟注入均通过。列表重读已加载范围、代次失效、偏移夹紧和旧路由/明确 tripId 用例通过 |
| 封面归属/释放 | IMAGE、有效旅程/事件/素材、复合外键、事务归属复核、清除不删照片、软删除后保留关联但不展示旧素材等已审阅并独立重跑。新增保存校验期间销毁页面探针确认全部请求释放且迟到结果不写封面，通过；返回后的文件状态刷新另见 P2-1，不能概括为全部通过 |
| 三入口/D06 | 原路由与选择模式保留，卡片使用明确 tripId；未接入指定旅程轨迹，仍诚实展示 D06 未接入，不扩大 D06 验收 |

列表/统计仍是读取时快照；跨页期间外部数据变更需刷新合并。本轮没有百万级数据、手机滚动性能或完整供应链审计结论。

## 4. 旧测试适配与独立运行

基线差异：[baseline-diff.txt](./baseline-diff.txt)。U1 原探针与适配文件差异：[u1-adaptation.diff](./u1-adaptation.diff)，只增加说明并将任意 Scrollable 收紧为向下的纵向列表。慢查询注入、返回位置断言未更改。独立复制的原探针与必要相对导入依赖均保存字节哈希：[probe-copy-hashes.json](./probe-copy-hashes.json)，没有临时写入正式 test 目录。

正式旧测试修改核对：

- `a02_u1_test.dart` 增加滚到操作/统计可视范围及纵向选择器，原 tripId、删除、位置有效区间与慢查询断言保留。
- `c07_test.dart` 更新取消 50 条限制后的统计文案，并滚到目标卡片；真实数量及删除流程断言保留。
- `e02_fix_test.dart`、`e02_page_test.dart` 各增加布局完成等待，没有放宽媒体/分页/位置断言。
- `database_test.dart` 目标版本改为 7；`e03_media_test.dart` 为旧 v4 夹具去除新增表/索引/列，再升级到 v7，旧媒体与其他数据断言保留。本轮另用真实开工建库代码补足迁移独立性。

实际命令和结果（Flutter 工作目录均为 `D:\yixing-app\app`）：

| 命令/组 | 本轮结果 | 日志 |
| --- | --- | --- |
| `flutter --no-version-check test --reporter expanded`，默认并发 | 首次 401/401，退出 0 | [default-test.log](./default-test.log) |
| `flutter --no-version-check analyze` | 无问题，退出 0 | [analyze.log](./analyze.log) |
| `dart format --output=none --set-exit-if-changed app/lib app/test`，根目录执行 | 102 文件，0 改动，退出 0 | [format.log](./format.log) |
| `git diff --check` | 退出 0 | [diff-check.log](./diff-check.log) |
| `python docs/qa/E04/review-20261015/run.py latest` | 原样 4/4，Flutter 退出 0 | [latest.log](./latest.log) |
| 同脚本 `first` | 原样 5/5，退出 0 | [first.log](./first.log) |
| 同脚本 `original` | 11 通过/2 失败，退出 1；U1 选择器 Too many elements，尚未执行其位置断言 | [original.log](./original.log) |
| 同脚本 `adapted` | 仅收紧选择器后 13/13，退出 0 | [adapted.log](./adapted.log) |
| 同脚本 `independent-fixed` | 新增独立探针 6/6，退出 0 | [independent-fixed.log](./independent-fixed.log) |
| 同脚本 `cover-return-control` | 0 通过/1 失败，退出 1；确认 P2-1，重建对照通过 | [cover-return-control.log](./cover-return-control.log) |

脚本实际对每组使用 `flutter --no-version-check test --concurrency=1 --reporter expanded <独立目录探针绝对路径>`，完整路径见 [probe-groups.json](./probe-groups.json) 及 [run.py](./run.py)。首次运行的编排/探针自身问题与源码快照保留在 [process-notes.md](./process-notes.md)，不混作产品缺陷或掩盖失败。没有以本轮一次 401/401 消除历史 E01/E02 稳定性观察。

## 5. 证据保全、视觉与范围

- [audit-before.json](./audit-before.json)：入场时 229 项当前源码与固定 source 均吻合；426 项原证据索引记录全部匹配；正式/隔离的工作与固定 APK 均匹配。
- [scope-check.json](./scope-check.json)：1745 项开工基线中实际变化 22 项，与声明的 changedBaselineFiles 完全一致；33 份历史 APK 均与基线匹配，预期重建的工作 APK单列由交付清单核对。未使用旧 HEAD 的大 diff 判本批范围。
- 原最终 52 张 Windows 截图哈希均已随证据索引核对；抽看窄屏大字历史页、旅记封面、文件缺失页，未见这些样张的溢出错误。这里是原图审阅，不声称本轮重新生成 52 张或完成全部设计图验收。
- 原截图的 13009→13009、14924→14924 为开发侧留存证据；本轮独立适配探针的实际偏移另见 adapted.log，二者不混用。新独立 probe 使用真正 Flutter/SQLite，但没有 Android 或 iOS 截图。
- 本轮仅同步 `开发计划.md` 顶部/阶段总览/E04 行、`conductor/tracks.md` 顶部/阶段摘要、`docs/agent-handoff.md` 顶部；旧交付正文和固定副本保留。同步前副本在 `status-before/`；同步后差异与保全复核见 [audit-after.json](./audit-after.json)。

E01～E03 既有独立复审范围不变；E02 稳定性观察保留。真实手机、Android 低版本、iOS/macOS、release/签名、权限回收、进程恢复及长列表手机性能未通过本轮验收；不关闭整图、A02、I03、D06、A09 整体或 E 阶段。

## 6. 下一次复审所需交付

1. 实现方修复 P2-1，保留本目录失败证据，提供原样探针通过、跨页与缺失/恢复对照，重新固定与改动对应的源码及 APK。
2. Android 启动问题须独立查因并取得同一候选包的有效前台页面、数据库和操作结果；若环境暂不可用，继续保留“启动未通过/待查”，不得由 Windows 通过替代。
3. 修复交付仍先记待验收，由主 Agent 独立复审后再调整完成状态；本报告不授权修改此前任务关闭范围。
