# C03-C04 旅程状态与首页交付记录

> 验证日期：2026-09-21
> 交付状态：待主 agent 验收

## 本次范围

本次只完成 Flutter 本地旅程闭环需要的 C03、C04 能力：创建旅程、查看当前旅程、暂停、继续、结束，以及从历史列表打开只读摘要。复用现有 C01、C02 SQLite 基础，没有将完整数据层、定位、时间线或云同步标记为完成。

当前页面明确显示“当前仅保存旅程信息，尚未记录位置”。ACTIVE 只表示旅程业务状态，不表示定位或轨迹采集已经启动。

## 功能与数据规则

- 创建名称去除首尾空白后必须为 1～120 个字符
- 生产代码使用 Dart `Random.secure` 生成 UUID v4，没有使用时间戳 ID
- 新旅程保存 `ACTIVE`、UTC 毫秒开始时间和更新时间、`Asia/Shanghai` IANA 时区
- 未登录旅程保持 `owner_id=NULL`、`sync_state=LOCAL`、`version=0`
- 当前旅程使用独立查询，ACTIVE 和 PAUSED 都视为未结束，不依赖历史列表条数
- 创建事务先检查当前旅程，SQLite 唯一索引继续拦截并发和不同 repository 实例的重复写入
- 只允许 ACTIVE → PAUSED、PAUSED → ACTIVE、ACTIVE → ENDED、PAUSED → ENDED
- 重复暂停、继续或结束直接返回现有状态，不更新 `updated_at`，重复结束不改写 `ended_at`
- 结束状态和结束时间在同一条事务更新中写入；不存在、非法转换和数据库失败使用不同业务错误
- 当前旅程和历史列表都排除 `deleted_at` 不为空的记录
- 首页读取失败显示错误和重试，创建失败保留输入；页面操作期间禁用重复提交
- 结束操作必须确认，取消确认不会写入数据库
- 创建成功、详情返回和状态操作后重新读取首页；历史条目只展示已结束旅程并进入只读摘要

## 数据库迁移

SQLite 版本由 1 升到 2，没有删库或丢弃旅程。

- 全新安装在 `trip` 表增加名称长度检查和单一未结束旅程唯一索引
- v1 升级时为缺少结束时间的 ENDED 记录使用原 `updated_at` 补齐 `ended_at`
- 若旧库已有多段未结束旅程，按 `updated_at`、`started_at`、`id` 保留最新一段，其余记录原地转为 ENDED，所有记录仍保留
- v1 升级后通过触发器约束后续新增或修改的旅程名称，并建立相同的未结束唯一索引

## 修改文件

- `app/lib/core/storage/app_database.dart`
- `app/lib/app.dart`
- `app/lib/features/journeys/domain/trip.dart`
- `app/lib/features/journeys/data/trip_repository.dart`
- `app/lib/features/journeys/presentation/journeys_page.dart`
- `app/lib/features/journeys/presentation/new_journey_page.dart`
- `app/lib/features/journeys/presentation/journey_detail_page.dart`
- `app/test/database_test.dart`
- `app/test/app_test.dart`
- `docs/qa/C03-C04-checks.md`

没有修改 `server/`、`admin/`、构建脚本、平台签名配置或接口契约。没有新增依赖，`pubspec.yaml` 和兼容版本约束未改动。

## 验证结果

已通过 14 项 Flutter 测试，覆盖：

- 有效创建、空名称、超长名称和非 IANA 缩写时区
- 连续创建、并发创建和不同 repository 实例只保留一段未结束旅程
- ACTIVE → PAUSED → ACTIVE → ENDED、PAUSED → ENDED
- 重复暂停、继续、结束不重复写入，ENDED 不能暂停或恢复
- 记录不存在、软删除过滤、当前旅程独立查询和历史 50 条边界
- 文件数据库关闭重开后的旅程与状态恢复
- v1 数据保留、升级收敛和升级后唯一约束
- 页面创建、返回刷新、暂停、继续、结束确认与取消、历史摘要进入
- 页面空名称、写入失败保留输入、首页读取失败和重试入口

最终检查命令：

```powershell
pwsh -File .\scripts\app.ps1 -Action check
```

实际结果：通过。12 个 Dart 文件格式无变化，Flutter 静态分析显示 `No issues found`，14 项测试全部通过。

## 限制与未验证范围

- 当前没有时区获取依赖，新建旅程固定使用 `Asia/Shanghai`；其他时区只按 UTC 明示，不伪装成本地时间
- 历史首页当前展示最近 50 段已结束旅程，尚未加入分页
- 没有实现登录、定位、轨迹、地图、地点事件、时间线、媒体、云同步、会员或支付
- 只完成 Windows 上的 Flutter 静态检查和 SQLite/Widget 测试，不代表 Android、iOS 编译或真机验收通过
- 本任务没有启动后端、MySQL 或 Redis

结论：待主 agent 验收
