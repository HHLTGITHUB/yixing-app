# E04 封面返回缺失状态修复自检

日期：2026-10-15，工程目录 `D:\yixing-app`

**状态：E04 待验收，待主 Agent 独立复审。** 本轮针对 [独立复审报告](./E04/review-20261015/report.md) 确认的封面返回 P2 完成修复自检，是否关闭由主 Agent 独立判定。Android 隔离包历史 `INITIALIZATION FAILURE / start timeout` 根因未定位，设备迁移、原生门禁及交互未补验，不因本轮 Windows 测试或其他正式包首页启动而关闭

原 [E04 交付报告](./E04-checks.md)、52 张原页面截图、原复审失败、固定源码及 APK 全部保留。本轮证据仅写入 [fix-20261015](./E04/fix-20261015)，修改前源码/测试/文档与工作 APK 保存于 `.runtime/e04-fix-20261015/baseline`，不从旧 HEAD 开发。未提交、未推送

## 修复行为与范围

生产代码仅修改 [journey_cover.dart](../../app/lib/features/journeys/presentation/journey_cover.dart)：将每次真实查询产生的不可变 `TripHistoryItem` 对象身份作为子缩略图的 `ObjectKey`

- 历史页返回或主动刷新、首页返回刷新、旅记概览返回取得新投影后，重新申请 E02 的可释放缩略图需求，重新核对原图状态
- 原图缺失、派生缓存仍有效时继续显示缓存，并显示“原图缺失”；同一路径原图恢复并返回后提示消失
- 原图与有效缓存均不存在时显示“照片文件缺失”和“重试”，不会继续保留旧封面像素；恢复文件后显式重试可显示
- 同一投影的普通重建不重复申请；追加分页保留已有投影及缩略图需求，不重查已有封面。没有每帧检查文件或遍历全库/磁盘
- 稳定关联仍是 `trip_cover.media_id`，文件缺失、恢复、缓存损坏均不自动清除或改选封面，不修改媒体路径或排序

`PhotoThumbnail`、`ThumbnailCache`、E01/E03 导入/日志保护、播放器所有权及释放代码全部未改。缩略图仍最长边 384，显示需求在覆盖/销毁时沿用原机制释放；E02 普通预览返回、旋转和缓存淘汰行为由原回归验证。本轮不新增视频预初始化、后台扫描、联网、定位或删除能力

