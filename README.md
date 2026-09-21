# 忆行

旅行记录 APP 的开发框架：Flutter 手机端、若依 Java 后端、Vue3 管理后台

当前交付的是可继续开发的骨架。APP 登录、持续定位、地图、媒体上传、云同步和会员业务尚未实现；管理后台登录不代表 APP 登录已经完成

代码统一维护在 [HHLTGITHUB/yixing-app](https://github.com/HHLTGITHUB/yixing-app)，本地 `origin` 使用 `https://github.com/HHLTGITHUB/yixing-app.git`。客户端、管理端、后端和项目文档都在这个仓库中维护

## 工程结构

```text
app/                    Flutter 页面、SQLite、Android 和 iOS 工程
admin/                  RuoYi-Vue3 管理前端
server/                 RuoYi-Vue springboot3 后端
  ruoyi-travel/         忆行独立 APP 业务与安全边界
  sql/yixing/           APP 版本化建表脚本
scripts/                本地配置、启动与检查
docs/contracts/         数据和接口约定
docs/qa/                验证记录
conductor/              当前技术栈与协作入口
codemagic.yaml          未连接账号的客户端云检查模板
```

先读 [开发计划.md](./开发计划.md)、[工程上下文](./conductor/index.md) 和 [agent 交接](./docs/agent-handoff.md)。已采用的开源来源见 [open-source.md](./docs/open-source.md)

## Windows 开发环境

工程目录使用 `D:\yixing-app`，保持完整路径不含中文。脚本根据自身位置定位工程，无需额外的目录联接；`D:\yixing-tools` 单独存放开发工具和本地依赖。

- PowerShell 7、Java 17+、Node.js 和 npm
- Flutter 3.44.9，本次 SDK 位于 `D:\yixing-tools\flutter`
- 已有 Java 17：`C:\Program Files\Java\jdk-17.0.18`
- 原有系统 JAVA_HOME 仍可能指向 Java 8，后端脚本需明确指定 Java 17
- Android 编译需要另外安装 Android SDK；本框架不携带 Android SDK
- iOS 编译需要 macOS / Xcode，可使用云构建；真机分发还需要签名和开发者账号

## 1. 准备本地配置

在工程根目录执行：

```powershell
pwsh ./scripts/init-local.ps1
```

脚本仅在 `.env` 不存在时生成随机数据库、Redis 与令牌密钥，不打印内容。`.env`、本地数据库和运行日志已加入忽略规则

## 2. 启动数据库和缓存

新环境建议使用 MySQL 8.4 与 Redis 7.4 的 Compose 配置：

```powershell
pwsh ./scripts/dev-services.ps1
```

需要先安装并启动 Docker。MySQL 使用 `127.0.0.1:13306`，Redis 使用 `127.0.0.1:16379`；数据库名与业务数据库用户名都是 `yixing`

本机暂未安装 Docker，已经验证的原生兼容方案为：

```powershell
pwsh ./scripts/dev-services.ps1 -Native `
  -MySqlBin 'C:\Program Files\MySQL\MySQL Server 5.7\bin' `
  -RedisBin 'E:\work\project\Redis\Redis-8.8.0' `
  -DataRoot 'D:\yixing-tools\dev-services'
```

该方式复用可执行文件，使用全新的数据目录和独立端口，不访问原有 3306 / 6380 实例。MySQL 5.7 仅用于本机已有工具的兼容验证，正式开发部署仍以 MySQL 8.4 目标环境为准，目标容器组合尚需补测

同一组端口只能运行一套服务。已运行时不重复执行初始化；停止原生开发服务使用同样的参数再加 `-Action stop`

上游若依 SQL 含重建表语句，只用于空开发库。后续修改业务表必须新增版本脚本，不直接对已有用户数据重放初始化脚本。当前只实现首次建表，不包含自动升级迁移执行器

## 3. 构建和启动后端

在根目录执行：

```powershell
pwsh ./scripts/server.ps1 -Action build -JavaHome 'C:\Program Files\Java\jdk-17.0.18'
pwsh ./scripts/server.ps1 -Action run -JavaHome 'C:\Program Files\Java\jdk-17.0.18'
```

第一次构建会下载 Maven 与 Java 依赖。Windows 下重新打包前先停止正在运行的后端，避免 JAR 被占用

- 后端：`http://127.0.0.1:18089`
- APP 存活检查：`http://127.0.0.1:18089/app-api/v1/health`
- APP OpenAPI：`http://127.0.0.1:18089/v3/api-docs/app`
- 开发接口页面：`http://127.0.0.1:18089/swagger-ui.html`

除存活检查外，`/app-api/**` 当前全部关闭，待独立 APP 身份模块接入。不要把管理员令牌作为普通会员令牌使用

## 4. 启动管理后台

```powershell
Set-Location admin
npm ci
npm run dev
```

打开 `http://127.0.0.1:15173`。新开发库沿用上游演示管理员 `admin / admin123`，验证码保持开启。该账号仅供本机联调，正式对外使用前需改密并完成发布检查

管理前端通过 `/dev-api` 代理到 18089。要调整后端地址，可在 `admin/.env.development.local` 设置 `VITE_APP_BACKEND_URL`，该文件不会进入提交

`npm run build:prod` 生成发布静态文件，生产 API 前缀为 `/prod-api`，需要部署环境对应的反向代理

## 5. 检查和运行客户端

```powershell
pwsh ./scripts/app.ps1 -Action check
```

这会执行依赖安装、格式检查、静态分析和自动化测试

Android SDK 与 USB 调试准备好后执行：

```powershell
& 'D:\yixing-tools\flutter\bin\flutter.bat' devices
pwsh ./scripts/app.ps1 -Action run -Device '<flutter devices 返回的设备 ID>'
```

双端当前使用 `com.example.yixing` 开发占位标识。正式签名、微信申请、备案和上架前需要统一替换为最终标识

云构建模板包含检查、测试、Android 调试包和 iOS 未签名编译。它不会上传 TestFlight 或提交商店，实际云端执行尚未验证

## 已实现边界

- 手机端：路由、主题、空旅程列表、创建页面入口、我的、关于及数据说明
- SQLite：旅程、事件、轨迹、媒体初始表，版本号、索引及关联约束，历史读取入口
- 后端：若依基础模块、独立旅行业务模块、APP 存活接口与独立安全过滤链
- 数据库：独立 APP 用户、登录身份、旅程、事件、轨迹、媒体及初始化版本标记
- 管理后台：若依原有用户、角色、菜单等基础能力

创建页的“开始记录”仍不可用，真实记录由 C03、D01 接入。UI 中没有放置可点击但不能完成授权的登录按钮

## 后续交接

数据和接口约定见 [app-api-v1.md](./docs/contracts/app-api-v1.md)。会员后续应单独设计计划、有效期、权益、订单和支付凭证，不能用管理员角色代替消费者会员权益

所有平台检查和未验证项见 [框架验证记录](./docs/qa/framework-checks.md)
