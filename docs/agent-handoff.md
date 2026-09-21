# 框架交接与模块边界

当前结构：`app/` 手机端、`admin/` 若依管理前端、`server/` 若依后端、`scripts/` 本地开发脚本

## 各模块的入口

| 工作 | 入口 | 后续任务 |
| --- | --- | --- |
| 旅程页面和状态 | app/lib/features/journeys | C03～C06 |
| 本地数据库 | app/lib/core/storage/app_database.dart | C01～C02，迁移需要审查 |
| Flutter 路由和主题 | app/lib/app.dart | 页面 agent 修改前说明影响 |
| iOS 原生能力 | app/ios | B03～B07、D01，尚未接入采集 |
| Android 原生能力 | app/android | I02，尚未接入后台记录 |
| APP 业务接口 | server/ruoyi-travel | F、G，不能直接使用管理员身份 |
| APP 表结构 | server/sql/yixing | C、F，增加版本脚本 |
| 管理后台业务页面 | admin/src/views | 未来用户、会员、订单管理 |
| 安全、配置与构建 | server/ruoyi-framework、scripts、codemagic.yaml | 主 agent 统一审查 |

## 可以先交接的任务

1. C03：定义旅程状态转换与本地创建，补齐真实创建入口
2. C05～C06：事件时间线、手动地点和文字记录
3. B03～B07：iPhone 定位最小验证；前提是已经有可安装的签名包

定位和媒体任务使用真实平台能力前，不向用户展示已在采集或已上传。当前创建页的记录按钮明确不可用

## 提交要求

- 写明基线、允许修改范围及依赖
- 提供运行命令和实际结果，区分 Windows 检查、安卓编译、iOS 编译和真机实测
- 接口、表结构、依赖、签名和构建脚本变更由主 agent 统一合并
- 不把生成目录、环境口令、真实用户轨迹或照片加入提交
- 上游若依文件尽量少改，旅行业务优先放入 ruoyi-travel；保留上游 LICENSE

## 会员方向

当前仅保留 APP 用户与管理员的身份隔离、稳定用户 ID 和独立业务模块。会员、商品、订单、支付和权益尚未实现，待单独确认业务规则后加入计划
