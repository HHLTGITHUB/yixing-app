# A06/R03、I02 前台、I03 基础地图交付检查

> 日期：2026-09-24；工程：`D:\yixing-app`；分支：`codex/b02-ios-testflight`
> 最新状态：**I02 前台定位与 I03 基础地图的两项 P2 已修复，待主 agent 复审**。下文原始交付的 67 项测试与无设备结论保留为当时记录；本页末尾记录本轮 72 项测试、新 APK 和连接设备后的有限真机结果

## 本批实现范围

- 首页独立“打开地图”入口；不创建旅程、不写 SQLite，也不改变 ACTIVE/PAUSED/ENDED
- 先展示高德服务说明与隐私入口；用户同意才创建 Android 原生 `TextureMapView` 与 `AMapLocationClient`，拒绝后手动旅程仍可用。本机保存同意状态，地图页及“我的”均可重新选择或撤回
- Android 同时申请前台 FINE/COARSE 权限，识别精确、大致、拒绝、系统定位关闭和设置撤销；拒绝定位仍可看底图，不反复自动弹权限框
- 地图可拖动、缩放，首次有效定位自动居中；后续更新只移动标记，用户拖图后由“回到当前位置”主动居中。显示定位精度、原始时间、坐标系、缓存来源及失败码；地图加载、定位超时均有结束与重试路径
- 离开地图或 APP 退后台时停止、销毁定位客户端；地图视图跟随 Activity 暂停、恢复、销毁。旧客户端回调以原生代数及 Flutter 会话号过滤
- 非 Android 平台明确显示暂未支持；本批未增加 iOS Key、权限或原生依赖

## 接入、版本、来源和许可

采用官方 Android SDK 与小范围 Kotlin PlatformView / MethodChannel；未引入依赖 Google Play 服务的定位插件。固定 Maven 坐标为 `com.amap.api:3dmap-location-search:11.3.100_loc11.3.000_sea9.8.1`，一个合包含地图 11.3.100、定位 11.3.000、搜索 9.8.1。搜索代码本批不调用，未再叠加独立地图/定位包，避免重复类和原生库。APK 实际包含 arm64-v8a、armeabi-v7a 的高德地图及定位 `.so`；高德 11.x 不提供 x86_64 地图 `.so`，x86_64 模拟器不能代替目标 ARM 真机验收。

