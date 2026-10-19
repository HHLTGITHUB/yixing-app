> 最新独立复审（2026-10-14）：**P2-2 追加修复通过并关闭；P2-1 本地关闭保留，E03 本地功能范围复审通过**。主 agent 默认一次 377/377、最新 4/4、原审查 5/5、历史 13/13 通过。新 APK 未安装，真机/iOS 等边界及 E02 稳定性观察保留，见 [最新独立复审](./E03-journal-review.md)。以下历史正文与失败记录保留，不作为当前未关闭状态

> 最新独立复审（2026-10-14）：**P2-1 本地关闭，P2-2 同类日志保护遗漏未关闭，E03 仍待修复**。正式 368/368、原审查 5/5、历史探针 13/13 通过；新增恢复探针 2 通过/2 失败。详见 [修复独立复审](./E03-fix-review.md)。以下历史正文保留，不能据旧状态判断当前验收结果

# E03 主 agent 独立复审

日期：2026-10-13。结论：**E03 待修复，本轮独立复审未通过，确认 2 项 P2**。默认正式检查 353/353、原 E01/E02/U1/旋转探针 13/13 独立重跑通过；新增 5 项审查探针为 **2 通过、3 失败**，其中两个恢复失败用例属于同一缺陷。

本轮仅审查、复现和同步状态，没有修改生产源码、正式测试或依赖，没有重建/安装 APK，没有提交或推送。E01/E02 已关闭范围和历史测试稳定性观察保留；不关闭 E 阶段、整张图 03/04/06、A02、I03 或双端平台验收。

## 已确认的问题

### P2-1：平台创建播放器抛错后，释放等待导致当前及后续播放页永久加载

位置：[video_playback_lease.dart](../../app/lib/features/media/data/video_playback_lease.dart)，第 61～63 行；相关 `_disposeOwned` 第 86～106 行。

`initialize()` 捕获创建/初始化异常后先无期限等待 `_disposeOwned()`，再把错误送回页面。锁定的官方 `video_player 2.10.1` 在调用平台创建前建立 `_creatingCompleter`，仅在 `createWithOptions` 成功返回后完成它；平台创建直接抛 `PlatformException` 时，这个 completer 不会完成，而真实 `VideoPlayerController.dispose()` 仍等待它。因而本项目的 20 秒初始化 timeout 不覆盖 catch 中的释放等待，错误没有传到页面，静态串行 `_tail` 也一直不结算。

本轮使用真实 package 的 `VideoPlayerController` 和生产 `VideoPlaybackPage`，只把 `VideoPlayerPlatform.createWithOptions` 替换为明确抛错的平台边界，不覆盖控制器 initialize/dispose。模拟时间推进 25 秒后，首个页面仍只有加载圈；退出后重开同一素材，再推进 25 秒仍只有加载圈。输出为：

```text
firstErrors=0, firstSpinners=1
secondErrors=0, secondSpinners=1
creates=1, platformDisposes=0
```

用户看不到加载失败或“重启应用”的提示，同一进程内后续视频全部被队列阻塞。这是平台创建已经明确返回错误的确定性路径，不能归入交付中“原生 Future 永远不返回、设备资源耗尽尚未实测”的边界。现有释放异常测试使用覆盖 initialize/dispose 的控制器替身，因此未覆盖官方控制器内部 completer 的行为。

修复要求：错误反馈和串行队列必须能够在有限时间内结算；释放未确认时继续保留未知占用并明确提示重启，不能因为等待超时就允许创建第二实例。保留原迟到初始化、释放抛错和重复 release 的保护，再用真实控制器的平台创建失败探针验收。

证据：[真实控制器探针](./E03/review-20261013/e03-main-create-failure-probe.dart)、[失败日志](./E03/review-20261013/review-probes.log)。本机上游源码核对位置为 Pub 缓存 `video_player-2.10.1/lib/video_player.dart` 第 432、473～476、568～569 行；没有修改或复制上游实现。

### P2-2：启动恢复已删除目标时，副本未清理便失去原日志

位置：[video_import_service.dart](../../app/lib/features/media/data/video_import_service.dart)，第 366～371 行与第 536～558 行。

