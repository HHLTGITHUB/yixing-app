> 最新独立复审（2026-10-14）：**P2-2 追加修复通过并关闭；P2-1 本地关闭保留，E03 本地功能范围复审通过**。主 agent 默认一次 377/377、最新 4/4、原审查 5/5、历史 13/13 通过。新 APK 未安装，真机/iOS 等边界及 E02 稳定性观察保留，见 [最新独立复审](./E03-journal-review.md)。以下历史正文与失败记录保留，不作为当前未关闭状态

> 最新 E03 日志保护追加修复交付（2026-10-14）：**E03 待验收，P2-1 本地关闭范围保留，P2-2 追加修复待主 agent 独立复审**。恢复失败改为读取并核对同一操作/目标的最新日志，清理未确认或日志不可读时保留现场。新增正式 9 项、定向 68/68、最新探针 4/4、原审查 5/5、历史 13/13；默认首次 376 通过/1 个 E02 超时，单项复跑通过，再次默认 377/377，原稳定性观察保留。新正式/隔离 debug APK 已重建，未安装；旧设备仅只读核对，真机/iOS 和中途暂停等边界不变。历史报告/探针/产物保留，未提交、未推送，见 [追加修复自检](./E03-journal-fix-checks.md)

以下保留原复审与历史交付，当前状态以顶部最新交付及后续独立复审为准

> 最新独立复审（2026-10-14）：**P2-1 本地关闭，P2-2 同类日志保护遗漏未关闭，E03 仍待修复**。正式 368/368、原审查 5/5、历史探针 13/13 通过；新增恢复探针 2 通过/2 失败。详见 [修复独立复审](./E03-fix-review.md)。以下历史正文保留，不能据旧状态判断当前验收结果

# E03 两项 P2 修复交付与自检

日期：2026-10-13。状态：**E03 待验收，待主 agent 独立复审**。本轮针对 [独立复审](./E03-review.md) 的两项 P2 交付修复和回归证据，原未通过结论与探针保留，由后续独立复审决定是否关闭问题。未提交、未推送，不关闭 E 阶段、整图 03/04/06、A02、I03 或双端平台验收

## 现状、范围与基线保护

分支仍为 `codex/b02-ios-testflight`，HEAD 仍为 `26a39921539ce9571fe49dcd11b22ee92a52ac3b`。读取开发计划、技术路线图、conductor 与媒体模块、原交付及最新复审。开工前保存 183 项源码/测试/相关文档、工作区 diff/status 和 4 个 APK 哈希，并备份两份工作 APK，见 [基线脚本](./E03/fix-20261013/save-baseline.ps1) 与 `.runtime/e03-fix-baseline-20261013`

生产修改仅限 [video_playback_lease.dart](../../app/lib/features/media/data/video_playback_lease.dart) 和 [video_import_service.dart](../../app/lib/features/media/data/video_import_service.dart)。新增三个正式测试文件共 15 项；原正式测试和夹具保持原样。依赖、SQLite v5、原生代码、相册权限和页面布局没有随修复改变，没有 reset、restore、clean、stash、清库或改忽略规则。修复对比见 [production-fix.diff](./E03/fix-20261013/production-fix.diff)，最终范围及哈希核对见 [delivery-audit.json](./E03/fix-20261013/delivery-audit.json)

