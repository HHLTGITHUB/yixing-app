# E01 两项 P2 修复交付检查

日期：2026-10-07。状态：**两项 P2 已修复，E01 待验收，待主 agent 独立复审**。本记录为修复自检，不能代替新的独立验收结论。原 [E01 审查报告](./E01-review.md)、[独立探针](./e01-main-review-probes.dart)和失败日志保持原样；[初次交付](./E01-checks.md)正文保留，顶部仅补本次修复入口

## 修改前基线与复现

仍在完整工作区 `codex/b02-ios-testflight` / `26a39921539ce9571fe49dcd11b22ee92a52ac3b` 修复。改前保存分支、HEAD、status、相关文件和范围哈希，位于既有忽略目录 [.runtime/e01-fix-baseline-20261007](../../.runtime/e01-fix-baseline-20261007/)。没有使用 reset、restore、clean、stash，没有覆盖范围外已有成果，也未提交/推送

本轮修改前把原探针原样复制到临时 `app/test/qa_e01_fix_original_probe_test.dart`，实际重跑为 **1 通过 / 3 失败，退出 1**，与审查结论一致，见 [修复前日志](./E01/logs/fix-20261007/original-probes-before.log)。临时副本已删除，原探针字节与断言未修改

改前正式 APK 实际为 **231340988 bytes / EA5F17430D9A4D7CBD3D1D1D8D4C3DD366E3FC859EFC74C7D143CBE4EA27E536**，与初交付清单不同。保存 [改前元数据](./E01/logs/fix-20261007/apk-before.json)，并在本地基线 `artifacts/app-debug-before.apk` 保留原文件，未把它认作已核对的 E01 交付。其生成来源仍无法据此确定

## 修复内容和行为

生产只修改 `app/lib/features/media/data/image_import_service.dart`，正式测试只在 `app/test/e01_media_test.dart` 新增回归。没有改表结构、依赖、页面布局、选择器适配、权限状态或轨迹/原生生命周期

**P2-01 旧日志结算顺序：** 新请求先按日志的操作 ID 查询已有提交，并检查未提交操作原目标的归属和软删除状态，然后才判断是否为不同目标。已提交的 A 操作不会阻止 B 新建操作；未提交但原事件/旅程已删除的操作可以结束日志，允许有效 B 导入。原目标仍有效且确实待重试时继续返回 `pending_import`，保留原 ID/目标/源路径，不能改绑到 B。未知数据库读取失败不会被当作目标已删除，也不会丢弃日志

同目标重试已提交操作保持原幂等结果；不同目标在结算后使用新的操作 ID。非 Android 启动仍不调用 Android 丢失结果 API，但首次主动添加会先结算旧日志，因此重建服务后也能解除失效操作的阻塞。旧日志清理暂时失败时，已经确定完成/失效的旧状态不会被误当作待重试操作；后续新日志使用现有原子替换写入，写入失败仍报错，不伪造成功

**P2-02 中断副本恢复：** 文件存在之后还要通过有界读取、格式/尺寸/解码校验，才可作为恢复来源。空文件、部分 JPEG 等不可用副本会回退到原源缓存，确认源缓存有效后，才替换本操作未被任何媒体记录引用的坏副本，再按原 ID/目标提交。完整持久副本在源缓存已丢失时仍可独立恢复。没有扩展全库媒体清理

回退复制再次失败保留原日志供重试；被其他媒体行引用的文件不删除、不覆盖。保存后的大小、MIME、内容和幂等提交继续沿用原检查；数据库提交前仍复核父软删除状态。验证未修改用户相册原图

## 本轮正式回归

新增 **18 项**，原正式 214 项保留，修复后共 **232 项**。新增覆盖：

- Android 恢复配置开启/关闭下，成功但清日志失败后跨事件添加，以及提交失败后原事件/原旅程删除，再向有效目标添加
- 旧操作查询失败时保留原日志，不启动新选择器；真正有效待重试操作的原有保护断言继续通过
- 空副本、部分副本、完整副本且源丢失，分别通过启动恢复、显式重试和同事件添加恢复，保留原操作 ID、目标、真实大小/内容与幂等
- 部分副本回退再次复制失败，再次重试仍恢复原操作；坏副本被其他媒体行引用时不覆盖既有数据

