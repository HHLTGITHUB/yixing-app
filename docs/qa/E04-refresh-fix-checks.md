# E04 进行中缓存任务跨刷新修复自检

日期：2026-10-16，客户端 UTC-8；工程目录 `D:\yixing-app`

**E04 待验收，待主 Agent 独立复审。** 本轮针对 [第二轮独立复审](./E04/fix-review-20261016/report.md) 确认的 P2-1 残留竞态修复；关闭结论由主 Agent 独立判定。本报告不关闭 Android 15 隔离包初始化超时，也不以另一次 Android 12 正式包首页启动替代新包证据

本轮证据独立保存在 [fix-20261016](./E04/fix-20261016)，基线与新固定产物使用 `.runtime/e04-refresh-fix-20261016`。原 [初次交付](./E04-checks.md)、[上轮修复](./E04-fix-checks.md)、两轮独立复审、失败探针、截图及固定源码/APK 保持。未提交、未推送

## 原因与修复后的行为

上轮 `ObjectKey` 确实替换并释放了子组件，但缓存按 ID/path/规格去重；新需求若借用了刷新前已经读取文件状态、仍在解码的 Future，最终提示仍可能过期。本轮修复的是缓存任务边界，不以重新登记需求本身代替文件校验

1. `JourneyCover` 继续以不可变查询投影为键，并为新封面需求明确开启文件状态重校验。同投影普通重建和追加分页保留当前需求
2. `PhotoThumbnail.revalidateFileState` 默认关闭，E02 既有调用保持原语义；封面在同步登记后、交给显示管线前调用重校验
3. `ThumbnailCache` 记录需求是否复用了更早的进行中任务。新建任务直接使用，不重复解码；复用旧任务的明确刷新等待旧任务结束，再通过既有去重入口读取当前原图和派生文件。旧失败也不能代表新状态，只重校验一次
4. 后续校验绑定原需求句柄。等待中释放后不再读取，排队校验可取消，运行中释放后不交付迟到结果；共享旧需求不被撤销。仍使用原两槽队列与优先级，同一素材旧写入完成后才重新读取，不清空全局缓存，不并发写同一派生路径

因此，原图从存在变缺失、从缺失恢复，首次明确刷新均使用新校验结果；有效缓存继续显示并更新提示，无有效缓存保留原失败/重试回退。封面稳定媒体 ID、路径、照片排序与数据库关联均不自动改写

文件状态是校验时快照：保证校验开始于该明确刷新需求之后，不持续监听校验完成后再次发生的外部文件变化。进行中的旧解码仍按既有规则安全完成，释放不等于强行中断原生解码

## 修改文件与共享影响

| 文件 | 本轮变化 |
| --- | --- |
| [journey_cover.dart](../../app/lib/features/journeys/presentation/journey_cover.dart) | 新投影的封面开启明确重校验，保留 ObjectKey |
| [photo_thumbnail.dart](../../app/lib/features/media/presentation/photo_thumbnail.dart) | 增加默认关闭的重校验选项；普通照片默认路径不变 |
| [thumbnail_cache.dart](../../app/lib/features/media/data/thumbnail_cache.dart) | 复用任务识别、一次串行重校验及需求绑定；公开 `future` 保持只读访问，内部改为 getter 承接校验链 |
| [e04_refresh_race_test.dart](../../app/test/e04_refresh_race_test.dart) | 新增正式 8 项真实缓存/SQLite/Widget 回归 |
| [e04_refresh_race_preview.dart](../../app/test/support/e04_refresh_race_preview.dart) | 独立实际 Flutter 页面驱动，包含受控解码交付延迟 |
| 本轮 QA 目录与本报告 | 方案、脚本、日志、初始失败源码、截图和清单 |
| 开发计划、tracks、交接 | 同步顶部、阶段总览、E04 编号行为待验收，保留所有旧失败和平台边界 |

这是有复审证据支持的必要共享媒体接入。未修改 E01/E03 导入、日志恢复、引用保护、播放器所有权或原缓存的解码/派生文件校验/优先级规则；旧正式测试、原独立探针均未改。未新增依赖或权限，没有数据库、SQL、城市契约、应用 API、原生门禁或构建配置变更；SQLite v7 和 v4～v7 原生门禁继续保留

