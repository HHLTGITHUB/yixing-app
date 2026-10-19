# E02 两项 P2 修复交付检查

> 最新独立复审（2026-10-12）：**E02 旋转 P2 独立复审通过并关闭，本地功能范围已完成**。原四组探针 13/13、旋转回归 7/7、串行全量 291/291 通过，Android 15 模拟器返回后横屏完整照片正常；默认并行 check 曾 289 通过/2 失败，单项复跑通过，测试稳定性观察保留。真实手机/iOS 等边界待验，未提交、未推送，见 [旋转复审](./E02-resize-review.md)。以下保留原交付与自检历史。

> 最新旋转修复交付（2026-10-09）：**新增 P2 已修复，待独立复审**。预览返回后旋转会重新获得有效缩略图读取需求；定向旋转 7/7、原新探针 3/3、历史探针 10/10、正式 291/291，Android 15 横屏实测截图错误数 0。详见 [旋转修复交付](./E02-resize-fix-checks.md)。

> 最新独立复审（2026-10-08）：**E02 待修复，本轮独立复审未通过（新增 1 项 P2）；原两项 P2 已关闭**。预览返回后旋转屏幕会让已显示缩略图报读取失败，修复前后对照与 Android 15 模拟器均已确认。正式 284/284、原 E02 4/4、E01/U1 6/6 通过；新增探针 1 通过/2 失败，5 张本轮关键模拟器截图留档。详见 [修复复审报告](./E02-fix-review.md)。以下保留修复实现与自检历史，不能作为当前已验收结论

日期：2026-10-08。状态：**E02 两项 P2 已修复，待验收，待主 agent 独立复审**。本文只记录修复实现与自检，不代替新的独立验收。原 [复审报告](./E02-review.md)、[原探针](./e02-review-probes.dart)、失败结果、34 张原 Windows 图和 7 张原模拟器图保持原样

## 基线与复现

基于当前完整工作区 `codex/b02-ios-testflight` / `26a39921539ce9571fe49dcd11b22ee92a52ac3b` 修复。改前源文件、原测试/探针/报告、规划、status/HEAD/分支及哈希保存到既有忽略目录 `.runtime/e02-fix-baseline-20261008`；没有从旧 HEAD 建环境，没有 reset、restore、clean、stash、清库或改变上传范围

为避免修复中增量编译混入新代码，按改前快照在 `.runtime/e02-fix-probe-baseline` 重建只读复现环境，补入未变更的 E01 自制素材。原探针字节不改重新执行：**退出 1，1 通过／3 失败**，与复审一致，见 [完整改前复现](./E02/logs/fix-20261008/original-probes-pristine.log)。较早一次从项目根运行 Flutter test 未找到 pubspec，随后在 app 运行又因日期修复已进入编译而为 2 通过／2 失败；这些诊断记录保留，不把它们冒称完整改前结果

改前两个工作 APK 与原固定交付匹配，见 [改前清单](./E02/logs/fix-20261008/apk-before.json)。原 `.runtime/e02-delivery-20261008` 固定产物不覆盖。模拟器 `com.yixing.app.e02qa` 数据更新前 force-stop 后只读备份为 `.runtime/e02-fix-baseline-20261008/emulator-before.db`，SHA-256 `ADAA8AC99ECF6B40077F419C558EC2D7B3B13B54ED01E23E97AEB76BD67CD69B`，仅有原独立测试数据

## 修复策略与接口影响

**P2-01 日期选择优先：** ChoiceChip 主动选择经过 `_selectDate`，递增概览请求代次，使未结束返回刷新不能再应用旧 preferredDate、元数据或偏移。日期读取继续递增原日期/分页代次；旧日期后续读取与 post-frame 偏移也受原代次保护。概览自身正常刷新、编辑后的日期定位与未主动切换时的返回恢复仍沿用原契约

**P2-02 按需求调度：** `ThumbnailRequest` 绑定组件生命周期。最后一个显示需求释放后，未开始的任务从队列移除并以内部 request_cancelled 结束；共享同一媒体仍有其他组件或明确 get 调用时，保留原去重 Future。已开始的原生解码不强制中断；后续无需求时释放像素并不继续 PNG 编码/写入，重新被需要时仍可复用同一运行中任务

组件销毁、目标切换、显式重试都释放原句柄；路由覆盖或 TickerMode 关闭也释放需求，避免只靠 mounted 无法处理仍保留的后台页面。返回前台重新请求缓存。派生图片显示解码也绑定句柄；页面外的取消不报告未处理图片异常。预览请求同样有句柄，切换/销毁可撤销排队任务，迟到像素安全释放

