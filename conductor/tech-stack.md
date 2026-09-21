# 实际技术栈

更新：2026-09-21

| 部分 | 当前选择 | 说明 |
| --- | --- | --- |
| 客户端 | Flutter 3.44.9 / Dart 3.12.2 | 官方 SDK，保留 Android 与 iOS 工程 |
| 路由 | go_router 18.0.1 | 简单页面路由，不引入额外状态框架 |
| Flutter UI 兼容约束 | material_ui 1.2.0 / cupertino_ui 1.0.1 | 临时避开当前 SDK 不支持的 `awaitNotRequired` 注解，升级 Flutter 后重新验证 |
| 本地数据库 | sqflite 2.4.4 | SQLite 版本化建表，测试使用 sqflite_common_ffi 2.4.3 |
| 后端 | RuoYi-Vue 3.9.2，springboot3 分支 | Spring Boot 3.5.16、Java 17、MyBatis |
| 管理前端 | RuoYi-Vue3 3.9.2 | Vue 3、Element Plus、Vite，npm lock 固定依赖 |
| 数据库 | MySQL | Compose 目标 8.4；本机隔离验证复用已有 5.7.17 可执行文件，不修改既有实例 |
| 缓存 | Redis | Compose 目标 7.4；本机隔离验证复用已有 Redis 8.8.0 可执行文件 |
| Java 构建 | Maven Wrapper 3.9.16 | Java 17 单独指定，不改系统原有 Java 8 配置 |
| 云构建 | Codemagic 配置模板 | 未连接账号，未验证云端执行和签名发布 |

## 决策边界

- PostgreSQL 方案已被用户选择的若依 / MySQL 方案替代
- 采用若依是为了复用管理员权限、日志和后续会员运营后台
- APP 账号使用 app_user / app_identity，不复用 sys_user
- 管理后台和 APP API 在同一单体中按模块和安全过滤链隔离，尚不拆分微服务
- 新业务集中在 server/ruoyi-travel，尽量减少对上游通用模块的修改
- 会员、支付、地图 SDK、对象存储和 APP 身份签发尚未选型或实现
- Flutter 包名暂为开发占位标识，正式签名前需要确定最终应用标识
- Flutter UI 包的临时覆盖只用于 3.44.9 兼容，移除前必须重跑格式、分析和全部测试

原生数据库版本差异仍需要在 MySQL 8.4 / Redis 7.4 的目标容器环境补测，不将当前兼容性联调当成目标部署认证

开源来源见 [open-source.md](../docs/open-source.md)，数据约定见 [app-api-v1.md](../docs/contracts/app-api-v1.md)
