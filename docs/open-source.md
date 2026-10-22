# 开源来源与采用记录

## E06 恢复边界修复（2026-10-19，待独立复审）

已有官方 [ffi 2.2.0](https://pub.dev/packages/ffi/versions/2.2.0) 提升为直接固定依赖，用于系统原子 mkdir 的字符指针分配/释放；无新增解析包或升级。Dart 官方 native 仓库、BSD-3-Clause、包哈希、无运行依赖、OSV 空响应及检索限制见 [本轮评估](./qa/E06/fix-20261019/dependencies.md)。未复制上游源码，Windows 实测与 Android 构建/实机、iOS 边界分列

## E04 历史页复用评估（2026-10-14）

本批先检索 GitHub 与官方资料，继续使用现有 Flutter 3.44.9 / Dart 3.12.2、sqflite 2.4.4（BSD-2-Clause）、go_router 18.0.1（BSD-3-Clause）与 E02 ThumbnailCache/PhotoThumbnail；没有新增 package 或提取上游源码。来源为 [sqflite 上游](https://github.com/tekartik/sqflite)、[固定 sqflite 版本](https://pub.dev/packages/sqflite/versions/2.4.4)、[固定 go_router 版本](https://pub.dev/packages/go_router/versions/18.0.1)、[Flutter 仓库](https://github.com/flutter/flutter)。发布页、上游近期活动、官方维护与既有跨平台使用共同支持继续复用；不只以 star 判断维护情况，也不因检索到新版本擅自升级已锁依赖

[infinite_scroll_pagination](https://github.com/EdsonBueno/infinite_scroll_pagination) 的懒加载、错误和重试组件与部分目标匹配，但仍需要自行维护 SQLite 条件、游标、代次保护和原返回上下文。本批现有 ListView.builder 已满足展示职责，没有引入该候选，因此不声称候选版本已在当前 SDK 验证，也没有新增其依赖树或分发义务。游标参考 [SQLite 滚动查询说明](https://www.sqlite.org/rowvalue.html)，采用兼容旧 Android SQLite 的显式二元条件；LIKE 规则参考 [SQLite 表达式文档](https://sqlite.org/lang_expr.html)

基本安全范围：所有用户条件通过占位符，LIKE 转义 `%`、`_` 与反斜杠；不拼接用户 SQL、路径或文件名，不加入网络请求/定位/反序列化；封面稳定 ID、复合外键及事务复核父对象，列表只读按页元数据，缩略图复用原有可取消需求。本批不新增原生依赖，锁文件与依赖来源由交付哈希核对。已核对 [sqflite 许可](https://github.com/tekartik/sqflite/blob/master/LICENSE)、[go_router 许可](https://github.com/flutter/packages/blob/main/packages/go_router/LICENSE)与现有 SDK 许可，保留原声明及关于页展示；未做全依赖安全审计，不把本次无新增依赖写成不存在已知或未知漏洞

| 项目 | 用法 | 许可证及状态 |
| --- | --- | --- |
| [RuoYi-Vue](https://github.com/yangzongzhuan/RuoYi-Vue) | 导入 springboot3 分支作为 server，3.9.2 / Spring Boot 3.5.16 | MIT，原许可证位于 server/LICENSE |
| [RuoYi-Vue3](https://github.com/yangzongzhuan/RuoYi-Vue3) | 导入 master 作为 admin，3.9.2 | MIT，原许可证位于 admin/LICENSE |
| [Flutter](https://github.com/flutter/flutter) | 官方 SDK、平台工程生成 | BSD-3-Clause，客户端依赖许可可在关于页查看 |
| [Flutter packages](https://github.com/flutter/packages) | go_router 18.0.1；material_ui 1.2.0；cupertino_ui 1.0.1 | BSD-3-Clause，UI 包为 Flutter 3.44.9 临时兼容约束 |
| [characters](https://github.com/dart-lang/core/tree/main/pkgs/characters) | 按用户可见字符校验旅程名称长度，1.4.1 | BSD-3-Clause |
| [image_picker](https://github.com/flutter/packages/tree/main/packages/image_picker) | 1.2.0，主动单张选图及 Android 丢失结果恢复；Android 0.8.13+25、iOS 0.8.13+9 由 pubspec.lock 固定 | BSD-3-Clause；LICENSE 内保留 aFileChooser 的 Apache-2.0 声明，未提取上游源码 |
| [path_provider](https://github.com/flutter/packages/tree/main/packages/path_provider) | 2.1.5，取得应用持久支持目录；Android 2.3.1、Foundation 2.6.0 由 pubspec.lock 固定 | BSD-3-Clause，应用只读取自身沙箱目录 |
| [sqflite](https://github.com/tekartik/sqflite) | 本地 SQLite 与桌面测试 | BSD-2-Clause |
| [Maven Wrapper](https://github.com/apache/maven-wrapper) | 固定 Maven 构建工具 | Apache-2.0，脚本保留上游声明 |
| [高德 Android 地图/定位合包](https://lbs.amap.com/api/android-sdk/guide/create-project/android-studio-create-project) | `com.amap.api:3dmap-location-search:11.3.100_loc11.3.000_sea9.8.1`，只引入一次，含地图 11.3.100、定位 11.3.000、搜索 9.8.1 | 高德专有 SDK；Maven POM 标示 Beijing Autonavi Tuqiang Technology Co., Ltd, Version 1.0，不按开源许可复用。使用与发布受[高德开放平台服务协议](https://lbs.amap.com/pages/terms/)及实际账号授权约束，配额与商业发布条件待 R03 后续核对 |

若依来源与下载包 SHA256 保存在 [upstream-lock.json](./upstream-lock.json)。上游代码保留，项目自己的新增业务不自动声明为 MIT；项目整体对外发布许可仍由用户决定

## 已评估但本轮未采用

E06（2026-10-19）将既有 `crypto 3.0.7` 提升为直接依赖，用于流式 SHA-256；无新解析包或版本升级。来源 [dart-lang/core](https://github.com/dart-lang/core/tree/main/pkgs/crypto)，BSD-3-Clause，保留包许可与现有关于页入口。Android 保存复用官方系统文档 API，未复制示例代码；维护、替代方案、依赖树和精确版本漏洞核对见 [E06 依赖评估](./qa/E06/20261019-implementation/dependencies.md)。

- [android/platform-samples](https://github.com/android/platform-samples)：Apache-2.0，仍维护的 Android 官方前台服务和位置权限参考；本轮只参考系统规则，定位实现继续使用已验证的高德合包，未复制示例源码
- [android/location-samples](https://github.com/android/location-samples)：Apache-2.0，2023 年已归档；不采用其旧前台服务实现
- [高德 Android O 后台示例](https://github.com/amap-demo/android-o-backgroundlocation)：旧系统版本示例，维护和 targetSdk 36 兼容证据不足，未复制其源码
- [WorldTrace](https://github.com/Katania91/world-trace-travel-journal)：公开代码使用受限协作许可，不能直接用于本项目再发布
- [flutter_background_geolocation](https://github.com/transistorsoft/flutter_background_geolocation)：Android release 需要商业授权，本轮不作为依赖
- [Traccar Client SDK](https://github.com/traccar/traccar-client-sdk)：Apache-2.0，可作为 B 阶段定位验证候选，尚未验证其协议、本地记录与本项目的适配

新增 SDK 时检查实际版本、原生依赖、许可和数据采集行为；公开仓库和免费调试能力不能直接推导为可免费商业发布

## E01 图片导入依赖核对（2026-10-07）

选择 Flutter 官方 packages 仓库及 flutter.dev 发布者的组件，原因是能够复用系统图片选择器、单次文件访问和 Android 官方丢失结果 API，适配现有 Flutter 架构，无需维护另一套原生相册实现。检索了 [官方版本说明](https://pub.dev/packages/image_picker/versions/1.2.0)、[目录组件说明](https://pub.dev/packages/path_provider/versions/2.1.5)与 GitHub 官方源码；维护判断结合仍有发布的平台实现、官方来源和社区实际使用，未只按 star 数决定。没有复制第三方示例源码

本轮新增 30 个解析依赖，完整版本、包来源和 LICENSE 文件哈希见 [依赖清单](./qa/E01/logs/dependency-licenses.json)与 `app/pubspec.lock`。image_picker/file_selector/cross_file/path_provider/xdg_directories/lifecycle 平台包属于 Flutter packages；jni 1.1.0、jni_flutter 1.0.4+1、jni_util 1.0.0、objective_c 9.5.0 来自 [Dart native](https://github.com/dart-lang/native)，args/http/http_parser/mime/package_config 来自 Dart 官方仓库，保留各包 BSD 声明。关于页通过 Flutter LicenseRegistry 展示依赖许可；应用自身与自制素材的分发许可仍由项目决定

Android 图片插件最低 API 24，与现有 Flutter minSdk 24 相同，原生 JVM 17 与工程相同；iOS 图片插件最低 13.0，与现有 Runner 相同。path_provider Android 使用 JNI 访问应用 filesDir，Foundation 使用 Objective-C API；没有为本批升级工具链或最低系统版本。iOS 只增加照片用途说明，选择时 `requestFullMetadata: false`，不加入相机或麦克风用途。桌面系统文件选择依赖一并解析，但平台实测范围按 QA 单列

Gradle 首次为 jni_flutter 的编译要求安装 SDK Platform 35 revision 2；APP 原 compileSdk/targetSdk 与已安装 Platform 36 保留。Windows 工程 D 盘与 Pub 缓存 C 盘的 Kotlin 增量路径报错后，在工程内关闭 `kotlin.incremental` 并完成 APK 重建，详细失败与通过证据见 E01 QA

本地 QA 素材/截图核对辅助使用 bundled [Pillow](https://github.com/python-pillow/Pillow) 12.3.0，已读取本机包元数据的许可证表达式 `MIT-CMU`；只生成自制纯色素材和核对 PNG，不加入 Flutter APP 依赖，也不复制 Pillow 源码。几何素材脚本使用 Windows/PowerShell 的 System.Drawing API，字体仅使用本机字体渲染，不复制或分发字体文件

安全核对重点是系统提供文件名、缓存复制和持久路径：[CVE-2024-54462 / GHSA-98v2-f47x-89xw](https://github.com/flutter/packages/security/advisories/GHSA-98v2-f47x-89xw)影响 image_picker_android 0.8.5+6～0.8.12+17，0.8.12+18 已修复，本轮锁定 0.8.13+25。应用持久文件另以自身 UUID 命名，校验实际内容、大小与解码，不使用外部文件名构造目的路径，不修改相册源文件。本功能不调用网络上传，不从依赖树出现 http 推断应用已经联网传照片；该核对不是完整供应链审计或所有漏洞已排除的声明

## E02 缩略图、预览与排序评估（2026-10-08）

本批继续使用本机固定 Flutter 3.44.9 / Dart 3.12.2、已有 path_provider 2.1.5 和 SQLite，不新增 package，不改 pubspec 或原生最低系统版本。检索 [Flutter 官方 GitHub](https://github.com/flutter/flutter)、[InteractiveViewer 官方说明](https://api.flutter.dev/flutter/widgets/InteractiveViewer-class.html)、[ImageDescriptor](https://api.flutter.dev/flutter/dart-ui/ImageDescriptor/encoded.html)及 [photo_view 官方仓库](https://github.com/bluefireteam/photo_view)和 [0.15.0 版本页](https://pub.dev/packages/photo_view/versions/0.15.0)。官方组件足以完成缩放、视口列表和有界图片解码；排序采用可发现的上移/下移与事务保存，不需要拖拽依赖

Flutter 为 BSD-3-Clause，继续保留 SDK 及现有依赖的 LICENSE 和关于页许可入口；没有提取或复制上游源代码。photo_view 0.15.0 为 MIT、仅依赖 Flutter，版本页显示稳定版本发布于 2024 年，具备现有社区使用；其缩放/画廊能力与本批需求重叠，本批不采用，未将未构建的版本写成兼容通过。维护判断参考官方仓库、发布记录与实际职责，不只按 star 数。Flutter 本机版本的构建和回归结果见 E02 QA，GitHub 的当前 master 不替代本机版本验证

安全范围：派生文件和临时标记均位于专用缓存目录，媒体 ID 编码为文件名，不使用外来路径作缓存名；只清理本次派生临时文件，不覆盖或回收原图。预览与缩略图无网络请求、上传或新权限。已查 [Flutter 官方安全入口](https://github.com/flutter/flutter/security)，E01 的 image_picker_android 修复版本继续保留；本批没有新增依赖树和原生组件，未声明已排除所有漏洞。缓存、解码上限、并发及存储校验见 [E02 QA](./qa/E02-checks.md)

## E03 视频依赖与原生能力评估（2026-10-12）

主动单段选择继续使用已有 image_picker 1.2.0；不通过选择器 maxDuration 裁剪源文件，不升级 Flutter 3.44.9 / Dart 3.12.2、Gradle、Kotlin、SDK 或其他既有 package。播放采用 [Flutter 官方 video_player](https://github.com/flutter/packages/tree/main/packages/video_player)，固定 video_player **2.10.1**、video_player_android **2.12.2**、video_player_avfoundation **2.12.1**；解析平台接口 **6.9.0**、Web 实现 **2.4.0** 与 html **0.15.7**、csslib **1.0.2** 由 pubspec.lock 固定。本轮共新增 7 个锁定包，没有升级原锁文件中的既有包，来源与 LICENSE 哈希见 [依赖核对](./qa/E03/logs/dependency-licenses.json)

选择依据是官方 flutter.dev 发布者、持续的平台发布和大量实际社区使用，以及与已有 Flutter Widget、应用生命周期和本机文件播放接口的适配；未只按 star 数作决定。[2.10.1 文档](https://pub.dev/packages/video_player/versions/2.10.1)列明官方后端为 Android、iOS、macOS 和 Web，没有 Windows 后端。本轮仅接入 Android/iOS 本机文件，不增加 Windows 播放器或网络视频。平台实现实际原生配置为 Android API 24 / JVM 17、iOS 13.0，与现有工程一致；Android 平台包的 Kotlin/Gradle 要求可由当前工程满足，实际构建结果见 E03 QA。iOS 仅核对配置和实现，未在 macOS 编译或设备验证

Flutter 播放器及 html/csslib 为 BSD-3-Clause，原包 LICENSE 保留，Dart 包由现有 Flutter 开源许可页收集。Android 后端新增 AndroidX Media3 **1.9.2**，包括 exoplayer、HLS、DASH、RTSP、SmoothStreaming 模块及其传递依赖，来源为 Google Maven / [androidx/media](https://github.com/androidx/media)，采用 Apache-2.0；未调用网络视频模块。完整上游许可原样保存在 [androidx-media3-LICENSE.txt](../app/assets/licenses/androidx-media3-LICENSE.txt)，并注册到现有“关于 → 开源许可”页，未提取或修改上游播放器源码

同时评估 [video_thumbnail 0.5.6](https://pub.dev/packages/video_thumbnail/versions/0.5.6)及其[上游仓库](https://github.com/justsoft/video_thumbnail)：MIT、Android/iOS 封面能力与需求相符，但仍需额外实现真实编码、时长、尺寸、支持能力校验和任务需求取消。本轮没有采用它，也未把未构建的候选写成兼容通过。元数据和封面使用 [Android MediaMetadataRetriever](https://developer.android.com/reference/android/media/MediaMetadataRetriever)、MediaExtractor / MediaCodecList，以及 [Apple AVAssetImageGenerator](https://developer.apple.com/documentation/avfoundation/avassetimagegenerator) / AVURLAsset 的系统 API；只新写最小 MethodChannel 桥接，没有复制示例源码。Android 24～26 缺少缩放读取 API 时先限制源像素，再缩放派生帧；27+ 使用系统缩放读取

安全检查包含：本机来源/包哈希、许可证、原生依赖及平台最低版本；媒体原目标事务校验、UUID 持久文件、64 KiB 有界读写、真实容器与解码信息、图片/视频共享选择器互斥、派生封面尺寸与串行生成，以及播放器释放失败后的新实例阻止。定向 [OSV querybatch](https://google.github.io/osv.dev/post-v1-querybatch/) 对上述 5 个视频 Pub 包与 Media3 exoplayer 1.9.2 未返回漏洞条目，见[请求](./qa/E03/logs/osv-request.json)与[响应](./qa/E03/logs/osv-response.json)。此结果不是完整原生传递依赖审计，也不代表已经排除所有未知漏洞。应用只播放本机持久路径，没有新增上传、同步、网络地址或相机/麦克风权限

QA 工具在被忽略的 .runtime/e03-tools 中固定安装 [imageio-ffmpeg 0.6.0](https://github.com/imageio/imageio-ffmpeg)，BSD-2-Clause；其 Windows wheel 中 FFmpeg **7.1** 含 GPL 编译配置，仅用于本机生成自制图形和正弦音测试片，不进入 APP、仓库或交付 APK。自制素材不含真实用户照片、轨迹或第三方影片，素材来源和参数见 [sources.json](./qa/E03/fixtures/sources.json)，供本项目 QA 复用，不另行宣布整个项目的对外分发许可。FFmpeg 的旋转使用[官方 display_rotation 选项](https://ffmpeg.org/ffmpeg.html)，以实际 Android 原生读取结果确认，而非仅按生成命令推断
