# E02 旋转修复后的独立复审

日期：2026-10-12（本轮于 2026-10-09 开始，10 月 12 日继续并完成）。结论：**新增旋转 P2 在本地代码与 Android 15 模拟器普通交互范围通过并关闭；E02 本地功能范围复审通过。** 原日期刷新、缩略图积压两项 P2 的关闭结论继续保留。未发现本次修复引入的新阻断缺陷。

**验证限制：默认并行 check 曾为 289 通过/2 失败，单项复跑均通过，串行全量 291/291 通过。不能将本轮写成默认 check 291/291 通过。** 两项测试稳定性观察保留，真实手机及 iOS 等平台范围仍待验；E03～E05、图 04/06 整体、A02、D、I02/I05 不随本次关闭。

## 修复审查与问题关闭

本轮审查 [旋转修复交付](./E02-resize-fix-checks.md)，对照修复前快照确认生产只修改 [photo_thumbnail.dart](../../app/lib/features/media/presentation/photo_thumbnail.dart)，新增 [e02_rotation_test.dart](../../app/test/e02_rotation_test.dart)；原 16 个正式测试文件不变。

返回已显示照片时，组件调用 provider.resume 只恢复显示资格，保留现有图片流；真正重新解码时，provider 在 _load 内判断请求是否有效，必要时针对自身 media 取得新请求。异步读取捕获 current 请求，旧读取不会跨照片借用新句柄。覆盖路由、销毁和切换目标仍释放对应 provider 的需求，缓存层继续取消排队工作并处置迟到像素。审查重点涵盖普通返回零新增读取、旋转/DPR/缓存重载、反复覆盖及重载后再次取消。

原 [独立旋转探针](./e02-fix-review-probes.dart) 字节不改复制运行，3/3 通过。新增正式回归 7/7 单独通过，并包含在串行全量中；原 E02 4/4、E01 4/4、U1 2/2 原样合跑通过。迟到日期仍为 05-02，解码序列仍为 [384, 384, 1920]，U1 两路均为 1981→1981。三种截断缓存重建到 8915 bytes，仅缺 IEND 的像素对照仍一致。旧问题没有因旋转修复重新出现。

## 独立执行结果与失败保留

| 执行 | 实际结果 | 记录 |
| --- | --- | --- |
| 10 月 9 日 e02_rotation_test.dart 单独运行 | 7/7，退出 0 | 本会话工具输出，session 66996 |
| 10 月 9 日原四组探针合跑 | 13/13，退出 0 | 本会话工具输出，session 78486 |
| 默认 scripts/app.ps1 -Action check | 格式 70 文件无改动、静态分析通过；测试 289 通过/2 失败，退出 1 | 本会话工具输出，session 17498 |
| 两项失败分别单独重跑 | 各 1/1，退出 0 | session 13636、97365 |
| 中断前串行全量 | 最终结果不可恢复，不计通过 | session 8118 |
| 10 月 12 日串行全量 | **291/291，退出 0** | [完整日志](./E02/logs/resize-review-20261012/serial-full.log) |
| 10 月 12 日原四组探针再次落盘复跑 | **13/13，退出 0**，其中旋转 3/3 | [完整日志](./E02/logs/resize-review-20261012/original-probes.log) |

前期工具输出结论、失败细节和会话编号存入 [earlier-run-results.json](./E02/logs/resize-review-20261012/earlier-run-results.json)，该文件是输出摘录，不冒充完整原始日志。首次复制探针时相对目录错误，四个临时测试未加载；随后以绝对路径复制重跑通过，不算功能失败。

默认并行检查的两项失败分别为：

- e02_fix_test.dart 第 145 行固定比较首次两项已占槽任务的解码到达顺序。期望 priority-0、priority-1、priority-4、priority-3，实际 priority-1、priority-0、priority-4、priority-3。前两项并发任务在进入 decodeFile 前存在异步文件读取，先后到达可互换；预览 priority-4 仍先于显示需求 priority-3，未观察到优先级功能被破坏。后续应将前两项按集合核对，保留后续优先级和并发上限断言。
- e01_page_test.dart 第 452 行 pumpAndSettle 超时，单项与串行全量通过。当前证据表明运行方式相关的不稳定，未确定根因；不能仅因复跑通过宣布默认命令稳定。

这两项记为非阻断的测试稳定性观察，未修改测试、放宽断言或改变检查脚本。正式功能修复验收与默认并行检查的稳定性分开记录。

本次可复跑命令（工作目录 D:\yixing-app\app）：

~~~powershell
& 'D:\yixing-tools\flutter\bin\flutter.bat' --no-version-check test --concurrency=1 --reporter expanded
& 'D:\yixing-tools\flutter\bin\flutter.bat' --no-version-check test --reporter expanded test/qa_e02_original_review_test.dart test/qa_e02_e01_review_test.dart test/qa_e02_u1_review_test.dart test/qa_e02_fix_review_test.dart
~~~