触发场景：视频已有独占持久副本和原目标日志，但尚未提交媒体行；原地点随后被删除；下次启动 `main` 调用 `recoverLostImport()`。恢复在 try 内直接 `return _save(journal)`，没有 await，异步失败不会进入该函数的 catch。与此同时，`_save` 在 `validateTarget` 失败时尚未给 `ownedPath` 赋值，误把清理视为已经结算，将 `target_invalid` 对应的原日志清掉。

本轮用真实 SQLite 将已有 `event-0` 设置 `deleted_at` 后调用恢复，分别验证：

- 数据库引用查询正常：副本仍存在，日志已消失；本应清理的未提交副本成为孤儿文件。
- 引用查询暂时不可用：副本仍存在，日志同样消失；本应保留的原日志没有保留。

失败输出明确为 `fileExists=true, journalId=null, pickerCalls=0`。日志丢失后，下一次启动无法再识别该副本，也无法继续原操作清理；反复出现可遗留大视频文件。本问题针对 E03 本次操作的失败补偿，不要求提前实现 E05 全局清理规则。既有 `importVideo` 对失效旧目标的自检在更早的分支清理，因此能通过，但不能证明启动恢复路径正确。

修复要求：恢复必须接住保存 Future 的异步错误，并统一遵守“引用查询与本次副本清理确认之后再清日志”；仅增加 await 仍不足以弥补 `_save` 已提前清日志的问题。已被有效或软删除媒体记录引用的文件继续保留；查询或删除失败时保留可重试的原日志。

证据：[恢复与封面探针](./E03/review-20261013/e03-main-recovery-probes.dart)、[失败日志](./E03/review-20261013/review-probes.log)。初次用不存在目标触发同一路径，随后改为已有事件真实软删除再次复现；[初次日志](./E03/review-20261013/review-probes-initial.log)与[初次探针](./E03/review-20261013/e03-main-recovery-probes-initial.dart)保留。

## 已核对的实现范围

- v5 使用增量加列/索引，未见本批重建或清空原媒体表；正式迁移测试覆盖早期库与 v4，旧 VIDEO 的未知元数据保留。原生 TrackingStore 仅将兼容版本放宽到 4～5，采集表和事务未随本批修改。
- 图片与视频日志各自保存原目标，共享选择器锁；视频无日志不取 lost-data，有效待恢复图片会阻止视频消费共享结果。正常持久复制、提交幂等、原目标校验、引用文件保护均在正式测试范围；上面的启动恢复缺陷单列，不能被正常导入测试替代。
- 视频复制及整文件对照每次只读 64 KiB；提交依据持久副本，封面缓存独立且可重建。新增两项独立探针确认目录 IO 期间释放最后需求不会开始原生生成，以及释放一个共享需求不会取消仍有效的另一请求。
- 图片查询、预览、排序和缩略图语义未整体改写。原 13 项独立探针确认日期选择、返回滚动、照片队列优先级及旋转问题没有在本次检查中复发。
- 已审查播放器路由覆盖、后台、销毁、迟到初始化和释放抛错分支；正常与显式释放失败回归通过，但平台创建失败需要修复上述 P2-1。

这里记录审查和测试支持的范围，不把没有覆盖的平台或故障分支写成已保证。

## 本轮实际验证

工作目录为 `D:\yixing-app`，结果记录在 `docs/qa/E03/review-20261013`。

