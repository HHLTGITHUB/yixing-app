# E07 P2-1 / P3-1 修复自检

日期：2026-10-21（客户端 UTC-8），工程：`D:\yixing-app`

**交付状态：本批 P2-1/P3-1 修复待验收，待独立复审；E07、七图、E 阶段和双端未关闭。** 本轮是实现修复与自检，不作为独立复审通过的结论。原 [独立复审报告](../review-20261020/report.md) 及其失败、探针、截图和构建证据保留。

## 1. 目标与变更范围

- P2-1：授权和隐私页按真实注入的 `backupService` 显示本地备份能力，与本机记录页采用同一来源；未注入时不承诺可导出。正式启动入口当前 iOS 不注入备份，因此继续显示导出尚未开放
- 已接入时说明可选择已结束旅程及是否包含照片、视频原件，备份未加密，须妥善保管并确认保存完成；两个页面都说明普通用户恢复入口尚未开放，没有云同步或云备份
- 隐私页将备份、删除清理拆为独立说明卡片；旅程和地点仓储都注入清理服务时，说明应用保存、归属明确且不再被引用的媒体及缩略图按引用分批清理，共享、使用中、失败或安全未确认的文件保留，可在本机记录重试，不承诺一次清空空间；系统相册原件不受影响，逻辑删除元数据保留
- 清理能力未完整接入时，提示以对应删除确认框的规则为准，避免页面无条件承诺自动释放文件
- P3-1：在原正式跨页集成测试内检查旧封面，再检查更换后的历史页和旅记页 `JourneyCover.item.coverId`、其子 `PhotoThumbnail.media.id`，保留原仓储断言
- 新增三组正式路由回归：无备份/无清理、仅清理、备份加清理；同时覆盖无媒体、仅照片、照片加视频的构造。C07 原隐私测试调整未接入时的说明断言及滚动定位

生产改动仅有 `app/lib/app.dart`、`privacy_page.dart`、`authorization_page.dart`，正式测试为 `e07_integration_test.dart` 与 `c07_test.dart`。不改 SQLite、业务删除/导出逻辑、依赖、原生桥接、系统权限和构建配置。本次为现有缺陷修复，未引入新功能、开源源码或依赖，不涉及新增库检索与许可变更。

## 2. 验证命令与结果

Flutter 使用 `D:/yixing-tools/flutter/bin/flutter.bat --no-version-check`。以下除默认检查外均从 `app` 目录执行；Flutter/Dart 命令之间串行运行，未同时执行截图或另一条检查任务。

```powershell
flutter --no-version-check test test/e07_integration_test.dart --plain-name '授权与隐私'
flutter --no-version-check test test/e07_integration_test.dart test/c07_test.dart
pwsh -NoProfile -File scripts/app.ps1 -Action check
flutter --no-version-check run -d flutter-tester -t D:/yixing-app/docs/qa/E07/fix-20261021/page_preview.dart --dart-define=E07_CAPTURE_DIR=D:/yixing-app/docs/qa/E07/fix-20261021/windows
git diff --check
```

第一条是生产修复前的回归；第二条修正新增断言的选择范围后复跑。默认检查从工程根目录执行，保留默认测试并发参数。

| 验证项 | 实际结果 | 原始记录 |
| --- | --- | --- |
| 修复前新增回归 | 0 通过 / 3 失败，缺少恢复入口边界说明；退出码 1，符合缺陷回归预期 | `regression-before.log`、`.exit.txt` |
| 首次定向 | 23 通过 / 1 失败；新增“已结束旅程”断言同时匹配存储与备份两处文字，退出码 1 | `targeted.log`、`.exit.txt` |
| 最终定向 | 24/24，退出码 0，约 2 分 16 秒；其中 E07 9/9、C07 15/15 | `targeted-final.log`、`.exit.txt` |
| 默认检查 | 首次 521/521，退出码 0，测试约 3 分 46 秒；静态 0 问题，121 文件格式检查 0 变更；未降低默认并发 | `default-check.log`、`.exit.txt` |
| 双视口正式路由截图 | 18 张、18 项文字存在检查，0 Flutter 异常，退出码 0 | `windows/`、`windows.log`、`.exit.txt` |
| 差异检查 | `git diff --check` 退出码 0，仅有换行风格提示 | `diff-check.log`、`.exit.txt` |

