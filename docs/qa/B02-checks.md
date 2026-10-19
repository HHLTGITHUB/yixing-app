# B02 iOS 签名、TestFlight 与 iPhone 安装检查

更新：2026-09-24。此文件只在本地维护，不纳入 GitHub 提交。状态：**B02 受阻，R01 受阻**。主 agent 已完成本轮本地代码审查，未发现已确认的阻断级代码缺陷；这不代表真实签名或 B02 任务验收通过，见文末复审记录。

## 本批基线与修改

- 起点：`codex/b01-ios-build` 的 `51043f1752b9af1a7238bb73e60ea306c563b428`，本地跟踪分支 `origin/codex/b01-ios-build` 也指向该提交；B01 主 agent 复审见 `B01-B02-checks.md`
- 实施分支：`codex/b02-ios-testflight`，从 B01 提交建立；仅代码提交 `26a3992`，未推送，远端运行链接待记录
- 开始时 `AGENTS.md`、`README.md`、`conductor/*` 及多份 QA 已有未提交差异，均保留。`git ls-remote --heads origin` 在本机访问 GitHub 443 超时，不能据本地跟踪分支断言远端最新状态
- 本批代码：新增 `.github/workflows/ios-testflight.yml` 和 `scripts/ios-testflight.sh`；没有修改 B01 工作流、业务代码或 iOS 最低部署版本
- 本地记录：本文件、`开发计划.md`、`conductor/tracks.md`；开发文档与 QA 不提交到远端

## R01 前置条件

用户于 2026-09-24 确认**尚未加入 Apple Developer Program，付费入会尚未办理**。因此没有可用的正式团队签名和 TestFlight 分发条件；未购买会员，也未使用第三方共享签名。

| 条件 | 实际状态与后续动作 |
| --- | --- |
| 开发者团队和权限 | 未开通会员。用户开通后确认 Team ID、会员有效期及在开发者后台/App Store Connect 的角色；创建分发证书和描述文件需要 Account Holder 或 Admin，上传角色至少须符合 Apple 要求 |
| 正式 Bundle ID、App ID、应用记录 | 均未得到确认。`Runner` 的三个配置和 `RunnerTests` 的三个配置仍为 `com.example.yixing` 占位，`Info.plist` 从构建配置读取；确认标识并在团队注册显式 App ID、创建 App Store Connect 应用记录后才能替换 |
| 设备和测试账号 | iPhone 型号、iOS 版本、本人 TestFlight 账号及该应用访问权限未提供；仅本人加入内部测试组，不邀请其他人或建公开链接 |
| 凭据保管 | 负责人和仓库存储权限未确认。需要在 GitHub 仓库受控 Secrets 存放分发证书 PKCS#12、其口令、App Store Connect 描述文件、上传 API Key；不要把内容发到聊天或写入代码/日志 |
| 构建运行入口 | 新工作流的 push 仅做无凭据预检查；签名只接受本仓库 `codex/b02-ios-testflight` 分支上的手动 `workflow_dispatch`。GitHub 要求手动触发的工作流已存在于默认分支；B01 PR 和本批分支均不由本 agent 合并 |

需由有权限的账号在 GitHub 仓库配置以下**名称**，值不记入本文：

- Variables：`IOS_BUNDLE_ID`、`IOS_TEAM_ID`、`IOS_PROFILE_NAME`
- Secrets：`IOS_DISTRIBUTION_P12_BASE64`、`IOS_DISTRIBUTION_P12_PASSWORD`、`IOS_PROVISIONING_PROFILE_BASE64`、`ASC_API_KEY_P8_BASE64`、`ASC_API_KEY_ID`、`ASC_API_ISSUER_ID`

前三项须分别与 Xcode 工程、Apple 团队、App Store Connect 分发描述文件一致。P12 必须包含有效的 Apple Distribution 证书及对应私钥，描述文件须关联同一证书和显式 App ID；API Key 只负责上传鉴权，不能代替代码签名。仅向仓库可信维护者开放工作流修改和手动运行权限。签名 job 限定仓库及固定任务分支、无外部 PR 触发、无任意代码输入，`GITHUB_TOKEN` 只有 `contents: read`，检出后不保留凭据。签名文件置于 runner 临时目录和临时钥匙串，退出时清理；IPA、SHA-256 与构建信息保留 7 天，不上传 P12、p8、独立描述文件或钥匙串。

## 工具链与验证