调度为 **预览优先 → 当前组件请求／派生显示 → 明确后台 get**，同级 FIFO。共享最多两个任务的上限保持。当前页面及有限预取组件才持有显示需求，已无需求的任务不继续积压；不引入新的媒体框架、依赖、数据库结构、原图清理或平台生命周期变更

保留原 `get`、`loadPreview`、`loadCachedImage` Future 方法与注入约定，增加可释放请求方法用于页面。直接 get 表示明确调用方要读取结果，不能被另一个组件的释放误取消。这不是禁止后台 API 的全局队列硬容量策略；生产列表使用需求句柄，撤销失效工作并限制原图处理并发

**非阻断观察加固：** 缓存复用除来源标记和可解码性外，还校验自身生成 PNG 的完整末尾 IEND（参照 [W3C PNG IEND](https://www.w3.org/TR/png-3/#11IEND)）。缺尾时从完整原图重建；不声称这是全文件所有 chunk/CRC 审计。公开 decodeFile 的引擎容错行为未改，原仅缺 IEND 的逐像素对照仍成立，没有把原观察改称原图或显示损坏

## 正式回归与证据

新增 `app/test/e02_fix_test.dart`，12 项，覆盖旧返回成功／失败与同日期主动选择的日期/滚动隔离，共享需求/重复释放、取消后重新请求、运行中重新加入、预览/可见/后台优先级与并发、排队/运行中预览释放、切目标和路由覆盖/返回、IEND 重建。原 272 项和原探针没有删除、修改或放宽断言

原样复审探针的修复后输出：退出时解码开始 2 项，启动序列 **[384, 384, 1920]**；05-02 始终保持选中；三种截断均重建到 **8915 bytes**；仅缺 IEND 的原公开解码像素对照仍一致。门控只测任务启动顺序，不将人工等待时间当设备性能测量

新增夹具首次未推进真实 IO 所属 widget 帧，后续覆盖页没有 AppBar 而 pageBack 无法找到返回按钮。使用真实 IO zone 推进帧和系统返回操作后收敛，业务断言完整保留。日志留在 `docs/qa/E02/logs/fix-20261008`，不以中止的首次定向套件作为通过结果

最终结果如下；交付仍待独立复审

| 本轮实际命令 | 退出码与结果 |
| --- | --- |
| 根：`pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | **0，284/284**（原 272 + 新 12）；格式 69 文件/0 改动，analyze 无问题，见 [最终全量](./E02/logs/fix-20261008/full-check-stable.log) |
| app：原 `e02-review-probes.dart` 原样临时副本单独执行 | **0，4/4**，见 [原复审探针](./E02/logs/fix-20261008/original-probes-final.log) |
| app：原 E01 + U1 已有兼容副本 | **0，6/6**（E01 4、U1 2），U1 两路均 1981→1981，见 [结果](./E02/logs/fix-20261008/e01-u1-probes.log)。U1 仍仅原首访夹具差异，所有业务断言不改 |
| app：修复及 E02 原测试、原复审探针定向组合 | **0，55/55**，临时探针不并入正式数，见 [定向日志](./E02/logs/fix-20261008/targeted-final.log)；随后新增后台已显示目标变化回归纳入最终全量 |
| app：原 E01 编辑/删除断言单项 | **0，1/1**，见 [原用例](./E02/logs/fix-20261008/original-edit-delete-final.log) |
| 根：`pwsh -NoProfile -File .\scripts\app.ps1 -Action apk` | **0**，正式 Android debug，Gradle 123.9 秒，见 [日志](./E02/logs/fix-20261008/production-apk.log) |
| 根：`pwsh -NoProfile -File .\docs\qa\E02\build-android-qa.ps1` | **0**，隔离包重建，31.8 秒，见 [日志](./E02/logs/fix-20261008/qa-apk.log) |
| app：原截图入口 `flutter run -d flutter-tester`，以 `--dart-define=E02_CAPTURE_DIR=…/fix-20261008/screenshots` 指定新目录 | **0，34 张**，没有覆盖原图，Flutter 异常列表为空，见 [运行](./E02/logs/fix-20261008/visual-run.log)、[新截图清单](./E02/fix-20261008/logs/screenshots.json) |
| ADB：`install -r` 本轮隔离 APK | **0，Success**，仅更新已安装独立包，见 [安装](./E02/logs/fix-20261008/emulator-install.log) |
| bundled Python：`inspect-evidence.py` | **0**，34 张 Windows 及 12 张有效模拟器截图核对、只读数据库顺序比对，见 [结果](./E02/logs/fix-20261008/evidence-inspect.log) |
| 根：`git diff --check` | **0**，见 [差异检查](./E02/logs/fix-20261008/diff-check.log) |

后续全量暴露“普通返回重新启动已显示照片的异步 IO”边界，原 E01 编辑/删除用例超时。修复为保留已显示图片流，释放未完成需求；隐藏期间切换目标会清掉旧像素就绪标记，回前台读取新目标。原断言原样通过，新增后台目标变化回归。另保留 TickerMode 旧 API 的静态提示、一次括号修补过程的编译错误和两处括号规则提示日志，均已修正，最后成功结果以上述最终全量为准

## 新截图、模拟器与固定交付

Windows 新 34 张覆盖原两种视口与原全部场景，平台/引擎、字体、DPR、安全区和自绘素材策略与原交付相同；真实缩略图、预览下一张、排序与末页入口已查看。预览初始图有按钮从禁用到启用的短过渡，控制按钮的稳定显示以预览下一张与 Android 图对照；没有把瞬时动画当业务失败或永久隐藏。原 34 张及本次新图分别保留

模拟器为 **Android 15 / API 35 / sdk_gphone64_x86_64 / emulator-5554**，物理 1080×2400、DPR 2.625、字体缩放 1.0、系统默认字体。更新安装本轮独立包，保留原 62 个事件和 4 张自制图片，没有清库或使用正式包数据。本轮查看旅记 → 预览 1/4→2/4 → 返回 → 详情 → 第二张上移 → 保存 → force-stop → 重开同一事件。数据库由 **[2,1,3,4]** 调为 **[1,2,3,4]**，保存后与重开后完整媒体 ID/顺序相同

冷启动首次 dump 无根节点，另一次重开阶段抓到主页/加载状态而未到目标页，后续使用新文件名、`am start -W`、前台包名和新 XML 校验后才继续。未到目标页的诊断图片不计通过。有效 **12 张**图片及 XML 全部属于 `com.yixing.app.e02qa`，见 [模拟器证据](./E02/fix-20261008/logs/emulator-evidence.json)。操作后已停止独立包；真实手机、双指缩放手势、系统相册/权限、选择中 Activity/进程回收、低内存、API 24/25 与 iOS 未验证，两项竞态没有冒称在模拟器复现

新固定目录为 `.runtime/e02-fix-delivery-20261008`，保存源码副本/哈希、新 APK 与隔离数据库。原 `.runtime/e02-delivery-20261008` 两份固定产物保持原样。新清单见 [artifacts.json](./E02/logs/fix-20261008/artifacts.json)

| 固定产物 | 大小 | SHA-256 |
| --- | ---: | --- |
| [yixing-e02-fixed-debug.apk](../../.runtime/e02-fix-delivery-20261008/yixing-e02-fixed-debug.apk) | 270172028 bytes | `671AFE3E43E9662B3D4ADF0063B88AFA76C48439E786C889F7958163AB3B17F7` |
| [yixing-e02-fixed-qa-debug.apk](../../.runtime/e02-fix-delivery-20261008/yixing-e02-fixed-qa-debug.apk) | 261222119 bytes | `C993E62CC245A1E13540B1FD802FCAC3B5205FA55314DFBD08EF96D4B5C3CD38` |

## 文件与状态

生产只修改 **4** 个文件：`app/lib/features/journeys/presentation/place_timeline_page.dart`、`app/lib/features/media/data/thumbnail_cache.dart`、`app/lib/features/media/presentation/photo_thumbnail.dart`、`photo_preview_page.dart`。新增正式 `app/test/e02_fix_test.dart`，原 15 个正式测试文件保持原样

新增本文、`docs/qa/E02/fix-20261008` 截图/证据核对与独立包操作脚本、`docs/qa/E02/logs/fix-20261008` 日志和产物清单；同步 `E02-checks.md` 顶部、开发计划顶部/总览/E02 行及 tracks 摘要。原 `E02-review.md`、原探针、原截图、E01 导入修复、依赖/数据库/原生/底部导航保持，临时 app/test 探针移除，范围见 [核对](./E02/logs/fix-20261008/scope-audit.json)

**E02 两项 P2 已修复，待验收，待主 agent 独立复审。** 这是本地修复自检与模拟器普通交互补验，不是独立复审通过，不关闭 E02 整体、图 04/06、E03～E05、A02、D 与 I02/I05 或双端平台。未提交、未推送