首次定向的封面新断言已通过；失败是新增测试选择范围过宽，改为“可选择已结束旅程”定位备份说明，没有改变生产行为或放宽预期。失败日志原样保留。

定向日志仍有原 C07 `查看地点时间线` 点击落点在视口外的 warning（当前源码第 620 行，非本轮修改的隐私用例）；该用例报告通过不据此证明这次点击成功，本轮没有静音 warning 或扩大相关验收结论。

## 3. 页面取证与使用方式

取证程序启动正式 `YixingApp`，使用 E07 新建临时 SQLite 与真实清理、备份服务，按能力组合进入 `/authorization` 和 `/privacy`。数据库为空且为自制隔离测试，不读取真实用户数据，不调用系统保存或网络服务。查看授权页的“本机保存与隐私”，以及隐私页的“本地备份”“删除与文件清理”，分别核对已接入和未接入文案。

视口为 390×844 / 字号 1.0、360×800 / 字号 1.3，使用 Windows flutter-tester、Android 目标样式、本机中文字体和模拟安全区。截图不是 Android/iOS 真机，也不是 Windows 桌面发布包。`evidence.json` 的 `matches` 仅为组件文字存在检查，不表示视觉相似度或完整交互验收。

已查看 `contacts/` 内六组联系图，对应全部 18 张原始截图。两个视口的授权卡片、备份和文件清理说明均能自然换行，未见横向溢出或本轮说明文字被截断；360 宽 / 1.3 字号时后续卡片需继续滚动，不把单屏下方内容未全部显示视为丢失。已接入与未接入备份文案、仅照片和照片加视频说明均符合所注入能力。这里只检查本轮修改的两类页面，不据此更改七张设计图的完整视觉结论。

可从工程根执行 `pwsh -NoProfile -File docs/qa/E07/fix-20261021/make_contacts.ps1` 重建联系图，不覆盖原始 PNG。页面取证程序完成后主动退出，`windows.log` 末尾的 `Lost connection to device` 与退出码 0、已写入的 `evidence.json` 一起核对，不当成真机连接结果。

## 4. 保全与限制

- 本轮实际入场工作区 34 项，交付时 37 项；新增状态仅为本轮授权页、隐私页和 C07 测试三项原已跟踪文件，E07 测试与本轮 QA 仍归于原有未跟踪路径。HEAD 保持 `6cb91c1de1f273931b0c9de46876d5e2c6d914fd`，暂存区为空，见 `status-after.txt`、`preservation-final.json`；原差异、8 项拟改文件副本和旧 E07 证据哈希保存在忽略目录 `.runtime/e07-fix-20261021/`
- 原复审固定 262 项文件的对比见 `source-comparison.json`，本轮仅计划中的 5 项源码/正式测试变化；入场固定的旧 E07 证据 174/174 哈希不变，见 `evidence-preservation.json`
- 本轮没有重建或安装 APK，因此旧 APK 不包含本轮文案修复；未执行 ADB 设备核对、Android 构建/安装或真机操作，没有新增系统保存、视频解码、权限、后台定位或 iOS 的验证结论
- 原 E01/E02 稳定性观察及本轮复审指出的 E04 等待超时观察继续保留，本轮后续通过不证明旧失败根因已经定位
- 真实 4～8 小时出游、D01～D08、I02/I05 设备证据、弱网、定位与后台、视频和系统保存等边界不扩大；七图原 0/7 完整视觉通过、E01～E06 原限定范围保留
- 本轮待独立复审，不自行关闭 P2-1、P3-1 或 E07；未提交、未推送，不改变规划文档忽略规则及上传范围
- 已同步《开发计划.md》顶部总览、E 阶段及 E07 行，`conductor/tracks.md` 顶部与 E 行，`docs/agent-handoff.md` 顶部与当前交接段；历史复审结论原样保留，新修复状态仅记待验收