方案、官方复用及安全评估见 [plan.md](./E04/fix-20261015/plan.md)。已核对 Flutter 3.44.9 的本机 framework、[官方 ObjectKey API](https://api.flutter.dev/flutter/widgets/ObjectKey-class.html) 与 [该版本 GitHub 许可证](https://github.com/flutter/flutter/blob/3.44.9/LICENSE)。复用现有 BSD-3-Clause Flutter，不新增或升级依赖，不复制上游源码

## 修改文件与共享影响

| 文件 | 本轮用途 |
| --- | --- |
| `app/lib/features/journeys/presentation/journey_cover.dart` | 唯一生产代码变化，查询投影刷新时更新文件状态 |
| `app/test/e04_cover_refresh_test.dart` | 新增 7 项真实 SQLite/文件/Widget 回归，不修改旧正式测试或原独立探针 |
| `app/test/support/e04_cover_refresh_preview.dart` | 实际 Flutter 引擎专项截图驱动，只有明确运行该测试入口才使用隔离夹具 |
| `docs/qa/E04/fix-20261015/` | 独立方案、运行/构建/保全脚本、日志、失败源码副本、截图和清单 |
| `docs/qa/E04-fix-checks.md` | 本报告；原 E04 自检/复审正文和证据不覆盖 |
| `开发计划.md`、`conductor/tracks.md`、`docs/agent-handoff.md` | 同步顶部、阶段总览、E04 编号行和交接为待验收，原失败与其他任务状态保留 |

没有共享 API、城市契约、SQLite SQL、数据库版本或原生版本门禁变更。保留原 v6/v7 增量迁移和当前 SQLite v7、`TrackingStore` v4～v7 门禁；本轮没有新迁移，不回填城市，不写旧业务行。既有 v5→v7、v6→v7 及外键完整性已随原独立探针重跑，设备执行证据仍缺失

## 实际执行与结果

Flutter 3.44.9 / Dart 3.12.2，Windows PowerShell。Flutter 命令工作目录为 `D:\yixing-app\app`；脚本工作目录为工程根目录。命令完整参数与 cwd 保存在每组 `.command.json`，实际退出码保存在 `.exit.txt`

| 实际命令或分组 | 结果 | 本轮原始日志 |
| --- | --- | --- |
| 原样 `flutter --no-version-check test --concurrency=1 --reporter expanded <review-20261015/cover_return_test.dart>`，修复前 | 0 通过 / 1 失败，复现返回提示为 0、重建对照为 1 | [cover-before.log](./E04/fix-20261015/cover-before.log) |
| 同一探针同一参数，修复后 | 1/1，返回提示为 1，封面组件相同且稳定关联未变 | [cover-after.log](./E04/fix-20261015/cover-after.log) |
| repository、历史页、新封面、E02 旋转/释放定向组首次 | 48 通过 / 1 失败；新增首页用例错误寻找没有提供的 `BackButton` | [targeted-first.log](./E04/fix-20261015/targeted-first.log) |
| 修正新增首页用例为实际路由返回，再跑 `test/e04_cover_refresh_test.dart` | 7/7；没有改动生产导航或旧断言 | [cover-regressions.log](./E04/fix-20261015/cover-regressions.log) |
| `pwsh -NoProfile -File D:\yixing-app\scripts\app.ps1 -Action check` 首次 | 格式通过；新截图驱动缺大括号触发 1 条静态 info，退出 1，全量测试未执行 | [default-check-first.log](./E04/fix-20261015/default-check-first.log) |
| 同一默认命令第二次 | 104 文件 0 格式改动、analyze 无问题、408/408，退出 0；新增 7 项 | [default-check-second.log](./E04/fix-20261015/default-check-second.log) |
| E03 最新原探针／首轮原探针 | 4/4、5/5 | [latest.log](./E04/fix-20261015/latest.log)、[first.log](./E04/fix-20261015/first.log) |
| E01/E02/U1/旋转历史原样组 | 11 通过 / 2 失败，均停在 U1 多个 `Scrollable` 的选择器冲突 | [original.log](./E04/fix-20261015/original.log) |
| 只收紧纵向选择器的历史适配组 | 13/13，慢查询注入与返回位置断言保留 | [adapted.log](./E04/fix-20261015/adapted.log) |
| 主 Agent 新增独立边界原样重跑 | 6/6：468 条记录、12 条件×4 页长、真实旧库升级、慢统计/城市响应、保存校验退出释放 | [independent.log](./E04/fix-20261015/independent.log) |
| `flutter --no-version-check run -d flutter-tester -t test/support/e04_cover_refresh_preview.dart --dart-define=E04_FIX_CAPTURE_DIR=.../fix-20261015/windows` | CLI 退出 0，24 张截图/状态断言匹配，Flutter 错误 0 | [windows-preview.log](./E04/fix-20261015/windows-preview.log)、[evidence.json](./E04/fix-20261015/windows/evidence.json) |
| `pwsh -NoProfile -File scripts/app.ps1 -Action apk` | 退出 0，assembleDebug 50.7 秒 | [formal-apk.log](./E04/fix-20261015/formal-apk.log) |
| `pwsh -NoProfile -File docs/qa/E04/fix-20261015/build-android-qa.ps1` | 退出 0，assembleDebug 144.6 秒；从完整源码复制到新独立目录，仅包名/标签隔离 | [isolated-apk.log](./E04/fix-20261015/isolated-apk.log) |
| `git diff --check` | 退出 0 | [diff-check.log](./E04/fix-20261015/diff-check.log) |
| `adb devices -l` | 退出 0，无设备；本轮新 APK 未安装 | [adb-devices.log](./E04/fix-20261015/adb-devices.log) |

原样探针及相对导入依赖直接读取主 Agent 已固定的副本，未临时放入默认 test 目录，未改字节；本轮补存 [probe-source-hashes.json](./E04/fix-20261015/probe-source-hashes.json)。默认与临时探针分开、各组串行执行

本轮没有用再次通过覆盖首轮失败。修复前原探针失败、新增测试返回选择器失败、截图驱动静态提示、历史 U1 原样选择器失败全部保留；相应初始源码副本为 `cover-tests-initial.dart`、`preview-initial.dart`。既往 E01/E02 并行稳定性观察与 E04 原首轮失败不宣布解决

## 实际页面、固定 APK 与源码

[截图目录](./E04/fix-20261015/windows) 24 张；[页面核对说明](./E04/fix-20261015/visual-review.md) 记录环境和 7 张人工抽查原图。两种视口分别为 390×844/1.0 和 360×800/1.3，DPR 1；本机微软雅黑以 Roboto 注册，不复制字体。2 段旅程、3 个地点、1 张自制照片均为明确标记的独立测试数据，原图与缓存删除仅限本轮临时目录

每种视口覆盖首页/历史/旅记的正常、返回缺失及返回恢复，另覆盖历史无缓存回退、恢复重试与主动刷新。有效缓存继续显示、缺失提示可见；恢复后提示消失；无缓存时旧像素消失并显示缺失/重试。首页小屏大字号缺失提示会换为两行，文字完整可见，无 Flutter 溢出。原全场景 52 张继续保留，本轮专项不替代全部整图验收

本轮固定目录：`D:\yixing-app\.runtime\e04-fix-20261015\delivery`。正式包 `yixing-e04-fix-debug.apk`，隔离包 `yixing-e04-fix-qa-debug.apk`（`com.yixing.app.e04qa`）；完整字节大小与 SHA-256 见 [apks.json](./E04/fix-20261015/apks.json)。固定源码/测试/交接清单见 [sources.json](./E04/fix-20261015/sources.json)，隔离构建源码逐项比较见 [isolated-source-comparison.json](./E04/fix-20261015/isolated-source-comparison.json)，只允许 applicationId 与应用标签两处差异

| 固定 APK | 字节大小 | SHA-256 |
| --- | ---: | --- |
| `yixing-e04-fix-debug.apk` | 270172375 | `9eeed077909dbe86fa14235bfbe44a7e3e379bebe1e4e821ecfad369aed1d5b6` |
| `yixing-e04-fix-qa-debug.apk` | 238572303 | `55e07002f4ff34d376093c06e2b32ceaaf8bb9de1f8025412a71008797c6c3e0` |

修改前保存 199 项当前源码/测试/文档、498 项 E04 原交付及复审证据哈希、42 项历史及工作 APK 哈希；工作正式包是另一次 Android 启动排查生成的 `35d09ef14a998ec6ccde714d06fd981586f23215dfeff576a4579b3b3ffde36f`，已另存可恢复副本，不把它误记为原 `665aed...`。本轮没有覆盖该启动排查目录或其成果

收尾核对使用 [freeze.py](./E04/fix-20261015/freeze.py)，输出 [audit.json](./E04/fix-20261015/audit.json)：只允许上述 1 项生产代码与 3 项当前状态文档变化；旧正式测试、其他生产文件、原 498 项证据和所有历史固定 APK 保持。工作正式 APK 的预期替换与旧包备份、新工作/固定双包、固定源码一致性分开核对。独立 [artifact-index.json](./E04/fix-20261015/artifact-index.json) 及 [screenshots.json](./E04/fix-20261015/screenshots.json) 提供本轮文件/截图大小与哈希

## 未验证范围与复审重点

本轮两次设备枚举均无设备，没有安装新包或执行设备数据操作，也没有重启/清理共享模拟器、操作正式包或旧隔离包。原 Android 15 三次进程初始化超时及空数据归档事实保留；本轮 Windows 文件缺失修复和另一轮正式包 Android 12 首页启动都不能给该历史超时定因，不能证明隔离包或迁移已正常运行

Android 新包启动、旧库设备迁移、原生采集 v4～v7 门禁、真实手机返回/文件访问、系统权限与进程恢复、移动端长列表性能、iOS 构建/运行均未补验。E01～E03 原关闭范围、E02 稳定性观察、整图/A02/I03/D06/A09 整体/E 阶段边界继续保留，不扩展 E05/E06、账号、云同步、上传、分享或支付

主 Agent 请重点独立核对：新的投影身份是否准确代表明确刷新；普通重建与分页是否仍复用；返回时缺失/恢复/无有效缓存是否同步，封面稳定 ID 是否不被改写；释放与迟到结果是否沿用 E02 规则；原样探针、失败记录和 APK/源码保全清单是否一致。Android 初始化超时继续独立待查，本报告不自行宣布 P2 或 E04 验收通过
