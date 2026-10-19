# E02 修复后的主 agent 独立复审

日期：2026-10-08。结论：**原两项 P2 已通过复审并关闭；本轮新增 1 项 P2，E02 仍待修复，独立复审未通过。**

本轮针对 [修复交付](./E02-fix-checks.md) 独立审查与验证。正式 284/284、原 E02 4/4、E01/U1 6/6 通过，但新增探针确认预览返回后的尺寸变化会使正常缩略图报读取失败，Android 15 模拟器也实际复现。原 [首轮复审报告](./E02-review.md)、原探针、截图及固定产物保留；未修改生产代码或正式测试，未提交、未推送。

## 新增 P2：预览返回后旋转屏幕使已显示缩略图读取失败

定位：[photo_thumbnail.dart 第 52–56 行](../../app/lib/features/media/presentation/photo_thumbnail.dart#L52)，相关机制在同文件第 159–172 行及 [thumbnail_cache.dart 第 175–190 行](../../app/lib/features/media/data/thumbnail_cache.dart#L175)。

照片已经成功显示时，打开预览会使详情路由被覆盖，组件释放自身的 ThumbnailRequest。返回时因为 _pixelsReady 为 true，第 54 行跳过 _requestThumbnail，保留的 _provider 仍绑定已释放的请求。之后网格宽度或 DPR 改变，ResizeImage 需要按新尺寸重新解析图片；loadRequestedImage 在第 181 行发现 request.active 为 false，直接返回取消错误。于是正常照片显示“缩略图无法读取，重试”。本轮实际验证的是尺寸变化/屏幕旋转，DPR 变化属于同一代码条件，未另外做设备操作验证。

用户可见复现步骤：

1. 打开含照片的地点详情，等待照片显示
2. 点击照片进入预览，再返回详情
3. 旋转为横屏，滚动至照片区
4. 原来正常的照片变为读取失败；手动点击一张的“重试”仅恢复该张

这是正常浏览路径的回归，不涉及删除原图或破坏缓存。建议让返回后需要重新解码的显示请求拥有有效需求，同时保留路由覆盖时取消旧排队任务、共享需求去重及普通返回保留图片流的行为。修复时应同时验证普通返回、返回后旋转/尺寸变化及原取消队列探针，避免重新引入已关闭的积压问题。

### 独立探针与修复前后对照

新增 [e02-fix-review-probes.dart](./e02-fix-review-probes.dart)，使用真实 PhotoThumbnail、YixingApp 路由、SQLite 隔离库和自制照片，没有替换被测生产组件。

| 新探针 | 修复前源码 | 本次修复源码 |
| --- | --- | --- |
| 未被路由覆盖，组件从 100 改到 160 | 通过 | 通过 |
| 已显示 → 路由覆盖 → 返回 → 从 100 改到 160 | 通过 | 失败：resizeErrorCount=1、rawImages=0 |
| 真实详情 → 照片预览 → 返回 → 390×844 改为 844×390 | 通过 | 失败：detailAfterRotationError=1 |

修复前对照使用已存在的完整环境 .runtime/e02-fix-probe-baseline/app。已核对 package_config 中 yixing_app.rootUri 指向该环境自身，缓存源码与修复前快照一致；同一组断言在旧源码 **3/3 通过**，在当前源码 **1 通过/2 失败**。对照运行用格式化前探针，最终留档版本只有格式差异。日志见 [修复前 3/3](./E02/logs/fix-review-20261008/new-probes-before-fix.log) 和 [修复后 1/2](./E02/logs/fix-review-20261008/new-probes-confirmed.log)。

早期真实路由夹具使用 tester.pageBack()，因中文返回按钮没有被该辅助方法找到而失败，已改为 tester.binding.handlePopRoute() 再确认。早期日志保留在 probes-initial.log，不作为最终真实路由缺陷证据；组件级探针的返回方式从一开始就正确。

### Android 15 / API 35 实际页面证据

设备为 emulator-5554 / sdk_gphone64_x86_64，使用已安装的独立测试包 com.yixing.app.e02qa。本轮未重建、未安装 APK。设备 base.apk 的 SHA-256 为 C993E62CC245A1E13540B1FD802FCAC3B5205FA55314DFBD08EF96D4B5C3CD38，与修复交付隔离包一致，见 [安装包哈希](./E02/logs/fix-review-20261008/installed-apk-hash.txt)。

从首页“全部”进入旅程列表与“旅记”，打开“照片与排序 · 测试数据”详情。照片首次显示正常，进入第一张预览显示 1 / 4，返回仍正常；改横屏后滚至照片区，3 张可见照片同时报错。点击第一张“重试”后第一张恢复，另两张仍失败。

| 操作阶段 | 实际截图 | 同名 XML 中的读取失败数量 |
| --- | --- | --- |
| 详情照片正常显示 | [android-detail.png](./E02/logs/fix-review-20261008/android-detail.png) | 0 |
| 第一张预览 | [android-preview.png](./E02/logs/fix-review-20261008/android-preview.png) | 0 |
| 普通返回详情 | [android-detail-return.png](./E02/logs/fix-review-20261008/android-detail-return.png) | 0 |
| 横屏后照片区 | [android-rotated-error.png](./E02/logs/fix-review-20261008/android-rotated-error.png) | 3 |
| 重试第一张后 | [android-retry-one.png](./E02/logs/fix-review-20261008/android-retry-one.png) | 2 |

![预览返回后横屏，三张可见照片读取失败](./E02/logs/fix-review-20261008/android-rotated-error.png)

以上 5 张为本轮关键页面证据。每张保存对应的新 XML、图片尺寸和 SHA-256，见 [设备与截图审计](./E02/logs/fix-review-20261008/android-regression-evidence.json)。其他导航与诊断文件保留但不计入关键图；android-detail-before-preview.png 实际为误点“修正”后的编辑页，已直接返回且未保存，不能按文件名作为详情证据。一次 uiautomator 空根节点已重取 XML。

结束时恢复 user_rotation=0、accelerometer_rotation=1，并 force-stop 隔离测试包。未编辑保存或进行排序；只读导出的库与交付后重开库逐行比对，4 条媒体的 id、sort_order、local_path、updated_at 均一致。正式包未操作，原独立测试库保留。

## 原问题关闭与独立验证结果

| 范围 | 本轮结果与证据 |
| --- | --- |
| 日期刷新竞态 P2 | 原探针通过，迟到刷新结束后 05-02 仍保持选中；结合源码和正式新增成功/失败/同日重选回归，原问题关闭 |
| 缩略图积压 P2 | 原探针通过，退出时只启动 2 项，后续解码序列 [384, 384, 1920]，16 项旧排队生成未继续执行；原问题关闭 |
| PNG 非阻断观察 | 三种截断缓存均重建为 8915 bytes，原图完整；仅缺 IEND 时公开解码逐像素对照仍一致。加固通过，不将其改称原图或显示损坏 |
| 正式检查 | 284/284，69 个 Dart 文件格式检查无改动，静态分析无问题，check 退出 0；[完整日志](./E02/logs/fix-review-20261008/full-check.log) |
| 原 E02 探针 | 原样 4/4 通过 |
| 原 E01 / U1 探针 | 4/4 与 2/2 通过，U1 两路滚动位置均 1981→1981；U1 兼容副本只适配已有首访夹具 |
| 新探针 | 1 通过/2 失败；与上述原探针合跑 13 项为 11 通过/2 失败，退出 1；[最终合跑日志](./E02/logs/fix-review-20261008/probes-final.log) |
| 修复交付证据 | 71 个源码文件的字节数/哈希、2 个固定 APK 及 2 个工作 APK 全部匹配；34 张 Windows 与 12 张 Android 原交付图哈希全匹配；[审计清单](./E02/logs/fix-review-20261008/evidence-audit.json) |
| 修复变更范围 | 对照修复前 158 项清单，生产只改日期时间轴、缩略图缓存、缩略图组件、预览页 4 文件；原 15 个正式测试未改，新增 e02_fix_test.dart；[范围核对](./E02/logs/fix-review-20261008/fix-delta-audit.json) |

查看了原交付的两种 Windows 视口联系页，联系页仅缩放排版用于审阅，没有覆盖原图。这些属于交付证据核对；本轮新执行的页面交互范围以以上 Android 复现为准，不把原交付截图冒称全部重新运行。

## 命令与复跑方式

本轮正式检查从项目根执行，临时复审探针当时尚未放入 app/test，所以正式通过数为 284：

~~~powershell
pwsh -NoProfile -File .\scripts\app.ps1 -Action check
~~~

原 E02、E01、兼容 U1 和本轮新探针分别复制到 app/test 的以下临时文件，再在 app 目录合跑。最终留档探针保存在 docs/qa，临时测试副本在复审结束后清理；正式测试不改。

| docs/qa 来源 | app/test 临时文件 |
| --- | --- |
| e02-review-probes.dart | qa_e02_original_review_test.dart |
| e01-main-review-probes.dart | qa_e02_e01_review_test.dart |
| E02/probes/a02-u1-compatible-probes.dart | qa_e02_u1_review_test.dart |
| e02-fix-review-probes.dart | qa_e02_fix_review_test.dart |

~~~powershell
& 'D:\yixing-tools\flutter\bin\flutter.bat' --no-version-check test --reporter expanded test/qa_e02_original_review_test.dart test/qa_e02_e01_review_test.dart test/qa_e02_u1_review_test.dart test/qa_e02_fix_review_test.dart
~~~

新探针也分别在 app 与 .runtime/e02-fix-probe-baseline/app 单独运行，命令为同一 Flutter test 入口加 test/qa_e02_fix_review_test.dart。探针依赖该环境已有 test/support/e02_fixture.dart 与 e02_page_test.dart；不要直接在 docs/qa 目录运行。

模拟器使用 D:\yixing-tools\android-sdk\platform-tools\adb.exe 操作隔离包，关键调用包含 shell pm path、shell sha256sum、exec-out screencap -p、shell uiautomator dump、shell settings put system user_rotation 1，以及结束时恢复原方向设置、am force-stop。只读库导出后用 [audit-android-and-contact.py](./E02/logs/fix-review-20261008/audit-android-and-contact.py) 核对媒体行、图片哈希及 XML，结果见 [android-audit.log](./E02/logs/fix-review-20261008/android-audit.log)。

## 基线、最终范围与限制

本轮起点是完整工作区 codex/b02-ios-testflight / 26a39921539ce9571fe49dcd11b22ee92a52ac3b，1173 个既有文件及规划哈希、相关源码副本、status/HEAD/分支保存在 .runtime/e02-fix-review-20261008。没有 reset、restore、clean、stash、提交或推送，也未更改依赖、数据库结构、忽略规则或上传范围。

最终范围见 [scope-audit.json](./E02/logs/fix-review-20261008/scope-audit.json) 与 [git diff --check](./E02/logs/fix-review-20261008/diff-check.log)：本轮生产源码、正式测试、原探针与 E02-review.md 保持不变；新增本报告、新探针及证据，只在原交付检查文档补最新复审入口，并同步开发计划顶部/阶段总览/E02 行与 conductor/tracks.md。临时运行副本已移除，原修复前环境的其他文件保留。

正式固定 APK SHA-256 仍为 671AFE3E43E9662B3D4ADF0063B88AFA76C48439E786C889F7958163AB3B17F7，隔离固定 APK 仍为 C993E62CC245A1E13540B1FD802FCAC3B5205FA55314DFBD08EF96D4B5C3CD38。本轮仅核对产物及运行已安装的隔离包，未重建、未重新安装。

Windows 正式检查与确定性探针、Android 15 模拟器的上述普通交互已覆盖。真实手机、双指缩放手势、系统相册/权限、选择中回收、低内存及 iOS 未验证；原两项竞态只在独立探针中验证，不声称在模拟器重现。E01 原关闭范围保留，E03～E05、图 04/06 整体、A02、D 与 I02/I05 不随本次复审关闭。
