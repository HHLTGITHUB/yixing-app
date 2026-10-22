# 给原 Astra 会话的第三轮独立复审交接

状态仅为 **E06 待验收，待主 Agent 独立复审**。原 P2-1/P2-2 限定关闭保留；本次修复 P2-3，处理 P3-1，不自行关闭它们。

- 开工完整当前基线 `.runtime/e06-fix2-20261020/before`：3240 项文件、HEAD/分支、暂存/工作区差异、工作 APK。没有从旧快照重做，原后端、密钥配置、旧 QA 和固定产物保留。
- 收尾发现后端application.yml一行配置值并行变化，未由本实现修改或归因；前后副本仅保存在.runtime，QA只记录脱敏结构和哈希。首次freeze范围断言退出1后，按该精确哈希单列并保全，其余未知变化仍拒绝；不纳入E06改动，不输出配置值，不扩大后端验证范围，见concurrent-observation.json
- 生产仅改 `local_backup_service.dart` 和 `restore_directory_claim.dart`：同一事务以内部 rowid 分批 256 行，首批无下界，坏业务 ID 会到校验器，内部游标不写包；未选/删除/已删父事件媒体仍按原规则排除。FormatException 明确提示坏记录并拒绝导出。父锚点使用已有原子 mkdir；mkdir 与 Windows SQLite 共用扩展路径，原业务媒体路径不改。无依赖/schema/API/格式版本变更。
- 新 `app/test/e06_export_cursor_test.dart` 14 项：修复前 3/11，目录修正后 13/1，完整路径修正后 14/14；最终定向另外核对重新打开长路径库。多批未选 NULL 媒体后仍拒绝选中坏视频、删除排除、负 rowid/反向 ID 的多批轨迹完整性都验证。
- 原两轮独立源码/断言不改。它们有固定相对输出路径，必须在新的当前源码沙盒原样运行，不能从主 app cwd 覆盖原 probe-artifacts。本轮最终沙盒 `.runtime/e06-fix2-20261020/probe-sandbox-confirm`，来源见 sandbox-source.json、independent-origin.json；当前源码和沙盒逐项相同，最终输出另存。

真实命令、计数、首次失败、页面、中断、构建和固定审计见 [新修复报告](../../E06-fix2-checks.md)。所有素材/故障仅自制隔离数据。范围和复用依据见 contract.md；旧两轮首次失败保留。

第三轮证据请使用新目录 `docs/qa/E06/review-fix2-20261020-astra/`，不要覆盖本轮修复或旧复审。复审期间实现输入固定；失败由本 E06 实现聊天修复，独立通过且同一 Astra 生成完整下一任务提示词后才由协调聊天统一创建 Sol/xhigh 开发聊天，避免重复。

不提交、不推送、不改规划本地/上传规则、不覆盖真实库/包。不关闭 E07、整图、A02、I03、D06、A09 整体、E 阶段或双端；E01～E05 原关闭、E02 观察及 Android15 根因/迁移/门禁/交互、真机/iOS 等边界保留。
