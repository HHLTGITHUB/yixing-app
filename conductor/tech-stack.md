# 实际技术栈

更新：2026-10-14（E04 增量封面 v6、主 Agent 确认的手动城市 v7；E04 待独立复审，Android 隔离启动待查，保留既有范围）

| 部分 | 当前选择 | 说明 |
| --- | --- | --- |
| 客户端 | Flutter 3.44.9 / Dart 3.12.2 | 官方 SDK，保留 Android 与 iOS 工程 |
| 路由 | go_router 18.0.1 | 简单页面路由，不引入额外状态框架 |
| Flutter UI 兼容约束 | material_ui 1.2.0 / cupertino_ui 1.0.1 | 临时避开当前 SDK 不支持的 `awaitNotRequired` 注解，升级 Flutter 后重新验证 |
| 本地数据库 | sqflite 2.4.4 / SQLite schema v7 | 保留 E03 v5；E04 v6 新增封面关联，v7 单独追加手动城市和索引，不回填旧数据；测试使用 sqflite_common_ffi 2.4.3，原生采集门禁兼容 v4～v7；本批结果见 E04 QA |
| 本地图片导入 | image_picker 1.2.0 / path_provider 2.1.5 | 2026-10-07 E01：主动单张系统选择，复制应用支持目录；解析平台包版本由 pubspec.lock 固定，来源/许可见 open-source.md，验证结果见 E01 QA |
| 本地短视频 | video_player 2.10.1 / Android 2.12.2 / AVFoundation 2.12.1 | 复用 image_picker 1.2.0 单段选择；系统元数据/封面桥接，Media3 1.9.2；Windows 明确无播放后端，iOS 未编译/实测，来源/许可与边界见 E03 QA |
| Android 基础地图与前台定位 | 高德 Android 官方合包 `com.amap.api:3dmap-location-search:11.3.100_loc11.3.000_sea9.8.1`；Kotlin PlatformView / MethodChannel | 含地图 11.3.100、定位 11.3.000、搜索 9.8.1；本批未调用搜索；服务同意后才初始化；Android debug APK 已构建，真机待验收 |
| Android 后台轨迹 | 同一高德合包 + Android location 类型前台服务 + SQLite 原生连接 | v4 由 sqflite 迁移，同一 `yixing.db` 原生事务写入，Flutter 读取聚合摘要；I02 孤立会话恢复 P2 待修复后复审，锁屏外出待测 |
| 后端 | RuoYi-Vue 3.9.2，springboot3 分支 | Spring Boot 3.5.16、Java 17、MyBatis |
| 管理前端 | RuoYi-Vue3 3.9.2 | Vue 3、Element Plus、Vite，npm lock 固定依赖 |
| 数据库 | MySQL | Compose 目标 8.4；本机隔离验证复用已有 5.7.17 可执行文件，不修改既有实例 |
| 缓存 | Redis | Compose 目标 7.4；本机隔离验证复用已有 Redis 8.8.0 可执行文件 |
| Java 构建 | Maven Wrapper 3.9.16 | Java 17 单独指定，不改系统原有 Java 8 配置 |
| 云构建 | GitHub Actions macOS 未签名构建 + 历史 Codemagic 模板 | B01 未签名编译已有复审记录；B02 真实签名/安装受阻；Codemagic 未连接账号 |

## 决策边界

E06 P2 修复（2026-10-19，待独立复审）：已有 ffi 2.2.0 提升为直接固定依赖，以系统原子 mkdir 认领新恢复目录；无新增解析包、版本升级或 v7 迁移。字段类型与读取契约在提交前校验，未知历史时区/可空字段兼容保留，见 [修复契约](../docs/qa/E06/fix-20261019/contract.md)

E06（2026-10-19，待主 Agent 独立复审）：已有 crypto 3.0.7 提升为直接依赖，锁文件其余版本与包哈希不变；复用 typed_data 1.4.0、collection 1.19.1。非压缩 v1 备份与隔离恢复使用 Dart IO 和 SQLite v7，不迁移现有库；Android 保存为官方 ACTION_CREATE_DOCUMENT 桥接，无新 Maven 依赖。iOS 备份保存入口暂不启用，其他历史平台边界保留，见 [E06 方案](../docs/qa/E06/20261019-implementation/contract.md)。

- PostgreSQL 方案已被用户选择的若依 / MySQL 方案替代
- 采用若依是为了复用管理员权限、日志和后续会员运营后台
- APP 账号使用 app_user / app_identity，不复用 sys_user
- 管理后台和 APP API 在同一单体中按模块和安全过滤链隔离，尚不拆分微服务
- 新业务集中在 server/ruoyi-travel，尽量减少对上游通用模块的修改
- 会员、支付、对象存储和 APP 身份签发尚未选型或实现；地图供应商本批确定为高德 Android，iOS 仍待接入
- Android 当前包名为 `com.yixing.app`，本批沿用现有 debug 签名验证；发布证书与对应 SHA-1 后续单独核对
- Android 高德 Key 从被忽略的 `app/android/local.properties` 的 `AMAP_ANDROID_KEY` 或同名环境变量注入；真实 Key 不写源码，缺失时地图页显示配置不可用
- Flutter UI 包的临时覆盖只用于 3.44.9 兼容，移除前必须重跑格式、分析和全部测试
- E01 沿用现有 SQLite v4 media 表，不迁移结构；本批图片策略为 JPEG/PNG/静态 WebP、20 MiB、最长边 8192 和总像素 2400 万，限制可注入配置，不代表 A06 全部媒体规则已确认。Android API 24 / iOS 13.0 与现有工程相同；单次选择不会修改 U3 系统权限状态。持久导入日志只存操作 ID、原目标和选择文件路径，恢复按原目标验证

原生数据库版本差异仍需要在 MySQL 8.4 / Redis 7.4 的目标容器环境补测，不将当前兼容性联调当成目标部署认证

开源来源见 [open-source.md](../docs/open-source.md)，数据约定见 [app-api-v1.md](../docs/contracts/app-api-v1.md)

## UI 对齐实施边界

继续使用当前 Flutter/material 与 go_router 固定版本。A02-U1 仅增加必要主题常量、页面布局、旅程列表与卡片内所选旅程上下文和只读统计投影，不新增状态管理/主题/天气/地图依赖，不改 SQLite v4 迁移或采集 token 机制。页面字段与 D/E 模块衔接见《技术架构路线图》第六节；7 图、导航冲突与未知数据文案见《大纲》第五节
