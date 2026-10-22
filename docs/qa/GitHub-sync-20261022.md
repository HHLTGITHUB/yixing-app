# 2026-10-22 GitHub 同步核对

## 目标与范围

按用户要求，将当前工作区的代码、正式测试及可上传的 QA 材料同步到 `HHLTGITHUB/yixing-app` 的现有分支 `codex/b02-ios-testflight`，起始提交为 `6cb91c1`。本批主要包含 E06 本地备份导出、隔离恢复及 Android 系统保存桥接，E07 授权/隐私说明与封面绑定回归，以及 E06、E07、I02/I03 的复审记录。

保留原有分支，不合并 main、不强制推送；同步不改变各任务的功能、视觉和平台验收结论。E06 本地范围已复审通过，E07、I02/I03/I05 与 D01 仍沿用各自最新 QA 的范围和未完成项。

## 配置与上传范围

- 检查发现后端 `spring.ai.openai.api-key` 被改回明文，已将当前值保存在被忽略的根目录 `.env`，仓库配置恢复为 `${YIXING_AI_API_KEY}`，与原 HEAD 完全一致。原配置及 `.env` 已备份到被忽略的 `.runtime/github-sync-20261022`，日志及报告不包含密钥值
- 现有 `scripts/server.ps1 -Action run` 会加载 `.env`；IDE 直接启动仍需按 README 配置同名环境变量
- 未修改忽略规则。根目录五份规划文档，以及上次同步保留的 11 份规划快照/正文差异文件继续仅保存在本地；路径清单见本地 `candidate-scan.json`
- 客户端源码、测试、依赖声明与锁文件、交接摘要和 QA 材料纳入本次提交。`.env`、本机配置、签名材料、数据库、构建产物和 `.runtime` 不上传
- QA 中的 `.yxb` 来自隔离测试与自制媒体，不是真实用户备份；原始证据不批量改写。93 份备份逐项核对 Git 暂存 blob 与工作文件字节一致；额外对产生文本差异提示的 `oversize-line.yxb` 验证 Windows checkout 过滤后字节仍一致
- 提交候选扫描覆盖本机已知敏感环境值、常见 API/GitHub/AWS Token 和私钥标记，未发现匹配；该检查不是完整的安全审计

## 实际验证

命令在 `D:\yixing-app` 执行，日志及暂存清单保存在 `.runtime/github-sync-20261022`。

| 命令或检查 | 实际结果 |
| --- | --- |
| `git fetch origin --prune` | 宿主执行退出 0；起始本地与远程分支一致。首次受限执行因 `.git/FETCH_HEAD` 写权限失败，没有覆盖工作文件 |
| `pwsh -NoProfile -File .\scripts\app.ps1 -Action check` | 退出 0，首次默认全量 521/521；121 个 Dart 文件格式检查 0 改动，静态分析 0 问题 |
| `git diff --cached --check -- app conductor docs/agent-handoff.md docs/open-source.md` | 退出 0，源码、配置和主要文档检查通过 |
| `git diff --cached --check` | 退出 2，2275 处空白提示，涉及 17 份原始 QA 补丁、设备输出和含二进制载荷的测试备份；保留证据原貌，不记作全量检查通过 |
| 暂存范围与候选 SHA-256 | 首批 1212 项路径一致，无额外文件、遗漏或扫描后内容变动；同步说明随后单独加入并复核 |
| 后端配置与本地环境核对 | 配置与 HEAD 一致，本地环境保存的值与处理前相同；未改后端业务代码，因此本次未重复后端测试 |

配置保存脚本首次在输出中文完成提示时遇到终端编码错误；文件写入已完成，随后独立验证配置与本地值一致。未以该脚本的输出错误冒充配置操作失败或测试失败。

## 提交、推送与验证边界

本批使用普通 `git commit` 与 `git push origin codex/b02-ios-testflight`，推送后通过 `git ls-remote origin refs/heads/codex/b02-ios-testflight` 核对远程提交与本地 HEAD。实际提交号和推送结果以 Git 历史及本地 `push-verification.json` 为准。

推送会按既有工作流触发 iOS 预检查；TestFlight 分发仅由手动工作流触发，本次不手动发起。云端结果与本机检查分列。

本次未重建 Android APK、执行 Android Lint、安装设备或验证 iOS；已记录的 Lint 2 错误/13 警告、真机权限与后台采集、真实出游及既有测试稳定性观察继续保留，不因同步代码扩大验收范围。