数据均为本次临时目录、隔离 SQLite 和既有自制 `tiny.jpg`。不调用真实系统相册或真实进程杀死，不读用户旅程库/相册

## 实际命令与结果

Flutter 为 `D:\yixing-tools\flutter\bin\flutter.bat`，日志均为本轮执行，保留原失败记录

| 执行位置与命令 | 结果 |
| --- | --- |
| app：原探针临时副本 `flutter.bat --no-version-check test test/qa_e01_fix_original_probe_test.dart`（修复前） | 退出 1，1 通过 / 3 失败；[日志](./E01/logs/fix-20261007/original-probes-before.log) |
| app：同一原探针原样复制重跑（修复后） | **退出 0，4/4**，旧日志两个失败和部分复制失败全部通过；[日志](./E01/logs/fix-20261007/original-probes-after.log) |
| app：`flutter.bat --no-version-check test test/e01_media_test.dart test/e01_page_test.dart` | **退出 0，66/66**；[日志](./E01/logs/fix-20261007/targeted.log) |
| 根：`pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | **退出 0，格式 59 文件/0 改动，analyze 无问题，232/232**；[日志](./E01/logs/fix-20261007/full-check.log) |
| 根：`pwsh -NoProfile -File .\scripts\app.ps1 -Action apk` | **退出 0**，140.9 秒，重建正式 debug APK；[构建日志](./E01/logs/fix-20261007/apk.log) |
| 根：`pwsh -NoProfile -File .\docs\qa\E01\build-android-qa.ps1` | **退出 0**，33.7 秒，重建隔离 QA 包；[日志](./E01/logs/fix-20261007/qa-apk.log) |
| `git diff --check` | **退出 0**；[日志](./E01/logs/fix-20261007/diff-check.log) |
| 原交付截图尺寸/哈希 | **18/18 匹配**，见 [本轮核对](./E01/logs/fix-20261007/screenshots-audit.json)；页面未改，没有重做或扩大视觉验收 |
| `adb devices` | 退出 0，无设备；[本轮日志](./E01/logs/fix-20261007/devices.log) |

全量检查仍有 C07 原有屏幕外负向点击警告，既有覆盖局限保留。正式数量不包含临时独立探针，不使用历史检查数量替代本轮结果

## 产物、范围与剩余限制

重建正式 APK 和隔离 QA APK 后，已将固定交付副本保存在既有忽略目录 `.runtime/e01-fix-delivery-20261007`，复制前/固定副本/复制后工作目录文件三次 SHA-256 一致。大小、SHA-256 与源码哈希记录在 [修复产物清单](./E01/logs/fix-20261007/artifacts.json)。初交付清单和审查清单不覆盖，不将前次不匹配 APK 重新描述成匹配。固定副本便于之后工作目录 APK 再次变化时仍可核对本次交付

| 固定产物 | 大小与 SHA-256 |
| --- | --- |
| [正式 app-debug.apk](../../.runtime/e01-fix-delivery-20261007/app-debug.apk)，`com.yixing.app` | 270172028 bytes，`1487CDD76C47C0F8367A270BE1D11C93A5F7F37EA5A4D06E6F360F70187C8368` |
| [隔离 e01-qa-debug.apk](../../.runtime/e01-fix-delivery-20261007/e01-qa-debug.apk)，`com.yixing.app.e01qa` | 260829250 bytes，`92D036A8BE6934CA0C8E2CC2DA55A2C221462F7CD4BDDB5CD80A4B291C763359` |

范围哈希核对见 [scope-audit.json](./E01/logs/fix-20261007/scope-audit.json)。新增本记录、修复日志/清单；计划顶部/E 总览/E01 编号行与 tracks 同步为 **两项 P2 已修复，E01 待验收，待主 agent 独立复审**。原审查报告仍记录首轮未通过，P2 是否验收关闭由后续独立复审确定

Android 真机系统选图、取消/返回、权限和真实 Activity/进程回收仍未验证；iOS 编译、安装、真实相册分别未验证。Windows 磁盘状态与恢复探针不能替代这些平台证据。E02～E05、图 04 整体、A02、D 阶段、I02/I05 与原有上传/备份等后续边界不扩大