| 命令或核对 | 实际结果 | 证据 |
| --- | --- | --- |
| `pwsh -NoProfile -File scripts/app.ps1 -Action check` | 格式、静态分析通过；**353/353，退出 0** | [默认检查日志](./E03/review-20261013/default-check.log)、[退出码](./E03/review-20261013/default-check.exit.txt) |
| `pwsh -NoProfile -File docs/qa/E03/review-20261013/run-review-probes.ps1 -Group original` | 原 E01 4、E02 4、兼容 U1 2、旋转 3，**13/13，退出 0** | [日志](./E03/review-20261013/original-probes.log)、[原样复制哈希](./E03/review-20261013/original-probe-hashes.json) |
| 同一脚本 `-Group review` | **2 通过、3 失败，退出 1**；两个问题均可复现 | [最终探针日志](./E03/review-20261013/review-probes.log)、[探针复制哈希](./E03/review-20261013/review-probe-hashes.json) |
| 修改状态文档前核对交付源码清单 | **176 项，无不匹配** | [源清单核对](./E03/review-20261013/source-audit-before.json) |
| `python docs/qa/E03/review-20261013/audit-review.py` | 原 17 个正式测试仅 database_test 有交付前的四处版本断言变化；95 张交付 PNG 的尺寸/哈希匹配，其中 Windows 17 张 | [审计日志](./E03/review-20261013/evidence-audit.log)、[详细结果](./E03/review-20261013/evidence-audit.json)、[版本断言差异](./E03/review-20261013/database-test-baseline.diff) |
| 固定/工作 APK SHA-256 | 两份固定与各自工作 APK 均匹配交付值 | [APK 审计](./E03/review-20261013/apk-audit.json) |
| `adb -s emulator-5554 shell pm path com.yixing.app.e03qa` 后读取安装包 SHA-256 | 安装包与固定隔离 APK 一致 | [安装哈希](./E03/review-20261013/installed-apk-sha256.txt) |
| 隔离包停止状态下只读导出 `e03_qa_v2.db` | v5，IMAGE=2、VIDEO=5，integrity_check=ok，foreign_key_check 无错误 | [数据库审计](./E03/review-20261013/evidence-audit.json) |
| `git diff --check` | 退出 0；仅已有换行符提示 | [日志](./E03/review-20261013/diff-check.log) |

新增探针仅临时复制到 `app/test` 运行，脚本在 finally 校验绝对路径后删除自身副本；正式测试未修改。播放器故障探针使用独立 isolate，避免未完成的静态所有权污染其他测试。本轮默认正式检查已经包含 E03 62 项，没有把交付方的另一次 62/62 定向执行计作本轮额外重跑。

## 交付证据与平台边界

正式固定 APK 为 270172375 bytes，SHA-256 `FCD6CE706A7E670E797056B53400CD5AD59EDF8B545420A352AF836228127622`；隔离固定 APK 为 270816193 bytes，SHA-256 `944CDD1E33554FD49710EDCAD0BF41B9A6D3912D9CC0AF2DF1EFFC1481E32DAA`。本轮没有重建、覆盖或重新安装这些产物。

抽看交付的 Windows 窄屏详情/时间轴/记录页与横屏照片，以及 Android verified 前缀的推进、暂停保持、回前台暂停图片，并对照动态 JSON 与原生 Release/Init 日志。推进画面分别为 00:01、00:03，暂停保持两张均为 00:05，返回前台仍显示“播放”。这些属于对交付方实际交互证据的复核；本轮没有新操作选择器或重跑 Android 播放交互，没有新渲染 Windows 页面，也没有把 95 张文件完整性通过写成 95 个业务场景验收通过。

当前连接的设备为 Android 15/API 35 模拟器 `emulator-5554`。本轮仅只读核对其已安装隔离 APK 和已停止隔离包的测试库，没有启动/停止包、改变方向设置、操作正式包或真实用户记录。原交付中不合格的系统页/诊断截图仍不作为有效业务证据。

Windows 没有真实视频后端；真实手机、Android 24～26、相册权限拒绝/撤销、选择期间 Activity/进程回收、低内存、长时耗电，以及 iOS/macOS 编译和设备相册/播放仍未验证。60 秒、100 MiB 和 1080p 继续作为未确认的工程初值。未执行新的 Android 构建、Lint/release/签名验收或完整供应链漏洞扫描。

## 状态与后续交接

已同步《开发计划.md》顶部/总览/E03 编号行、`conductor/tracks.md` 顶部与 E 摘要、`docs/agent-handoff.md` 及原自检报告的最新复审入口。旧交付报告、日志、截图、固定 APK 和 E01/E02 历史成果保留；规划忽略规则和上传范围不改。

修复交付需保留并原样重跑本轮 5 项独立探针，补充正式回归，重新运行默认检查和原 13 项探针；涉及的源码改变后应重新固定源码/APK 对应关系。实现方自检后仍记“待独立复审”，由后续复审关闭两项 P2。本轮最终变更范围见 [scope-audit.json](./E03/review-20261013/scope-audit.json)。
