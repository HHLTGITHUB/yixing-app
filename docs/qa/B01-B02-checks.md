# B01 iOS 未签名构建与 B02 签名安装条件检查

> 检查日期：2026-09-24，工程目录 `D:\yixing-app`
> 状态：B01 主 agent 复审通过，完成范围为 macOS 未签名编译；B02 受阻，尚无签名包和 iPhone 安装结果

## 基线与环境选择

- 起始 `main` 与 `origin/main` 均为 `3de25126a1df3970dc70f9d1937fd2038bdc3e9a`，C03～C07 业务提交 `7c118c5` 已包含在内。起始工作区已有文档与 QA 的修改和未跟踪文件，均未重置、清理或纳入本次构建提交
- `codemagic.yaml` 原有检查、Android debug 与 iOS 未签名编译模板，但尚无 Codemagic 账号连接和运行记录；浏览器入口本次未能稳定打开，故没有把模板记作已验证
- GitHub 私有仓库 `HHLTGITHUB/yixing-app` 的 Actions 已启用，当前账号可推送。新增 `.github/workflows/ios-unsigned.yml`，在独立分支 `codex/b01-ios-build` 上构建。该工作流只读取仓库代码，不使用 Apple 凭据，不上传商店
- macOS 运行器：GitHub Actions `macos-15`，实际 macOS 15.7.9（24G830），ARM64；Xcode 显式选择 16.4（16F6）；Flutter 3.44.9 stable（框架修订 `6b182d2c75`）；Dart 3.12.2；CocoaPods 1.17.0。工具版本均由运行日志中的命令实际输出
- iOS 工程的部署目标为 13.0，当前 bundle identifier 为 `com.example.yixing`。本轮未决定正式标识，也未修改原有 iOS 工程、Flutter 依赖或业务代码
- 新增工作流使用 [actions/checkout](https://github.com/actions/checkout)、[subosito/flutter-action](https://github.com/subosito/flutter-action) 和 [actions/upload-artifact](https://github.com/actions/upload-artifact)；GitHub 仓库许可证信息均为 MIT。本次运行日志记录的实际 action 修订分别为 `11d5960a326750d5838078e36cf38b85af677262`、`1a449444c387b1966244ae4d4f8c696479add0b2`、`ea165f8d65b6e75b540449e92b4886f43607fa02`

## B01 实际构建

使用提交 `51043f1752b9af1a7238bb73e60ea306c563b428`（仅新增 GitHub Actions 工作流），[Actions 运行 35886010608](https://github.com/HHLTGITHUB/yixing-app/actions/runs/35886010608) 的首次执行于 2026-09-24 00:04～00:06（北京时间）完成，结论 `success`。本次各步骤退出结果均为 0：

| 运行命令或步骤 | 实际结果 |
| --- | --- |
| `git rev-parse HEAD`、`sw_vers`、`flutter --version`、`dart --version`、`xcodebuild -version`、`pod --version` | 输出上述提交和环境版本 |
| `flutter pub get` | 依赖获取成功 |
| `dart format --output=none --set-exit-if-changed lib test` | 25 个文件，0 处变化 |
| `flutter analyze` | `No issues found` |
| `flutter test` | 59 项通过 |
| `flutter build ios --release --no-codesign` | Xcode 编译成功，生成 `app/build/ios/iphoneos/Runner.app`，Flutter 报告约 18.8 MB |
| `ditto`、`shasum -a 256`、`actions/upload-artifact@v4` | 压缩包生成并上传成功 |

- 云端构建日志：[运行页面](https://github.com/HHLTGITHUB/yixing-app/actions/runs/35886010608) 的 `ios-unsigned` job；首次执行日志的本地副本为 `docs/qa/B01-ios-build-35886010608.log`，受全局 `*.log` 忽略规则保护，未提交。日志能看到工具版本、各命令、Xcode 成功与产物上传
- 首次上传的 artifact ID 为 `10762079056`，内层文件 `unsigned-Runner.app.zip` 的 SHA-256 为 `40E5E54BB538E5FF841A5BAB18239257B510144852248ACE5F8E687035F1364D`；重跑后该 artifact 已由最新上传替换，首次包仅留在本地构建目录
- 本地下载副本：`app/build/ios/ci-artifact-35886010608.zip`，解包后的内层 zip 位于 `app/build/ios/ci-artifact-35886010608/unsigned-Runner.app.zip`；这两处均位于忽略的构建目录。内层校验值与云端日志一致，包含 `Runner.app`。未见根应用的签名文件或 `embedded.mobileprovision`；Flutter 也明确提示本次禁用代码签名
- 同一运行通过 GitHub Actions 的 `rerun` 接口发起第二次执行。2026-09-24 00:12～00:14（北京时间），仍使用提交 `51043f1752b9af1a7238bb73e60ea306c563b428` 和同一工作流配置，依赖获取、格式检查、静态分析、59 项测试、iOS 未签名编译、打包与上传再次全部成功，运行结论 `success`。第二次日志本地副本为 `docs/qa/B01-ios-build-35886010608-attempt2.log`，同样被 `*.log` 忽略
- 当前可下载产物：[第二次执行的 ios-unsigned-app](https://github.com/HHLTGITHUB/yixing-app/actions/runs/35886010608/artifacts/10763336478)，artifact ID `10763336478`，保留 14 天，内层 zip 的云端 SHA-256 为 `628153FA24BB777F1C4B86CE5106B3FC154563837B6B96AE47A7033457B1023A`。GitHub 重跑会替换同名 artifact，后续以运行页面当前显示的产物 ID 为准。分支推送可触发该工作流；工作流进入默认分支后还可用 `workflow_dispatch` 手动触发

Windows 本地另执行 `pwsh -File .\scripts\app.ps1 -Action check`，退出码 0：依赖获取成功，25 个文件格式无变化，静态分析无问题，59 项测试通过。这是补充检查，不代替上述 macOS 编译。

## B02 签名、分发和 iPhone 安装条件

| 条件 | 当前实际情况 / 需要的输入 |
| --- | --- |
| Apple 开发者账号及权限 | 用户尚未提供可核对的 Apple Developer Program 团队、会员状态和账号角色；GitHub Actions 仓库没有签名 secrets 或 variables。不能假定已具备签名或 TestFlight 权限 |
| 正式应用标识 | 未确定；工程仍用 `com.example.yixing` 占位。需用户确定由其团队可注册、以后持续使用的 bundle identifier，随后统一调整应用和测试 target |
| 签名方式 | 尚未选择。若用 TestFlight，需有 Apple Developer Program、App Store Connect 应用记录、相应证书/描述文件及可用于受限 CI 的上传凭据；若用 Ad Hoc，需开发者团队、分发证书、包含目标 iPhone 的描述文件，并由用户以合适方式在设备上安装 |
| 凭据保存位置 | 仓库中没有证书、私钥、描述文件或令牌，也没有 Actions secrets/variables。确定方案后只在受控 CI 凭据存储中配置，不写进源码、QA 或日志 |
| iPhone 条件 | 型号、iOS 版本和用户可用的安装方式均未提供；没有设备连接、安装、启动或更新验证记录。Ad Hoc 方式还需由用户在 Apple 团队中注册目标设备，UDID 不写入仓库或公开日志 |
| 后续测试包更新 | TestFlight 路线需同一正式标识并递增构建号，上传新构建后由用户在 TestFlight 更新；Ad Hoc 路线需同一团队和标识的更新包、有效签名与包含设备的描述文件，再经选定的安装工具更新。具体路线选定前不配置自动发布 |

B02 判定为**受阻**。用户需确认开发者团队与权限、最终应用标识、TestFlight 或 Ad Hoc 安装路线、凭据由谁配置在何处，以及 iPhone 型号、iOS 版本和实际安装方式。当前只有未签名 `.app`，没有可安装的签名 IPA，也没有 iPhone 安装或启动结果。本轮没有购买服务或提交 App Store 审核。

## 交接与未验证范围

- 本次共享构建配置仅新增 GitHub Actions 工作流：[草稿 PR #1](https://github.com/HHLTGITHUB/yixing-app/pull/1) 已通过 B01 技术复审，仍保持草稿状态。它使用私有仓库的标准 macOS 运行器，提交到 `codex/b01-ios-build` 分支时按路径触发，产物保留 14 天；不改变 Codemagic、Android、业务逻辑或依赖。仓库私有，Actions 运行按仓库配额计量，长期配额与费用安排仍属 R02 待确认项
- A04/A05：用户报告已完成并验收，但现有 QA、工作区和任务摘要仍缺后续真机证据；已在 `A04-A05-checks.md` 追加核对说明，待补实际设备与验收记录，不据旧记录推断本轮 B01 失败
- 未验证：iOS 代码签名、IPA 分发、iPhone 安装启动和更新、原生权限/定位、锁屏轨迹、地图、媒体、登录、云同步、Android 真机运行。B01 编译成功不能关闭 B02、M1、M0 或真机出游验收
- B01 主 agent 复审结论见下节。B02 保持独立受阻

## B01 主 agent 复审（2026-09-24）

结论：**通过，B01 已完成（macOS 未签名编译范围）**。工作流只新增 `.github/workflows/ios-unsigned.yml`；`51043f1` 的文件差异与此一致。两次本地保存的 Actions 日志均记录相同提交、macOS 15.7.9、Flutter 3.44.9、Dart 3.12.2、Xcode 16.4 和 CocoaPods 1.17.0；依赖获取、格式检查、静态分析、59 项测试、`flutter build ios --release --no-codesign` 及产物上传均成功。第二次上传记录的 artifact ID 为 `10763336478`，内层 zip 的 SHA-256 为 `628153FA24BB777F1C4B86CE5106B3FC154563837B6B96AE47A7033457B1023A`。

复审另核对了首次下载的内层 zip：本地 SHA-256 为 `40E5E54BB538E5FF841A5BAB18239257B510144852248ACE5F8E687035F1364D`，与首次云端日志一致；压缩包内有 `Runner.app/Runner` 和 `Runner.app/Info.plist`，根应用没有 `embedded.mobileprovision` 或 `_CodeSignature`。框架目录带有自己的 `_CodeSignature`，不表示根应用已签名。第二次产物未单独下载，第二次上传与哈希依据运行日志。私有仓库页面无法通过公开网页读取，复审采用本地保存的 Actions 日志、首次下载包和 Git 提交差异；`git diff --check` 退出码为 0。

B01 的“可重复编译、日志可查看、工具版本可追溯”已满足。此结论不覆盖 B02 的签名、IPA 分发、iPhone 安装更新，也不覆盖 M1 定位与锁屏真机验收。Windows 结果沿用本记录中的本地检查；本次复审未重新运行 Windows 测试。

两次运行末尾均有 GitHub Actions 的 Node.js 20 弃用提示，`checkout@v4` 和 `upload-artifact@v4` 在当前运行器上被强制使用 Node.js 24，未影响本轮结果。后续更新 action 版本时需重新跑 B01 工作流；此项纳入 R02 的长期维护检查。