复用与基本安全评估见 [方案](./E04/fix-20261016/plan.md)。复查了 [Dart Future 官方文档](https://api.dart.dev/dart-async/Future/then.html) 和 [Flutter 3.44.9 GitHub 许可证](https://github.com/flutter/flutter/blob/3.44.9/LICENSE)，按本机 Flutter 3.44.9 / Dart 3.12.2 实际编译与测试核对；不据网页当前 SDK 版本升级工程。沿用现有 BSD-3-Clause 组件，不复制上游代码。校验只访问既有本地媒体和派生路径，沿用原大小、像素和有界解码限制，无新增网络、定位或反序列化入口

## 实际检查

命令工作目录、完整参数和退出码分别在各组 `.command.json`、`.exit.txt`，默认与独立探针分开串行执行。Flutter 工作目录为 `app`，其余为工程根目录

| 命令/分组 | 结果 | 原始日志 |
| --- | --- | --- |
| 原样 `flutter --no-version-check test --concurrency=1 --reporter expanded <fix-review-20261016/page_both_test.dart>`，修改前 | 0/2，首次提示错误、再次刷新对照正确 | [race-before.log](./E04/fix-20261016/race-before.log) |
| 同一生产页双向探针，核心修复后及最终源码 | 2/2；新旧需求 Future 不同，首次缺失/恢复提示与对照一致，ID 未变 | [race-after.log](./E04/fix-20261016/race-after.log)、[race.log](./E04/fix-20261016/race.log) |
| 新增回归初组 | 7/7，随后增加运行中释放并加强两槽前提，最终新增为 8 项 | [new-regressions.log](./E04/fix-20261016/new-regressions.log) |
| 新旧封面、历史 repository/Widget、E02 旋转/释放定向组 | 58/58，包含最终新增 8 项 | [targeted-final.log](./E04/fix-20261016/targeted-final.log) |
| `pwsh -NoProfile -File D:\yixing-app\scripts\app.ps1 -Action check` 首次 | 格式通过，静态分析 9 条问题，退出 1；全量测试未执行 | [default-check-first.log](./E04/fix-20261016/default-check-first.log) |
| 同一默认命令第二次 | 106 文件格式无改动、analyze 无问题、416/416，退出 0 | [default-check-second.log](./E04/fix-20261016/default-check-second.log) |
| 上轮已显示封面离页缺失原样探针 | 1/1 | [cover.log](./E04/fix-20261016/cover.log) |
| E03 最新／首轮原探针 | 4/4、5/5 | [latest.log](./E04/fix-20261016/latest.log)、[first.log](./E04/fix-20261016/first.log) |
| 历史原样／仅收紧纵向选择器的旧适配组 | 原样 11 通过/2 个 U1 多 Scrollable 选择器失败；适配 13/13，慢查询与返回位置断言保留 | [original.log](./E04/fix-20261016/original.log)、[adapted.log](./E04/fix-20261016/adapted.log) |
| 主 Agent 六项独立边界原样探针 | 6/6；包含 468 行、12 条件×4 页长、真实旧库及异步释放 | [independent.log](./E04/fix-20261016/independent.log) |
| `adb devices -l` | 退出 0，无设备；新包未安装 | [adb-devices.log](./E04/fix-20261016/adb-devices.log) |

新增 8 项具体覆盖：本次新建任务不重复校验及普通 Future 复用；等待阶段释放并保留旧共享需求；两槽占满后二次排队取消；多次刷新只校验最后有效需求；旧失败不污染新校验且不循环；运行中释放及临时像素处置；生产历史页缺失/恢复两个方向。上轮 7 项继续覆盖首页/历史/旅记、缓存失效/恢复、普通重建与追加分页

首次静态问题为新增截图驱动局部 `cache` 遮蔽字段造成 7 条编译错误，加构造参数初始化、私有测试类型可见性 2 条 info；已修正名称及声明。初始源码保存在 `cache-initial.dart`、`tests-initial.dart`、`preview-initial.dart`，失败日志不覆盖。准备阶段一次脚本引号错误另见 [过程记录](./E04/fix-20261016/process-notes.md)，不计为应用测试失败。E02 稳定性观察、E04 历次失败与历史 U1 原样选择器问题继续保留

## 页面与产物

[截图目录](./E04/fix-20261016/windows) 共 32 张，真实 Windows Flutter 引擎/生产路由，390×844/1.0 与 360×800/1.3、DPR1、本机中文字体、独立 SQLite 和自制图形照片。32 项状态断言全部匹配，Flutter 错误 0；其中 8 张为本轮进行中任务的加载/缺失/恢复竞态，另 24 张复核三个页面及无缓存回退/重试。7 张原图人工核对及详细环境见 [页面记录](./E04/fix-20261016/visual-review.md)、[evidence.json](./E04/fix-20261016/windows/evidence.json)

实际命令为 `flutter --no-version-check run -d flutter-tester -t test/support/e04_refresh_race_preview.dart --dart-define=E04_REFRESH_CAPTURE_DIR=.../fix-20261016/windows`，退出 0，见 [windows-preview.log](./E04/fix-20261016/windows-preview.log)。原图缺失保留缓存并提示，恢复后提示消失；无有效缓存不保留旧像素，显示缺失/重试。首页小屏大字号提示自然换为两行，完整可见

正式构建命令 `pwsh -NoProfile -File D:\yixing-app\scripts\app.ps1 -Action apk` 已退出 0，assembleDebug 72.8 秒，见 [formal-apk.log](./E04/fix-20261016/formal-apk.log)。日志中的 SDK XML 版本提示保留，本轮不升级或修改工具链

隔离构建使用 [本轮独立脚本](./E04/fix-20261016/build-android-qa.ps1)，从完整当前源码复制至 `.runtime/e04-refresh-fix-20261016/androidqa/app`，仅修改包名 `com.yixing.app.e04qa` 与标签，退出 0、assembleDebug 166.1 秒，见 [isolated-apk.log](./E04/fix-20261016/isolated-apk.log)。本轮双包均未安装，不计设备运行通过

固定目录为 `D:\yixing-app\.runtime\e04-refresh-fix-20261016\delivery`，[apks.json](./E04/fix-20261016/apks.json) 保存工作/固定路径及以下精确数据：

| 固定文件 | 字节大小 | SHA-256 |
| --- | ---: | --- |
| `yixing-e04-refresh-debug.apk` | 270172375 | `b312f5479f91712b42385bfa0a783b0c1ce5998b454d96e8677489b7c89e9752` |
| `yixing-e04-refresh-qa-debug.apk` | 238574003 | `1d9540a5b7c068e341dfa8a6b2b3a4b9c5238f03294c881903921c5de60901d8` |

辅助 [kernel 核对](./E04/fix-20261016/apk-kernel-audit.json) 确认新正式包 kernel 与旧固定包 hash 不同，新正式/隔离包均包含本轮 `revalidateThumbnail`、`revalidateFileState` 符号；这只辅助核对打包更新，不证明设备启动或代替源码清单

## 保全与待独立复审边界

修改前已保存 202 项当前客户端源码/测试/文档、652 项 E04 原证据哈希、47 项工作/历史 APK 哈希与工作正式包可恢复副本。另记录完整 Git 工作区 2301 项文件身份及暂存区差异，包含新出现的后端未提交成果，只核对不修改

固定源码清单见 [sources.json](./E04/fix-20261016/sources.json)，原完整复制的隔离构建源码只允许包名/标签差异，见 [isolated-source-comparison.json](./E04/fix-20261016/isolated-source-comparison.json)。本轮 [audit.json](./E04/fix-20261016/audit.json) 核对当前/固定源码、工作/固定双包、原证据、历史 APK 与 688 项旧固定/初始源码记录，只允许三项生产源码与三项当前状态文档变化，新增两项 Dart 测试/驱动。工作正式旧包已在基线中保留可恢复副本，历史固定包不覆盖

完整工作区与暂存区核对见 [workspace-audit.json](./E04/fix-20261016/workspace-audit.json)，包括入场已有后端成果。原样探针及依赖哈希见 [probe-source-hashes.json](./E04/fix-20261016/probe-source-hashes.json)，生产三文件差异见 [production-change.diff](./E04/fix-20261016/production-change.diff)，本轮文件及截图大小/hash 见 [artifact-index.json](./E04/fix-20261016/artifact-index.json)、[screenshots.json](./E04/fix-20261016/screenshots.json)。`git diff --check` 退出 0，日志 [diff-check.log](./E04/fix-20261016/diff-check.log)；收尾设备枚举仍无设备，见 [adb-devices-final.log](./E04/fix-20261016/adb-devices-final.log)

Android 15 隔离包 `INITIALIZATION FAILURE / start timeout` 根因仍未定，不能认定是 SQL，也不能认定 APK 无关。本轮无设备，不安装、不操作设备数据或清理/重启共享模拟器。Android 新包启动、设备旧库迁移、原生采集门禁、真实手机文件访问/权限/进程恢复、移动端长列表性能和 iOS 构建运行未补验

主 Agent 请重点复核新任务开始时机、旧失败和多次刷新、等待/排队/运行中释放、普通 E02 复用与队列两槽、稳定封面身份和迟到结果，以及全部固定产物和原证据保全。文件状态仍为校验时快照，不扩张持续监听能力。E01～E03 原关闭范围、E02 稳定性观察、整图/A02/I03/D06/A09 整体/E 阶段和平台边界保留，不扩展后续删除、磁盘清理、备份、账号或联网业务