继续使用先前已评估并固定的 Flutter 官方 video_player 2.10.1 / Android 2.12.2，来源、BSD 许可和原生依赖说明见 [E03 开源评估](../open-source.md#e03-视频依赖与原生能力评估2026-10-12)。本轮核对本机锁定包的真实 initialize/dispose 实现，没有升级、提取或修改第三方源码，没有增加依赖树或重新声明完整漏洞审计

## 修复方案与实际行为

### P2-1：真实控制器平台创建失败

初始化原有 20 秒上限继续保留，释放单独增加 3 秒等待上限。平台 create 已抛错但上游 dispose 卡在未完成的创建 Future 时，释放等待会有限结束，当前页面收到“重新启动应用”提示，串行队列能够结算。发生释放错误或超时后继续保存控制器及未知占用；重试、切换媒体和重复 release 不创建第二实例，也不反复调用 dispose。迟到的 dispose 完成不自动解除失败占用，需要重启应用

没有把释放超时当成已确认释放，也没有取消或强制终止原生 Future。3 秒属于本次工程等待初值，极慢设备即使稍后完成释放，也可能进入需要重启的保守状态；不能据此宣称原生资源已回收。若初始化本身不返回，现有 20 秒初始化等待和独立释放预算分别生效

新增 [真实控制器回归](../../app/test/e03_platform_create_failure_test.dart) 使用真实 `VideoPlayerController` 和公开 `AndroidVideoPlayer` 适配，仅在 Pigeon 原生创建消息边界注入明确错误，没有替换 initialize/dispose。模拟时间推进 4 秒后页面不再转圈；重新加载、换到另一媒体均显示重启提示，原生创建次数仍为 1，原生 dispose 次数为 0。它是 Windows 中的真实 Dart 控制器故障回归，不是设备原生故障注入。新增 [释放等待回归](../../app/test/e03_dispose_timeout_test.dart) 验证普通释放 Future 挂起时有限结算、播放先暂停、迟到完成后仍拒绝新实例；原迟到初始化、释放抛错和页面生命周期测试继续保留

### P2-2：启动恢复已删除原目标

恢复先校验日志的原目标，再决定是否读取系统丢失结果和素材；对 `_selected`、`_save` 显式 await，使异步保存错误进入恢复补偿。保存自身在父对象校验早于 ownedPath 登记而失败时，仍按原日志确认本次副本的归属、路径和引用，避免默认把清理视为完成

本次未提交副本且引用查询成功时，删除副本后才清日志；有效或软删除 IMAGE/VIDEO 行引用的文件保留，其他媒体行不改。目录解析、引用查询或副本删除失败时保留原文件和原日志，下次恢复继续清理，不启动新的选择，也不消费其他媒体的系统丢失结果。清日志失败仍保留现有可重试语义，不承诺 E05 全局孤儿文件扫描

新增 [恢复回归](../../app/test/e03_recovery_fix_test.dart) 共 13 项，使用真实隔离 SQLite 的地点/旅程软删除，覆盖引用正常/未知、故障后再次恢复、IMAGE/VIDEO 有效与软删除引用、无源日志不消费选择器结果、目录不可访问、删除失败和首轮恢复校验之后才失效的异步保存路径。删除失败用 IOOverrides 只注入 delete 异常，目录与 SQLite、引用查询保持真实；素材头和原生元数据替身明确标为单元测试数据，不作为解码能力证据

## 实际验证命令与结果

所有正式检查在 `D:\yixing-app` 的当前完整工作区执行，没有用干净 HEAD 替代用户工作区。证据独立保存至 `docs/qa/E03/fix-20261013`，原复审目录和日志没有覆盖

| 命令或检查 | 结果 | 证据 |
| --- | --- | --- |
| `pwsh -NoProfile -File docs/qa/E03/fix-20261013/run-probes.ps1 -Group review -Label before` | 修复前原样 5 项：2 通过、3 失败，退出 1，复现两项 P2 | [修复前日志](./E03/fix-20261013/before-review.log)、[复制哈希](./E03/fix-20261013/before-review-hashes.json) |
| 同一脚本 `-Group review -Label after` | 修复后原样 **5/5，退出 0** | [日志](./E03/fix-20261013/after-review.log)、[哈希](./E03/fix-20261013/after-review-hashes.json) |
| 同一脚本 `-Group original -Label after` | 原 E01/E02/兼容 U1/旋转探针 **13/13，退出 0** | [日志](./E03/fix-20261013/after-original.log)、[哈希](./E03/fix-20261013/after-original-hashes.json) |
| `flutter --no-version-check test --concurrency=1 --reporter expanded`，指定原 E03 五文件和新三文件 | 补最后一项删除故障回归前 **76/76，退出 0** | [定向日志](./E03/fix-20261013/targeted-check.log) |
| `flutter --no-version-check test --reporter expanded test/e03_recovery_fix_test.dart` | 最终恢复回归 **13/13，退出 0** | [日志](./E03/fix-20261013/recovery-final.log) |
| `pwsh -NoProfile -File scripts/app.ps1 -Action check` | 最终默认格式、静态分析通过；**368/368，退出 0**，包括原 353 和新增 15 项 | [默认日志](./E03/fix-20261013/default-check.log)、[退出码](./E03/fix-20261013/default-check.exit.txt) |
| `pwsh -NoProfile -File scripts/app.ps1 -Action apk` | 正式 Android debug 构建成功，退出 0 | [日志](./E03/fix-20261013/apk.log) |
| `build-android-qa.ps1 -PrepareOnly` 后在隔离 app 目录 `flutter --no-version-check build apk --debug -t test/support/e03_android_preview.dart` | 隔离 Android debug 构建成功，退出 0 | [准备](./E03/fix-20261013/qa-prepare.log)、[构建](./E03/fix-20261013/qa-apk.log) |
| `adb -s emulator-5554 install -r` 隔离 APK | 成功，仅安装 `com.yixing.app.e03qa` | [日志](./E03/fix-20261013/install.log) |
| `device-audit.py before` / `after` | 停止状态只读导出；v5、IMAGE=2、VIDEO=5，完整性/外键通过，媒体行与文件哈希、原方向设置保留 | [安装前](./E03/fix-20261013/device-before.json)、[安装后](./E03/fix-20261013/device-after.json) |
| `freeze-delivery.ps1` / `audit-delivery.py` | 新固定源码与工作源码、正式/隔离 APK 对应，旧固定 APK、原测试和 95 张原交付截图保留 | [固定日志](./E03/fix-20261013/freeze-delivery.log)、[审计](./E03/fix-20261013/delivery-audit.json) |
| `git diff --check` | 退出 0，原换行符提示保留 | [日志](./E03/fix-20261013/diff-check.log) |

最后一项删除故障回归在 76 项定向完成后补入并独立通过，最终默认全量已包含最终 E03 77 项；上述各次执行有重叠，不把它们相加为独立测试数量。原 5 项与 13 项探针临时复制后逐项核对哈希，finally 仅清理脚本创建的副本

失败记录如实保留：新引用保护夹具初次遗漏 media.content_type，4 项在建数据阶段失败，补齐新夹具后 76/76 通过，见 [初次定向日志](./E03/fix-20261013/targeted-check-initial.log)。我曾把历史探针与默认检查同时启动，临时探针中的 5 个 print 被 analyze 计入而导致默认首次退出 1；清理临时副本后单独执行默认 367/367，补删除故障回归后最终默认 368/368。未修改原探针、lints 或正式断言来绕过检查，见 [首次默认失败](./E03/fix-20261013/default-check-initial.log)和 [367 项检查](./E03/fix-20261013/default-check-before-delete-probe.log)

## Android 新包实测与证据限制

设备为 Android 15/API 35 的 `emulator-5554`，未操作正式包或真实用户库。安装前保存隔离包的数据库、持久 files 与配置至 `.runtime/e03-fix-device-backup-20261013/sandbox-before.tar`。首次包含 app_flutter 的备份超时，该目录为 APK 解包缓存；随后仅备份持久数据成功，再执行覆盖安装，未清 userdata，见 [初次备份日志](./E03/fix-20261013/device-before-initial.log)

本轮新包可显示记录页 7 份本机素材（2 照片/5 视频）、地点详情 4 段视频与照片封面，并可初始化、播放、重播和退出后重新进入同一素材。快速采样画面及进度从 00:01 到 00:02、00:04，视频内自制时间戳也推进，见 [00:01](./E03/fix-20261013/android/13-playing-fast-b.png)、[00:02](./E03/fix-20261013/android/14-paused-fast-a.png)、[00:04](./E03/fix-20261013/android/15-paused-fast-b.png)及 [采样时间/哈希](./E03/fix-20261013/play-smoke.json)。后两张文件名包含 paused，但实际仍在播放，本报告按画面实际状态归类，不作为暂停通过证据

播放结束位置切后台再回来显示“重播”，没有自动播放；退出重开同一素材后显示 00:00 / 00:08 与“播放”，无错误或重启提示，见 [返回前台](./E03/fix-20261013/android/21-foreground-final.png)、[重新进入](./E03/fix-20261013/android/23-reopened-ready.png)和 [原生日志](./E03/fix-20261013/native-logcat.log)。原生读取再次记录横屏/竖屏/旋转 90° H.264 的 8023 ms 元数据，并拒绝过长、不支持编码和损坏素材，见 [native-evidence.json](./E03/fix-20261013/native-evidence.json)

本轮暂停尝试受语义树导出等待影响，8 秒片已播完后找不到“暂停”，没有取得中途暂停保持的有效证据；原交付的暂停及后台证据保留，不作为本轮新重跑。首次启动截图仍为 splash，语义树导出失败并读到旧 Settings XML，保留诊断文件但不计业务通过；本轮辅助脚本随后增加导出成功检查，不再读取失败后的旧语义树。其余加载或诊断截图也不作为业务通过数量。此修复未变更播放按钮实现

## 新固定产物与后续独立复审

新固定目录为 `.runtime/e03-fix-delivery-20261013`，旧 `.runtime/e03-delivery-20261012` 保留。正式 debug APK 为 **270172375 bytes**，SHA-256 `39E5A52349C69A9DECE787843D345DCF0674EBB7B4F7B10E448935FA8683F935`；隔离 debug APK 为 **270816682 bytes**，SHA-256 `992EF349005C9C5EE901A78D2F6000EFEAACD22A8E10CB2C265052A73E6C1D9F`。固定、工作与安装包对应值见 [delivery-apks.json](./E03/fix-20261013/delivery-apks.json)与安装后审计；源码固定清单含最终代码、测试、交付文档和本轮脚本，见 [清单](./E03/fix-20261013/delivery-source-manifest.json)

Windows 中验证真实 Dart 控制器和 Android 适配的错误返回，但没有 Windows 视频后端。设备上未注入原生 create/dispose 故障；真实手机、Android 24～26、相册权限拒绝/撤销、选择期间 Activity/进程回收、低内存与资源耗尽、长时耗电，以及 iOS/macOS 编译/设备播放仍未验证。未重跑系统视频选择器，未执行新的 Android Lint/release/签名验收。60 秒、100 MiB、1080p 和本次 3 秒释放等待仍为工程初值

开发计划顶部/总览/E03 编号行、tracks 摘要、交接和原自检入口已同步为 **E03 待验收，待主 agent 独立复审**。独立复审请以原样 5 项探针、最终 15 项新增正式回归、默认 368 项检查、新固定源码/APK 为依据，重点检查未确认释放继续禁止新实例及清理未确认时原日志保留。E01/E02 原关闭范围、稳定性观察、历史报告与失败证据均保留
