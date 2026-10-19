# A06/R03、I02 前台定位、I03 基础地图主 agent 复审记录

> 复审日期：2026-09-24
> 复审结论：**代码与构建产物复验通过**，交付方的实现描述、APK 包名/签名/权限/Key 注入/测试项数与实际一致；批内 3 项 P3 已记录，不影响本批验收
> 范围：源码审查、APK 产物实测、依赖与忽略规则核对、测试清单清点；**无设备，真机底图、Key 鉴权和实际定位仍未验证**
> 复审未修改业务源码、正式测试、依赖或平台配置，只新增本记录并同步任务状态；本轮未提交、未推送

## 基线

以当前工作区为准，HEAD 为 `26a3992`（`codex/b02-ios-testflight`）。被复审对象为 `docs/qa/Android-map-location-checks.md` 所记交付。工作区内 C03～C07 的已验收改动与 Android 包名迁移仍未提交，不能把相对 HEAD 的全部差异归入本批。

## 独立复验证据

| 交付声称 | 复审实际做法 | 结果 |
| --- | --- | --- |
| APK 体积 255,402,225 字节、SHA-256 `CED49AF9…339E6EB` | 对现存 APK 直接计算 | 两项**逐位一致**，产物未被替换 |
| 包名 `com.yixing.app`，minSdk 24、targetSdk 36 | `aapt dump badging` | 一致 |
| 签名 SHA-1 `9A:C2:F5:…:21` | `apksigner verify --print-certs` | `9ac2f53fec9abce3556818cf4aada5bb4d999a21`，DN 为 `CN=Android Debug`，一致 |
| 仅网络与前台定位权限 | `aapt dump permissions` | 仅 INTERNET / ACCESS_NETWORK_STATE / ACCESS_WIFI_STATE / COARSE / FINE，加 AndroidX 自动生成的动态接收器保护权限；无后台定位、电话、相机、通讯录、存储 |
| 真实 Key 已注入，且不在 Git 跟踪文件 | `aapt dump --values resources` 取出 `string/amap_android_key`，与 `app/android/local.properties` 做不打印内容的比较；再 `git grep` 跟踪文件 | 两者均 32 位且内容相等；跟踪文件命中 0；`AMAP_ANDROID_KEY` 环境变量未设置 |
| 高德只提供 ARM 原生库，x86_64 模拟器不能替代真机 | `aapt list` 列出全部 `lib/` | `libAMapSDK_MAP_v11_3_100.so`、`libapssdk.so` 仅 arm64-v8a 与 armeabi-v7a；x86_64 下只有 `libflutter.so`、`libsqlite3.so`，结论成立 |
| Windows 67 项正式测试通过 | 清点全仓 `testWidgets(`/`test(` 声明 | 恰好 67 项，与新增 7 项地图测试加 1 项首页入口测试的分布吻合 |
| 原有 59 项断言未改 | `git diff app/test/app_test.dart` | 纯新增，无删除或改写既有断言 |
| 无设备 | `adb devices -l` | 只有表头，与声称一致 |
| Key 与 SDK 不会误入仓库 | `git check-ignore -v` | `app/android/local.properties`、`.runtime/`、`**/build/` 均已忽略，含 Key 的 APK 不会被提交 |

`.runtime/amap-maven` 本机离线优先解析路径指向忽略目录，其他环境仍回退 google()/mavenCentral()，未改变全局 AGP、Kotlin、Java 或 Flutter 版本。

## 重点审查项逐条结论

1. **同意前不实例化 SDK：成立。** `app/android/app/src/main/kotlin/com/yixing/app/MainActivity.kt:47-71` 的 `configureFlutterEngine` 只注册 MethodChannel 与视图工厂；工厂内 `MainActivity.kt:56` 的 `if (!hasConsent() || !hasKey()) return EmptyMapView(context)` 保证同意前不进入任何高德类构造。审查同时确认唯一触发路径：视图工厂只可能被 `app/lib/features/map/presentation/map_page.dart:328-340` 的 `AndroidView` 触发，而该分支只在 `consent == 'agreed'` 后渲染。
2. **进程重启后的隐私接口顺序：成立。** `MainActivity.kt:96-97` 在 `state()` 返回状态前，用本机保存的同意调用 `preparePrivacy(true)`，因此 Dart 侧读取状态、再构建 `AndroidView` 的顺序必然在隐私接口之后；`MainActivity.kt:114-120` 中 `updatePrivacyShow` 先于 `updatePrivacyAgree`，地图与定位两套静态接口都已覆盖。撤回后 `privacyPrepared` 落回 false，`state()` 在未同意时不会误调 `preparePrivacy(true)`。
3. **设置返回后的权限重查：成立。** `map_page.dart:207-221` 在 `resumed` 重新读取状态；打开系统设置会先产生 `inactive`，重查必然发生。`MainActivity.kt:99-101` 的 `canRequest` 在「已请求且不再弹框」时返回 false，页面此时提供「打开应用设置」（`map_page.dart:404-412`），不会反复自动弹权限框。
4. **MapView 与定位客户端释放：成立。** `MainActivity.kt:262-270` 依次 `setLocationListener(null)`、`stopLocation()`、`onDestroy()` 并置空；`MapSurface.dispose()` 用 `disposed` 防重入并回调 `clearSurface` 清理引用；`onDestroy` 另外清空 channel handler，视图工厂在创建新视图前先释放旧 `surface`。
5. **旧回调隔离：成立。** 原生用代数加实例身份双重判断（`MainActivity.kt:198` 的 `generation != locationGeneration || locationClient !== client || !foreground`），页面再用 `session` 过滤事件（`map_page.dart:125`、`:143`）。`app/test/map_page_test.dart:158-189` 用旧 session 事件验证不会覆盖新结果。
6. **缓存时间与坐标系：成立。** `recordedAt` 直接取 SDK 的 `location.time`，页面只做本地时间格式化，没有改成当前时间；`MainActivity.kt:234-254` 对 GCJ02 直接上图、对 WGS84 仅经官方 `CoordinateConverter` 的 GPS 类型转换后绘制标记，**回传 Flutter 的仍是 SDK 原始经纬度**，并拒绝非法范围、`(0,0)`、无效精度与时间和非 GCJ02/WGS84 的结果。