Apple 自 2026-04-28 起要求上传 App Store Connect 的 iOS 应用由 Xcode 26 或更新版及 iOS 26 SDK 或更新版构建：[Apple 上传要求](https://developer.apple.com/news/upcoming-requirements/)、[上传构建说明](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds)。GitHub 当前 `macos-26` 镜像列有 Xcode 26.6 和 iOS 26.5 SDK：[runner 镜像清单](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md)。工作流显式选 `macos-26` / `/Applications/Xcode_26.6.app`，Flutter 固定 3.44.9；实际 macOS、Xcode、SDK、Flutter、Dart、CocoaPods 以云端运行日志为准。SDK 版本不等于最低 iOS 版本，当前工程的 `IPHONEOS_DEPLOYMENT_TARGET = 13.0` 暂不改变。

| 检查 | 命令或证据 | 结果 |
| --- | --- | --- |
| Windows 客户端检查 | `pwsh -File .\scripts\app.ps1 -Action check` | 依赖获取、25 文件格式检查、静态分析及 59 项正式测试通过 |
| 工作流语法读取 | Python `yaml.safe_load` | 读取成功；PyYAML 的 YAML 1.1 会把 `on` 读成布尔键，不代表 GitHub Actions 解析失败 |
| 辅助脚本语法 | Git Bash `bash -n scripts/ios-testflight.sh` | 通过；尚未在 macOS 执行签名流程 |
| 新工具链 iOS 编译 | GitHub Actions `ios-preflight`：格式、分析、测试、`flutter build ios --release --no-codesign` | 待云端执行；本机 `git ls-remote` 访问 GitHub 443 超时，`git push -u origin HEAD:refs/heads/codex/b02-ios-testflight` 退出码 1 且未返回诊断信息，未获得运行链接、镜像实际版本或产物 SHA-256 |
| 真实签名/导出/上传 | `ios-testflight`：`xcodebuild archive`、`xcodebuild -exportArchive`、`xcrun altool --validate-app`、`--upload-app` | 未执行；缺 R01 条件。无签名 IPA、构建号、SHA-256 或上传结果 |
| Apple 处理状态 | App Store Connect 的 TestFlight 构建页面 | 未处理、未确认；上传命令以后即使成功，也要另查处理状态 |
| iPhone 首装/重启 | 本人 TestFlight 安装后按下节操作 | 未执行；设备信息和真实结果待补 |
| 同机更新与数据保留 | 同团队、同 Bundle ID 的第二个有效构建号，TestFlight 直接更新 | 未执行；两个构建号及更新结果待补 |

目前只验证了 Windows 客户端和脚本静态语法，B01 的旧 Xcode 16.4 编译证据没有移作本批 Xcode 26 证据。

## 真机操作与待填结果

Apple 处理完成并把构建加入仅含用户本人的内部测试组后，用户在同一台 iPhone 用 TestFlight 安装第一版。记录型号、iOS 版本、版本与构建号；打开首页、旅程详情、地点时间线、本机记录，创建**测试旅程和测试地点**并保存备忘录或评价，结束旅程后从历史入口回看；退出并重新启动 APP，核对刚才的记录仍存在。测试内容只记录类型和结果，不记私人旅程。

随后上传构建号递增的第二版，等待 Apple 处理并提供给同一内部测试账号。用户在 TestFlight 点击“更新”，**不卸载、不清除数据**；核对原旅程、地点、文字与统计仍正确，并继续新增或编辑合法内容。两个构建均要记录安装、启动、重启和更新的实际结果。若出现导出合规或加密问题，先核对实际代码与依赖，再由账号负责人确认声明，不预填答案。

当前结果：设备型号 **待用户提供**；iOS 版本 **待用户提供**；第一构建号 **无**；第二构建号 **无**；首装、重启、更新及数据保留 **均未验证**。本机 Windows 无法直接操作用户 iPhone，不把等待操作计为通过。

## 剩余事项与主 agent 审查点

1. R01：用户办理会员后确认团队权限、正式标识、App ID/应用记录、内部测试账号与设备；由有权限的人保管和配置证书、描述文件、上传凭据
2. 在 `app/ios/Runner.xcodeproj/project.pbxproj` 同步 `Runner` 与 `RunnerTests` 六处标识，再检查团队、描述文件和实际最低系统兼容范围
3. 审查新工作流的触发边界、凭据隔离、临时清理和失败传播；检查私有仓库的 Actions 权限与默认分支工作流入口
4. 复核 Xcode 26 云端日志、正式签名 IPA、SHA-256、App Store Connect 处理状态，以及用户同机更新不丢数据的原始结果

B03、M1、正式发布均未据本批标记完成。

## B02 主 agent 代码审查（2026-09-24）

结论：**本地代码审查已完成，未发现可确认的 P1/P2 缺陷；B02、R01 继续受阻，不标为已完成**。审查基线为 `26a3992`，相对 `51043f1` 仅新增 107 行工作流及 185 行脚本。受审两文件和 `app/ios` 与该提交一致；本轮只补本地审查记录与进度，不修改实现、不提交或推送、不触发 Actions 或 Apple 上传。此前的远端未推送状态沿用交付记录，本轮没有重新查询远端分支。

### 代码核对结果

- 凭据触发范围：push 只进入 `ios-preflight`，该 job 没有引用 Secrets；签名 job 依赖预检查成功，并同时限定手动事件、本仓库和 `codex/b02-ios-testflight` 分支。两个 job 分配独立 GitHub 托管运行器，检出均设置 `persist-credentials: false`，工作流 token 权限为 `contents: read`
- 信任范围：上述判断针对当前工作流内容。仓库级 Secrets 的访问依赖仓库维护者和工作流修改权限；`if` 条件并不是 GitHub Secrets 的独立权限策略。本轮没有读取在线仓库的分支保护、Environment 或人员权限配置，不能把这些后台条件记为已验证
- 脚本先检查必要变量和 Runner/RunnerTests 的六处标识，再创建临时目录、解码凭据并导入钥匙串；占位标识未被当成正式标识使用。描述文件检查覆盖团队、显式 App ID、名称、开发权限和有效期。App Store 分发类型及证书/私钥与描述文件的实际配对仍须以真实 Xcode 归档和导出验证为准
- 正常命令失败受 `set -euo pipefail` 控制；EXIT 清理会删除安装的描述文件、恢复原钥匙串配置并删除临时文件。替身探针验证了退出码保留及临时目录清理，但不能证明 macOS `security` 命令成功，也不覆盖强制终止时的每一条清理路径；托管运行器的销毁仍是任务结束后的隔离保障
- 当前 scheme 的归档目标只有 Runner，RunnerTests 仅位于 TestAction。保留六处占位标识符合“正式标识未确认”的状态；确认后仍须分别检查 Debug/Profile/Release 的标识，以及归档的实际签名设置。不能把 Runner 的分发描述文件套用于日后 RunnerTests 的真机测试
- 导出后检查唯一 IPA、Bundle ID、构建号、代码签名、团队和嵌入描述文件 UUID；先校验再上传。产物保留步骤带 `always()`，因此出现 IPA artifact 并不能证明上传成功；必须同时检查 job 结论、上传日志和 Apple 处理结果

### 本轮独立检查

| 检查 | 命令/方式 | 实际结果与边界 |
| --- | --- | --- |
| 受审差异 | `git diff 51043f1 26a3992 --check` | 退出码 0 |
| Bash 语法 | `& 'E:\utils\Git\install\bin\bash.exe' -n scripts/ios-testflight.sh` | 退出码 0；使用 Windows Git Bash，并非 macOS Bash |
| 定向审查探针 | `python .runtime/b02-review/probes.py` | 20 项通过：5 项标识/必填项校验、6 项描述文件字段校验、5 项工作流结构检查、1 项 scheme 归档目标检查、3 项替身清理检查 |
| 探针数据与替身 | 仅虚构团队、Bundle ID、plist 和临时空文件；`security` 为返回成功的替身 | 没有真实证书、私钥或描述文件；未执行真实 `security`、`xcodebuild`、`altool`。探针与数据位于已忽略的 `.runtime/b02-review/`，不纳入正式测试计数 |
| Windows 业务回归 | 沿用本批实施者记录的 59 项正式测试 | 本次只审构建配置，没有改业务代码，未重复运行；不写成主 agent 本轮独立重跑 |
| Xcode 26 / 签名平台检查 | 无可用 macOS 签名环境和正式凭据 | 未运行预检查、归档、导出或上传；没有本批云端日志和新产物哈希 |
| 真机及 Apple 处理 | 未取得实际测试结果 | iPhone 首装、启动、退出重启、同机更新、数据保留和 Apple 处理均未验证；本轮也未验证 Android |

核对官方资料时排除了两项不能直接定为缺陷的疑点：

1. 描述文件安装在旧目录不等于一定找不到文件。[Apple Xcode 16 发布说明](https://developer.apple.com/documentation/xcode-release-notes/xcode-16-release-notes)同时说明新目录和继续读取旧目录的兼容行为；[GitHub 签名示例](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications)仍使用脚本中的旧目录。Xcode 26.6 实际发现描述文件和清理结果留待实跑，不据路径静态差异报错
2. Windows Git Bash 自带 OpenSSL 1.1.1a 在带换行 Base64 探针中返回空数据，但不能据此直接认定云端同样失败。runner 清单列的是 OpenSSL 3.6.3，其[Base64 解码实现](https://github.com/openssl/openssl/blob/openssl-3.6.3/crypto/evp/bio_b64.c)已不同；本轮没有确认云端 PATH 实际选中的二进制。首次真实运行需补记 `command -v openssl` 和 `openssl version`，用虚构数据核对单行及换行输入，不输出真实凭据

工具链选择与[Apple 当前上传要求](https://developer.apple.com/news/upcoming-requirements/)及[GitHub macOS 26 镜像清单](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md)相符；这仍只是配置和资料核对。工作流需要先存在于默认分支才会接收手动事件，见 [GitHub workflow_dispatch 规则](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#onworkflow_dispatch)，本轮没有合并分支或改变发布入口。

### 后续复审入口

保留当前 Android 优先安排。恢复 B02 时，在 R01 条件具备、正式六处标识完成并经复核后，先取得当前提交的 Xcode 26 预检查日志，再核对真实签名归档、导出、IPA 标识/构建号/签名/哈希及失败清理；随后核对 Apple 处理和本人 iPhone 两个递增构建号的安装更新记录。以上结果齐备前，B02 保持受阻，本轮审查不能替代平台和真机验收。
