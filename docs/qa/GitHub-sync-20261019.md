# 2026-10-19 GitHub 同步核对

## 目标与范围

按用户要求，将 `D:\yixing-app` 当前工作区的源码、测试、设计参考和 QA 材料提交到现有 GitHub 仓库 `HHLTGITHUB/yixing-app`，目标分支为当前分支 `codex/b02-ios-testflight`。不合并 `main`，不强制推送，不变更已有功能验收结论

起始提交为 `26a3992`。本轮保留完整既有在途实现，包括客户端旅程、地图、记录、媒体能力及后端 Agent 模块；同步不能视为新的平台或功能验收。Agent 天气工具仍返回固定演示数据，真实天气尚未接入

## 配置处理与本地保留

- 后端 `spring.ai.openai.api-key` 从明文改为 `${YIXING_AI_API_KEY}`，根目录 `.env.example` 增加占位配置，README 补充使用方式
- 原配置及起始暂存区备份在被忽略的 `.runtime/github-sync-20261019`；原密钥转存被忽略的 `.env`，现有 `scripts/server.ps1 -Action run` 会调用环境加载脚本读取。IDE 直接运行需设置同名环境变量
- 没有修改 `.gitignore`。根目录五份规划文档继续仅在本地维护；QA 内额外四份 `开发计划.md` 快照和七份包含其正文的差异文件也保留在本地，不加入此次提交，完整路径见本地 `local-only-files.json`
- `.env`、本机地图配置、签名材料、数据库、构建产物及 `.runtime` 继续遵循现有忽略规则
- 提交候选扫描覆盖已跟踪及未忽略文件，检查常见令牌、私钥和本机已知配置密钥，未发现明文密钥残留。E03 视频为有来源说明的自制隔离测试素材

## 实际验证

以下命令均在项目根目录执行，日志保存在 `.runtime/github-sync-20261019`

| 命令或检查 | 结果 | 范围 |
| --- | --- | --- |
| `git fetch origin --prune` | 退出码 0 | 获取现有远程分支，无本地代码覆盖操作 |
| `pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 退出码 0，438/438 | 112 个 Dart 文件格式检查无变化，静态分析及默认全量测试通过 |
| `pwsh -NoProfile -File .\scripts\server.ps1 -Action test -JavaHome 'C:\Program Files\Java\jdk-17.0.18'` | 退出码 0，BUILD SUCCESS | 9 个 Maven 模块成功，现有接口边界测试 3/3；Agent 模块没有独立测试 |
| `git diff --cached --check -- .env.example AGENTS.md README.md app server conductor docs/contracts docs/open-source.md docs/agent-handoff.md` | 退出码 0 | 本轮源码、配置和主要文档 |
| `git diff --cached --check` | 退出码 2，85 处空白提示 | 7 份历史 QA 文档、设备输出与补丁，保留原始证据，未批量改写 |
| 暂存后工作文件 SHA-256 核对 | 一致 | 已保存清单，检查期间未发生额外源码变化 |

## 同步与验证边界

提交后使用 `git push --set-upstream origin codex/b02-ios-testflight` 推送，再通过 `git ls-remote` 对照本地 `HEAD` 验证远程分支。推送结果与提交号以 Git 记录和本地推送日志为准

该分支已有工作流会在推送后运行 iOS 预检查；TestFlight 上传任务仅由 `workflow_dispatch` 手动触发，本轮不手动触发上传。云端结果与本机检查分别记录

本轮未构建或安装 Android APK，未运行 Android 真机、iOS/macOS 编译与设备验证，未调用真实 AI 服务。E01～E05、A02、I02/I05 等任务继续沿用各自最新 QA 的原验收范围与未覆盖项
