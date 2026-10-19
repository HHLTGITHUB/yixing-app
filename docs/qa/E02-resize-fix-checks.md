# E02 预览返回后旋转缩略图修复交付检查

> 最新独立复审（2026-10-12）：**E02 旋转 P2 独立复审通过并关闭，本地功能范围已完成**。原四组探针 13/13、旋转回归 7/7、串行全量 291/291 通过，Android 15 模拟器返回后横屏完整照片正常；默认并行 check 曾 289 通过/2 失败，单项复跑通过，测试稳定性观察保留。真实手机/iOS 等边界待验，未提交、未推送，见 [旋转复审](./E02-resize-review.md)。以下保留原交付与自检历史。

> 日期：2026-10-09。状态：**新增 P2 已修复，待独立复审**。本报告记录本轮实现与针对性验证，不代替主 agent 独立验收；未提交、未推送。

## 问题与修复

独立复审发现：照片缩略图已显示后进入预览，详情页被路由覆盖时组件释放了 `ThumbnailRequest`。返回时旧 `ImageProvider` 仍保留该已释放句柄；旋转或 DPR/尺寸改变会触发 `ResizeImage` 重新解码，读取被当作取消，页面显示“缩略图无法读取，重试”。

本轮只修改 [photo_thumbnail.dart](../../app/lib/features/media/presentation/photo_thumbnail.dart)：

- 把需求句柄和图片提供者绑定在同一生命周期对象上，组件销毁、切换目标和离开路由时继续释放需求
- 普通返回继续复用已显示的图片流，不重新启动原图或缩略图 IO
- 返回后若尺寸变化、DPR 改变或图片缓存淘汰，提供者在真正发生新解码时重新取得有效 `ThumbnailRequest`
- 旧提供者不跨照片借用句柄，目标切换仍使用新提供者

新增针对性正式测试 [e02_rotation_test.dart](../../app/test/e02_rotation_test.dart)，共 7 项；原正式测试文件未改。

## 验证结果

| 验证 | 结果 |
| --- | --- |
| 改前原样新增复审探针 | 1/3 通过、2/3 失败：覆盖后 resize 和真实详情旋转失败 |
| 修复后原样新增复审探针 | 3/3 通过 |
| 新增旋转回归 | 7/7 通过，含覆盖后 resize、真实详情旋转、预览中旋转返回、DPR/图片缓存重载、排队后再次覆盖取消 |
| 原 E02 探针 | 4/4 通过 |
| 原 E01 探针 | 4/4 通过 |
| U1 兼容探针 | 2/2 通过，timeline/tracks 均 1981→1981 |
| 正式检查 | **291/291 通过**；格式检查与静态分析无问题 |
| Android 隔离 APK | 当前源码重建退出 0，安装包与工作副本 SHA-256 一致 |
| Android 15/API 35 实测 | 详情→预览→返回→横屏后无“缩略图无法读取，重试”；预览与横屏详情截图错误数均 0 |
| `git diff --check` | 通过 |

Windows 临时实际截图夹具生成了 390×844 的真实详情页截图；后续场景在 Flutter test engine 等待时卡住，已停止临时夹具，未将未完成场景写成通过。Android 实际截图与 XML 保存在 [resize-fix-20261009/logs/android](./E02/resize-fix-20261009/logs/android)，其中竖屏 1080×2400、横屏 2400×1080，均只属于 `com.yixing.app.e02qa`。

## 产物与证据

- 修复前工作区基线：[`.runtime/e02-resize-baseline-20261009`](../../.runtime/e02-resize-baseline-20261009)
- 修复后固定目录：[`.runtime/e02-resize-delivery-20261009`](../../.runtime/e02-resize-delivery-20261009)
- 运行日志：[resize-fix-20261009 日志](./E02/logs/resize-fix-20261009)
- Android 证据：[android-evidence.json](./E02/logs/resize-fix-20261009/android-evidence.json)
- 新增正式回归：[e02_rotation_test.dart](../../app/test/e02_rotation_test.dart)

本轮修复后的 APK：

| 产物 | 大小 | SHA-256 |
| --- | ---: | --- |
| 正式 debug APK | 270172028 bytes | `5FF6986B96EEDF087A727AEA723A5C8329B9DBDE1963434530232E504F4074E9` |
| 隔离 Android QA APK | 261222584 bytes | `9CE2DB1FE6F3225C2DDED71F43F197A38418C30BDC4957B2223DB5D000064654` |

## 边界

真实手机、双指缩放手势、真实系统相册/权限、选择过程中 Activity/系统进程回收、低内存、API 24/25 和 iOS 仍未验证。两项历史 P2 仍以 [E02-fix-review.md](./E02-fix-review.md) 中的独立复审通过记录为准；本轮只处理新增旋转回归，不扩大 E03～E05、图 04/06、A02、D 或 I02/I05。
