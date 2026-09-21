# 开发与验收约定

遵守 [AGENTS.md](../AGENTS.md) 中的注释、范围和交接规则

项目仓库固定为 `https://github.com/HHLTGITHUB/yixing-app.git`，本地远程名称为 `origin`。后续任务都从该仓库同步代码并提交变更，保留各模块的开源许可证

1. 从《开发计划.md》选取任务，先核对前置条件
2. 主 agent 维护共享契约、构建和表结构；实现 agent 按模块负责业务
3. 使用独立分支或 worktree，交付时写明基线与允许修改范围
4. 按变更运行针对性验证，记录实际结果，不将静态检查等同于真机测试
5. 主 agent 审查后再集成，更新任务状态与 QA 记录

## 基础命令

- 客户端：`pwsh ./scripts/app.ps1 -Action check`
- 后端：`pwsh ./scripts/server.ps1 -Action build -JavaHome '<Java 17 JDK 路径>'`
- 管理端：在 admin 目录执行 `npm ci` 和 `npm run build:prod`
- 平台能力：Android 和 iOS 都需单独编译，定位还需真实出游验证

不要在 Windows 上执行未签名 iOS 编译命令。Codemagic 模板尚未连接账号，CI 配置存在不代表远端任务已经通过

## 数据库

上游若依 SQL 含重建语句，只用于全新的隔离开发库。原生开发脚本首次建库后不重放这些脚本，Docker 入口也仅在空数据卷初始化

后续业务数据库变更增加版本脚本并验证迁移，不通过修改已经运行过的 V001 或删除数据目录实现升级
