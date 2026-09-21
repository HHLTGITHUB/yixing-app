# 框架验证记录

> 验证日期：2026-09-21
> 结论：Windows 本地框架检查通过，M0 平台验收尚未完成

## 验证环境

| 项目 | 实际环境 |
| --- | --- |
| 操作系统 | Windows 11 25H2 |
| Flutter / Dart | Flutter 3.44.9 / Dart 3.12.2 |
| Java | JDK 17.0.18 |
| Maven | 项目 Wrapper 3.9.16 |
| 本地数据库 | 隔离的 MySQL 5.7.17，端口 13306 |
| 本地缓存 | 隔离的 Redis 8.8.0，端口 16379 |
| 目标数据库与缓存 | MySQL 8.4 / Redis 7.4，Compose 环境尚未验证 |

本地服务使用 `D:\yixing-tools\dev-services`，没有连接或操作已有的 MySQL 3306、Redis 6380。检查结束后 13306、16379、18089 均已停止监听，数据目录保留。

## 本轮修复

- `sqlite3 3.5.2` 的 Windows 原生依赖已成功下载，历史下载超时未再复现
- `go_router 18.0.1` 的宽版本约束会解析到使用 `awaitNotRequired` 的新版 UI 包，而 Flutter 3.44.9 当前 SDK 不包含该注解
- 在 `pubspec.yaml` 临时固定 `material_ui 1.2.0`、`cupertino_ui 1.0.1`，保持 Flutter、路由和 SQLite 主版本不变
- 页面测试改用系统返回事件验证路由返回，避免依赖只识别 Cupertino 返回按钮的测试辅助方法

升级 Flutter 或 UI 包前，需要移除兼容约束重跑完整客户端检查，不能只更新锁文件。

## 验证结果

| 范围 | 命令 | 结果 |
| --- | --- | --- |
| Flutter 完整检查 | `pwsh ./scripts/app.ps1 -Action check` | 通过：依赖安装成功；11 个 Dart 文件格式无变化；静态分析无问题；4 项测试通过 |
| Flutter 页面 | 同上 | 通过：首页、创建入口、禁用的未实现记录按钮、系统返回、我的和隐私页面 |
| Flutter SQLite | 同上 | 通过：重开持久化、稳定 ID 防覆盖、时间倒序与删除过滤、状态及外键约束 |
| Android 调试包入口 | `pwsh ./scripts/app.ps1 -Action apk` | 环境受阻：依赖安装成功，随后明确报告未找到 Android SDK 并退出 |
| 本地配置 | `pwsh ./scripts/init-local.ps1` | 通过：识别已有 `.env`，没有覆盖或输出内容 |
| 本地服务启动 | `pwsh ./scripts/dev-services.ps1 -Native ...` | 通过：仅监听 13306、16379，读取到 `app_schema_history` 版本 1 |
| 后端构建与测试 | `pwsh ./scripts/server.ps1 -Action build -JavaHome 'C:\Program Files\Java\jdk-17.0.18'` | 通过：8 个 Maven 模块构建成功，3 项 APP 权限边界测试通过 |
| 后端启动与接口 | `server.ps1 -Action run` 后执行 `pwsh ./scripts/check-api.ps1` | 通过：APP 存活接口、匿名拦截、管理端验证码和 APP OpenAPI |
| 管理后台依赖 | 在 `admin` 执行 `npm ci` | 通过：按 `package-lock.json` 安装 527 个包，锁文件未重算 |
| 管理后台生产构建 | 在 `admin` 执行 `npm run build:prod` | 通过：Vite 完成 2542 个模块转换并生成生产文件 |
| 本地服务停止 | `dev-services.ps1 -Action stop -Native ...` | 通过：数据库和缓存正常停止，数据保留 |

`npm ci` 有上游废弃包提示，本机 npm 还提示旧的 `sass_binary_site` 用户配置将在未来版本失效；两项均未阻断当前构建，后续升级依赖或 npm 时重新评估。

## 仓库检查

- `app/pubspec.lock` 和 `admin/package-lock.json` 已保留，Maven Wrapper 固定到 3.9.16
- `.env`、本机配置、签名材料、日志、数据库、依赖目录和构建产物均在忽略范围
- `server/LICENSE`、`admin/LICENSE` 均保留上游 MIT 许可证，来源和导入校验记录见 [开源来源](../open-source.md)
- 项目自有代码的整体许可证尚未决定，当前没有新增根目录许可证
- Git 已初始化，但没有提交和远程仓库；当前文件仍全部未跟踪

## 尚未验证

- Android SDK 未安装，未完成 APK 构建、模拟器或安卓真机运行
- Windows 当前没有连接 iPhone 或安卓手机
- Windows 无法执行 iOS 编译签名；Codemagic 配置未连接账号，也未执行云端构建
- 未完成 iPhone 安装、后台定位、锁屏轨迹和真实出游测试
- 未验证 Compose 的 MySQL 8.4 / Redis 7.4 目标组合
- 未执行管理后台浏览器交互回归、生产部署或反向代理验证
- 真实登录、持续定位、地图、媒体上传、云同步和会员业务仍未实现

因此当前只能判定“本地框架检查通过”。M0 仍需 Android 工程实际运行；M1 仍需 macOS 云构建、签名和 iPhone 真机验证。
