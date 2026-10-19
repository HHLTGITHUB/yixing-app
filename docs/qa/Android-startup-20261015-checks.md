# Android Studio 启动失败排查与恢复

> 日期：2026-10-15，工程目录 `D:\yixing-app`
> 结论：本次启动故障修复自检通过，待用户在 Android Studio 复验；Windows Android debug APK 构建、UROVO i6310 Pro 安装与首页启动通过。E04 原 P2、历史初始化超时和其他业务/平台验收范围保留

## 故障与范围

用户从 Android Studio 运行 `app/lib/main.dart`，`assembleDebug` 在 `app/android/settings.gradle.kts:20` 应用 `dev.flutter.flutter-plugin-loader` 时失败，提示 `flutter_plugin_android_lifecycle-2.0.35/android` 目录不存在

本轮先检查工作区和开发文档。项目已有大量未提交修改，未覆盖或清理原有工作；未修改生产代码、正式测试、Gradle 配置、依赖声明、锁文件、密钥或忽略规则，未提交、未推送

## 对照与处理

1. 在 `app` 执行原依赖下的 `flutter build apk --debug --no-pub`，复现同一插件目录不存在错误，退出码 1
2. PowerShell 检查确认插件目录和 Android 构建文件存在，目录不是符号链接；使用本机 Java 17 的 `java.io.File.exists()` 检查普通和转义路径均为 `true`，`Files.exists()` 也为 `true`
3. 同一工程执行 `gradlew.bat help --no-daemon --console=plain`，新开的 Gradle 进程成功配置全部插件，退出码 0
4. 执行 `gradlew.bat --stop --console=plain`，实际输出 `1 Daemon stopped`；再执行第 1 步相同的 Flutter 构建命令，退出码 0，耗时 52.5 秒
5. 使用 Flutter 在已连接手机上构建、安装和启动，命令退出码 0；读取前台 Activity、进程并实际检查截图，确认已进入“忆行”首页

上述对照将问题定位到旧 Gradle Daemon 相关状态异常；旧进程为何将存在目录判为不存在，未继续定位到 Gradle/JVM 内部机制，不能写成已证实的缓存文件损坏或路径转义缺陷。[Gradle 官方文档](https://docs.gradle.org/current/userguide/gradle_daemon.html#sec:troubleshooting_the_daemon)也将停止并重启 Daemon 列为异常构建的排查步骤

本轮没有执行 `pub get`、缓存重装、依赖升级或 `flutter clean`。修复前后 7 个 Android 插件的名称、路径及 `native_build` 标记无变化，`pubspec.lock` SHA-256 均为 `43A9F07020661EBD0CF22DE6F82D166AF583FC2B9E2DBA66780203742E023F28`

## 命令与验证结果

Flutter 为 `D:\yixing-tools\flutter\bin\flutter.bat`，版本 3.44.9；直接执行 Gradle Wrapper 前，仅在当前终端设置 `$env:JAVA_HOME = 'C:\Program Files\Java\jdk-17.0.18'`。未修改系统 Java 配置

| 执行位置与命令 | 结果 |
| --- | --- |
| `app`：`flutter --no-color --no-version-check build apk --debug --no-pub`，停止 Daemon 前 | 退出码 1，复现插件目录不存在 |
| `app/android`：`gradlew.bat help --no-daemon --console=plain` | 退出码 0，所有插件加载成功 |
| `app/android`：`gradlew.bat --stop --console=plain` | 退出码 0，停止 1 个旧 Daemon |
| `app`：再次执行同一 Flutter APK 构建命令 | 退出码 0，`assembleDebug` 通过 |
| `app`：`flutter --no-color --no-version-check run --debug --no-pub --no-resident -d <设备ID> lib/main.dart`，设备 ID 脱敏 | 退出码 0，构建 62.3 秒、安装 13.8 秒、文件同步成功 |
| `adb shell getprop` 定向查询厂商、型号、系统版本与 API | UROVO / i6310 Pro / Android 12 / API 31 |
| `adb shell pidof com.yixing.app`、前台 Activity 定向查询与实际截图检查 | 进程存在，`com.yixing.app/.MainActivity` 在前台；首页显示“准备记录新旅程”及三入口，未显示初始化失败提示 |
| 根目录：`git diff --check -- README.md conductor/tracks.md docs/qa/Android-startup-20261015-checks.md` | 退出码 0，已跟踪文档差异无空白错误；README 有现有 LF/CRLF 提示，新建报告另作本次文件核对 |

安装前 `pm path com.yixing.app` 未找到该包，未卸载任何旧应用、清除应用数据或创建测试旅程。当前设备能启动，不等于此前 E04 隔离包的初始化超时已定位或关闭

## 证据、产物与恢复

本地原始证据位于被忽略的 `.runtime/android-startup-20261015/`：`build-before.log`、`gradle-no-daemon.log`、`gradle-stop.log`、`build-after-daemon-restart.log`、`flutter-run.log` 和 `startup-device.png`。日志留在本地，不把设备序列号写入本报告

- 构建前的旧 APK 已备份为 `app-debug.before.apk`，SHA-256 为 `665AEDDEB143445160F62155662077A68261B73BB9260BACCAFAA542FDAC911F`
- 本次真机启动使用的 APK 固定为 `app-debug.after.apk`，SHA-256 为 `35D09EF14A998EC6CCDE714D06FD981586F23215DFEFF576A4579B3B3FFDE36F`；工作产物仍位于 `app/build/app/outputs/flutter-apk/app-debug.apk`
- README、计划、tracks、插件生成清单、包配置和锁文件的处理前副本保存在同一目录；未覆盖历史 E04 固定产物

## 交付与限制

README 补充目录存在时重启 Gradle Daemon 的步骤，并区分真正缺包时的锁定依赖获取与缓存修复；《开发计划.md》顶部/A05 和 `conductor/tracks.md` 同步本轮结果

本轮没有修改业务代码，未重跑 Dart 正式测试或静态分析，未执行完整真机业务回归、定位授权、后台轨迹、媒体导入、旧库迁移或 iOS 检查。Android Studio 的 Run 按钮及断点调试仍待用户复验，不能把 CLI 启动成功记为全部 IDE 功能验收。A05 原用户验收记录保留，本轮故障修复记自检通过、待用户复验；E04 待修复及其他任务状态不因本次启动恢复而关闭