另外核对：地图页不引用任何 repository，`app/lib/features/journeys/presentation/journeys_page.dart` 只新增 `/map` 入口，`app/test/app_test.dart` 断言返回后当前旅程仍为 `TripStatus.active`，符合「查看地图不创建旅程、不写轨迹或地点」。`conductor/tracks.md`、`conductor/tech-stack.md`、`docs/open-source.md`、`README.md` 已同步，高德在开源清单中明确写作专有 SDK 且不按开源许可复用。

## 遗留问题

### 1. P3：ABI 描述容易被读成「APK 只有两个 ABI」

位置：`docs/qa/Android-map-location-checks.md:17`

原文「APK 实际包含 arm64-v8a、armeabi-v7a 的高德地图及定位 `.so`」在事实上正确，但未说明 APK 内还含 x86_64 的 Flutter 与 SQLite 库。结论不受影响，建议改为「高德地图与定位 `.so` 仅提供 arm64-v8a 和 armeabi-v7a」，避免后来者误判可运行架构。

### 2. P3：release 仍复用 debug 签名，与高德 Key 的 SHA-1 绑定冲突

位置：`app/android/app/build.gradle.kts:40-46`

高德 Key 绑定包名与签名 SHA-1，当前 release 复用 debug 证书，因此本机 debug Key 在正式发布证书下必然鉴权失败。交付方已在 QA 与 `conductor/tech-stack.md` 标注待后续核对，本批不作为缺陷，但发布前必须同步控制台 SHA-1 并单独验证。

### 3. P3：交付文件清单漏列 `README.md`、`AGENTS.md`

`docs/qa/Android-map-location-checks.md` 的「修改文件」未包含这两个文件，实际均有改动。仅影响清单完整性。

## 未验证边界

以下项目本轮**没有**任何证据，不能记为通过：真机底图渲染与调试 Key 鉴权、户外位置更新、精确与大致授权的实际行为、断网与恢复、锁屏、APP 退后台与反复进出页面后的停止行为、包名迁移后的真机升级路径。原因仍是 `adb devices -l` 无设备。Widget 测试使用内存 `MapGateway` 与地图占位，只验证页面状态转换，不构成原生、联网或 GPS 证据；APK 构建成功同样不能证明联网鉴权成功。

## 状态结论

批内交付记 **「复审通过，真机待验」**：代码与 Windows/APK 范围通过，不记 I02 前台定位与 I03 基础地图为真机已完成，也不据此推进 I02 后台记录、I03 地点查询与媒体、I05 锁屏实测或 D 阶段。复审未修改业务源码、正式测试、依赖与平台配置。

## 后续源码复查补充（2026-09-24）

本节晚于上面的早期复审结论。后续源码审查发现 **2 项 P2**，早期“复验通过”未覆盖这些场景：

1. 已有有效位置后点击重试或从后台恢复，新定位会话若 20 秒无回调，旧 `_position` 会令超时条件失效
2. 地图仍在加载时进入后台，`mapReady` 被统一的前台过滤丢弃，返回后可能误报加载超时

本次源码审查本身未执行测试、构建或设备检查，也未修改代码；审查者说明此前工具权限参数误传导致命令未运行。故早期 67 项测试与旧 APK 的产物核对仅是历史证据，不能算本次审查的独立重跑结果。

实现 agent 随后在 [交付检查补充](./Android-map-location-checks.md#两项-p2-后续修复与复验2026-09-24) 中记录了先失败再修复的回归、72 项 Windows 测试、新 APK 构建和一台 Android 设备上的有限地图验证。**最新状态为两项 P2 已修复、待主 agent 独立复审**；早期“复审通过”不覆盖修复后的代码，也不代表两项 P2 或完整真机验收已通过。