来源：[高德官方 Gradle 集成](https://lbs.amap.com/api/android-sdk/guide/create-project/android-studio-create-project)、[地图 SDK 下载与数据处理说明](https://lbs.amap.com/api/android-sdk/download)、[高德开放平台隐私政策](https://lbs.amap.com/pages/privacy/)。Maven POM 标示 `Beijing Autonavi Tuqiang Technology Co., Ltd, Version 1.0`，这是高德专有 SDK，不视为开源自由复用。测试 Key 不代表公开发布、商业使用、配额与后续发布证书已获授权；[服务协议](https://lbs.amap.com/pages/terms/)与实际账号条件需 R03 后续核对。

本机 Gradle 网络曾无法解析 Maven Central 域名；本轮从官方 Maven Central 下载**同版本** POM/JAR 到被忽略的 `.runtime/amap-maven` 供本机优先解析，工程保留 Maven Central 作为其他环境的正常来源。没有把 SDK JAR 提交进源码，也没有改动全局 Flutter、AGP、Kotlin 或 Java 版本。

## Key、包名与签名

- Android Key 写在被忽略的 `app/android/local.properties` 的 `AMAP_ANDROID_KEY=`，保留原 `sdk.dir`、`flutter.sdk`；也可用同名环境变量。Gradle 把值放入生成资源，Manifest 只引用 `@string/amap_android_key`。未配置时生成空值，页面显示配置不可用，不创建 SDK。源码、测试、本文和日志均不写真实 Key
- 用 `aapt dump --values resources` 在不输出内容的条件下核对实际 APK 的 `amap_android_key` 资源值与本机配置一致；不能只依据 Gradle 字段推断注入成功
- APK：`app/build/app/outputs/flutter-apk/app-debug.apk`，包名由实际 APK 的 `aapt dump badging` 核对为 `com.yixing.app`；minSdk 24，targetSdk 36
- 最终 APK 255,402,225 字节，SHA-256 `CED49AF9AEE6F0B7CB96AD89EA4844DAFC8EA164AE366FA93635754F3339E6EB`
- `apksigner verify --print-certs` 核对本次实际 APK 的 SHA-1 为 `9A:C2:F5:3F:EC:9A:BC:E3:55:68:18:CF:4A:AD:A5:BB:4D:99:9A:21`，匹配已提供的调试证书；本轮未生成或替换证书
- 当前 release 配置仍复用 debug 签名，发布证书和对应高德控制台 SHA-1 以后单独核对。已有旧包名与新包名可能对应不同应用数据目录；本轮未卸载、清库或迁移用户数据，真机更新路径需主 agent 检查

## 服务同意、权限、坐标与生命周期

- `configureFlutterEngine` 只注册桥接；保存的同意状态在地图页读取后、创建视图前重新送入 `MapsInitializer` 与 `AMapLocationClient` 各自的 `updatePrivacyShow/Agree`。撤回时停止定位、释放地图实例并传入未同意；系统权限与服务同意分别管理
- Manifest 仅增加网络、网络/Wi-Fi 状态、前台精确和大致定位，以及高德 `APSService` 内部定位服务。未申请后台定位、前台保活服务、电话、相机或无关存储权限
- `aapt dump permissions` 核对实际 APK 仅有上述网络与前台定位权限，另有 AndroidX 自动生成的应用内动态接收器保护权限；未出现后台定位、电话、相机、通讯录或存储权限。APK 中也核对到了 `APSService`
- 定位 8 秒间隔、15 秒 SDK HTTP 超时；页面首个结果 20 秒超时。只在地图页可见、APP 前台、同意且系统授权与定位开关允许时运行；没有启动高德地图内置定位第二链路
- 原始结果保留经纬度、精度、SDK 时间、`GCJ02` 或 `WGS84`、来源及成功/失败。GCJ02 直接上图；WGS84 仅在绘制标记时用高德官方 `CoordinateConverter` 转换，原值不改写。非法范围、无效时间/精度和 `(0,0)` 结果不作为用户位置。缓存结果保留 SDK 原时间，不改成当前时间
- 本批位置只在内存和地图页显示，不新建 `track_point`，不改 `place_event` 坐标，也不变更 SQLite 版本或现有 API 契约

## 修改文件

- `app/android/app/build.gradle.kts`、`app/android/build.gradle.kts`、`app/android/app/src/main/AndroidManifest.xml`、已有迁移路径 `app/android/app/src/main/kotlin/com/yixing/app/MainActivity.kt`
- `app/lib/features/map/data/map_gateway.dart`、`app/lib/features/map/presentation/map_page.dart`
- `app/lib/app.dart`、`app/lib/features/journeys/presentation/journeys_page.dart`、`app/lib/features/profile/presentation/profile_page.dart`
- `app/test/map_page_test.dart`、`app/test/app_test.dart`
- 本 QA、`开发计划.md`、`技术架构路线图.md`、`conductor/tracks.md`、`conductor/tech-stack.md`、`docs/open-source.md`、`docs/agent-handoff.md`

## Windows 检查与 Android 产物

| 命令 | 实际结果 |
| --- | --- |
| `pwsh -File .\scripts\app.ps1 -Action check` | 退出码 0；Dart 格式、静态分析通过；67 项正式测试全通过，其中原有 59 项有效断言未改，本批新增 7 项地图状态测试与 1 项首页入口/旅程状态测试 |
| `pwsh -File .\scripts\app.ps1 -Action apk` | 退出码 0；Android debug APK 构建通过，高德官方合包 Kotlin 接入编译通过 |
| `git diff --check` | 退出码 0；无空白错误，工作区既有 CRLF 提示仍在 |
| `aapt dump badging`、`apksigner verify --print-certs` | 已核对上面的实际 APK 包名与 SHA-1，不仅检查源码字段 |
| `D:\yixing-tools\android-sdk\platform-tools\adb.exe devices -l` | 退出码 0，只有表头，无设备；未执行安装 |
| `git grep -q` 核对本机测试 Key | Git 跟踪文件未发现该 Key；未输出 Key 内容 |

Widget 测试使用明确的内存 `MapGateway` 与地图占位，只验证页面和状态，不证明原生底图、真实 Key 鉴权或 GPS 精度。APK 构建也不能证明高德联网成功。

本批未执行 iOS 构建及 iPhone 真机测试；共享 Dart 代码通过 Windows 的 Flutter 格式、分析和 Widget 测试，不能替代 iOS 平台编译。

## 真机验证清单

| 项目 | 本轮结果 |
| --- | --- |
| 手机型号、Android 版本、安装、启动 | 无设备，待真机验证 |
| 首次服务同意、拒绝及撤回；真实高德底图与调试 Key 鉴权 | 待真机验证 |
| 户外短距离移动、位置更新、精确与大致授权 | 待真机验证 |
| 拖动、缩放、回到当前位置与原生返回手势 | 待真机验证 |
| 拒绝权限、系统设置返回、关闭再打开系统定位 | 待真机验证 |
| 断网与恢复后重试；后台、锁屏、返回后停止 | 待真机验证 |
| 多次进入退出与已有旅程、地点、文字、统计 | 待真机验证 |

尚未实现：I02 后台记录与轨迹保存、I03 旅程地图/地点查询/媒体、I05 锁屏出游验收、D 阶段自动地点识别及 iOS 高德接入。主 agent 应重点复审：同意前 SDK 无实例、进程重启后的隐私接口顺序、粗略授权与设置返回、MapView/定位客户端释放、回调代数隔离、SDK 原始坐标与缓存时间、无设备时的真机验收边界。

## 两项 P2 后续修复与复验（2026-09-24）

后续源码审查指出：已有位置后新定位会话无回调时，原 20 秒计时因 `_position != null` 失效；后台收到的 `mapReady` 被前台过滤丢弃，返回后可能误报地图加载超时。原有“复验通过”记录没有覆盖这两个场景。本轮先新增对应 Widget 回归，在旧实现上复现 3 项失败，再修改地图模块：

- 每次真正启动定位时单独清空本轮回调标记，成功或失败回调都结束本轮等待；20 秒无回调即停止客户端并递增会话号。保留的旧坐标显示为“上次位置”，SDK 原始时间不变。地图重试不重复启动已运行的定位客户端
- 地图加载事件携带 Flutter 创建编号，原生 `MapSurface` 创建和回调均传递该编号；旧实例的 `mapReady/mapError` 被丢弃。当前实例的地图事件即使 APP 在后台也会更新就绪状态；进入后台取消地图计时，恢复时仅对仍在加载的实例重新计时
- 地图测试适配器模拟视图创建，覆盖后台已完成、后台未完成、重试后旧实例回调；定位测试覆盖已有成功位置后重试无回调、恢复前台无回调。新增 5 项地图测试，原有正式断言未改

| 本轮命令 | 结果 |
| --- | --- |
| `flutter test --no-pub test/map_page_test.dart --reporter expanded` | 12 项地图测试通过；此前新增的 3 项针对性用例在旧实现上失败，修复后通过 |
| `pwsh -File .\scripts\app.ps1 -Action check` | 退出码 0；格式与静态分析通过；72 项正式客户端测试通过，包含原有 59 项 |
| `pwsh -File .\scripts\app.ps1 -Action apk` | 退出码 0；新 Android debug APK 构建通过 |
| `git diff --check` | 退出码 0；无空白错误，既有换行符提示仍在 |

新 APK 为 255,404,770 字节，SHA-256 `975D9A1032DE571F8C7ED217349508CDCAB91F898EF07BD573EDAB6FF3F0A2A1`。`aapt dump badging` 核对实际包名 `com.yixing.app`、minSdk 24、targetSdk 36；`apksigner verify --print-certs` 核对 SHA-1 仍为 `9A:C2:F5:3F:EC:9A:BC:E3:55:68:18:CF:4A:AD:A5:BB:4D:99:9A:21`。实际 APK 权限仍只有原有网络、前台 FINE/COARSE 与 AndroidX 动态接收器保护权限；`aapt dump --values resources` 不输出内容地核对 Key 注入匹配。

### 连接设备后的有限验证

本轮后段 `adb devices -l` 识别到 **UROVO i6310 Pro，Android 12 / API 31，720×1440**。在确认 `com.yixing.app` 与旧 `com.example.yixing` 均已安装后，仅对新包执行 `adb install -r`，返回 `Success`；未卸载、清除数据或迁移旧包数据。设备原有高德服务同意为已同意，FINE/COARSE 权限均已授权，本轮没有代替用户作新的同意选择。

新 APK 启动后从首页进入地图，实际屏幕可见高德底图及归属标识、当前定位标记、精确授权状态、约 75 米精度、GCJ02 和 SDK 定位时间；未见 Key 鉴权错误。这证明当前调试包在这台设备上能加载底图并取得一次有效位置，不代表其他签名、网络或设备均可用。只读验收截图曾保存在忽略目录用于当场观察，随后已删除；未记录、提交或输出实际经纬度。

本轮没有完成户外短距离移动、仅大致授权、拒绝后恢复、断网、地图手势逐项验证、锁屏或后台定位停止的真实设备测试。一次 Home 后用 `am start` 返回时进入首页，因此不能用这一步证明“同一地图路由从后台恢复”；两个 P2 的触发场景目前以 Widget 回归证明修复，仍需主 agent 独立复审和真机补测。iOS 构建与真机也未在本轮执行。