第二条命令的临时文件依次来自 docs/qa/e02-review-probes.dart、e01-main-review-probes.dart、E02/probes/a02-u1-compatible-probes.dart 和 e02-fix-review-probes.dart。原样复制至 app/test，运行后已删除本轮副本。

## Android 15 模拟器独立实测

10 月 12 日续跑时 ADB 无连接设备，启动现有 Medium_Phone AVD，使用已安装的 com.yixing.app.e02qa，未重建、未重新安装 APK。设备 base.apk 哈希为 9CE2DB1FE6F3225C2DDED71F43F197A38418C30BDC4957B2223DB5D000064654，与固定修复隔离包一致，见 [安装包哈希](./E02/logs/resize-review-20261012/installed-apk-hash.txt)。首次冷启动出现 UI XML 空根节点及调用超时，待应用可读后重新获取，不将诊断作为页面通过证据。

从首页“全部”进入旅记和“照片与排序 · 测试数据”详情，四张照片正常；打开第一张预览显示 1 / 4，返回详情，关闭自动旋转并切横屏，再滑动至照片区。**三张完整可见缩略图均显示正常，第四张顶部可见，读取错误为 0。** 本轮补足的证据不是仅查找错误文案，也检查实际像素和图片节点。

| 阶段 | 本轮截图 | 验证 |
| --- | --- | --- |
| 竖屏详情 | [android-detail.png](./E02/logs/resize-review-20261012/android-detail.png) | 四张图片节点 |
| 照片预览 | [android-preview.png](./E02/logs/resize-review-20261012/android-preview.png) | 1 / 4 与照片显示 |
| 返回详情 | [android-return.png](./E02/logs/resize-review-20261012/android-return.png) | 图片保持，截图与初始详情哈希一致 |
| 横屏并滚至照片区 | [android-landscape-photos.png](./E02/logs/resize-review-20261012/android-landscape-photos.png) | 三张完整照片，错误数 0 |

![本轮独立复审：返回后横屏照片正常](./E02/logs/resize-review-20261012/android-landscape-photos.png)

上述四张关键图的原始尺寸、哈希及 XML 节点统计见 [android-evidence.json](./E02/logs/resize-review-20261012/android-evidence.json)。导航图及横屏顶部图另留，不计关键图。原交付 android-landscape-fixed.png 仅露出照片顶部，XML 图片高度为 14 px，单凭“错误数 0”不足以作完整照片视觉验收；本轮已补齐，无须以该证据缺口阻断修复关闭。

结束时恢复 user_rotation=0、accelerometer_rotation=1，force-stop 隔离包。只读导出数据库，与修复交付 emulator-after-rotation.db 比对，4 条媒体的 id、sort_order、local_path、updated_at 全部一致。本轮未编辑、排序、清库，未操作正式包。模拟器保持可用，未关闭其他设备。

## 产物、范围及状态同步

71 个交付源码字节数/哈希匹配；正式固定 APK 为 270172028 bytes / 5FF6986B96EEDF087A727AEA723A5C8329B9DBDE1963434530232E504F4074E9；隔离固定 APK 为 261222584 bytes / 9CE2DB1FE6F3225C2DDED71F43F197A38418C30BDC4957B2223DB5D000064654。独立核对见 [source-audit.json](./E02/logs/resize-review-20261012/source-audit.json)、[apk-audit.json](./E02/logs/resize-review-20261012/apk-audit.json)。原 8 张 Android 交付图哈希已在本轮前半段核对，记录见 [交付证据核对](./E02/logs/resize-review-20261009/delivery-audit.json)。Windows 仍只有交付方完成的 390×844 单张详情图，未完成的多场景夹具不算通过，本轮未新增 Windows 页面截图。

分支 codex/b02-ios-testflight、HEAD 26a39921539ce9571fe49dcd11b22ee92a52ac3b。复审文档修改前 1250 个文件基线位于 .runtime/e02-resize-review-20261009；该基线是在前期测试执行后保存，时间边界见 timing.txt。10 月 12 日续跑时全部哈希一致。本轮只新增复审报告、日志与截图，并在交付文档补入口、同步开发计划顶部/阶段总览/E02 行与 tracks 摘要；生产、正式测试和旧报告不改。最终 [scope-audit.json](./E02/logs/resize-review-20261012/scope-audit.json) 与 [diff-check.log](./E02/logs/resize-review-20261012/diff-check.log) 记录范围，未提交、未推送。

当前状态：**E02 本地功能范围已完成（旋转修复独立复审通过）；默认并行测试稳定性观察保留；真实手机、双指缩放、系统相册/权限、选择中回收、低内存、API 24/25 与 iOS 待验。** 不关闭其他任务或整套 UI 验收。
