# 给原 Astra 独立审查会话的 E06 修复交接

状态只记：**E06 待验收，待主 Agent 独立复审**。原审查两项 P2 的关闭必须由独立复审决定。本目录为新的修复证据，原实现、原审查、旧 QA/固定源码/APK 均保留。

重点查看：

- P2-1：`app/lib/features/backup/data/backup_record_validation.dart`，从 v7 PRAGMA 获取准确列集合与必填性，严格 int/String/finite num、非空稳定 ID、DateTime 范围，并复用现有领域行读取器。导出和恢复共用，恢复在数据库提交前验证；未知时区/旧可空字段/非 UUID ID 保留。新正式 `app/test/e06_restore_validation_test.dart` 有 21 项坏字段、兼容与源库坏数据等探针。
- P2-2：`restore_directory_claim.dart` 和服务接入，系统原子 mkdir 认领全新根及媒体子目录，父目录随机锚点、根/媒体标记和日志 token 核对替换；失去归属不写 failed、不清理未知目录。还补测并修复了认领根后并发出现有效数据库的同类问题：拒绝既有主文件/辅助文件，独占新建空主文件；探针前态未知库哈希改变，修复后拒绝且哈希保全。Windows FFI 真正执行，Android 系统调用未实机验证。
- `implementation.diff` 仅对本轮开工副本生成实现差异，未导出规划全文。`.runtime/e06-fix-20261019/before` 有完整开工副本和 Git 状态，HEAD/暂存区保全检查见 scope-audit.json。pubspec 仅 ffi 2.2.0 提升直接依赖，详见 dependencies.md。
- 原独立 10 项源码/断言原样运行，固定相对输出写到源码逐项相同的沙盒，见 independent-origin.json、sandbox-source.json、independent.log 和 independent-artifacts。不要重跑到原证据目录覆盖旧复现；可建立另一新沙盒。

命令、退出码、首次失败、页面证据、跨进程探针和固定产物的最终结果以 [修复自检](../../E06-fix-checks.md) 为准。重跑原 E05 七项独立边界与 E03/E04/历史原样及适配组。默认首次 E01 页面超时和 E02 优先级顺序失败保留，不修改旧断言，不关闭稳定性观察。

审查期间不要与实现同时改漂移输入；发现问题写入新的复审目录，由当前 E06 实现聊天修复。若本轮独立通过，请在原 Astra 会话依据最新计划生成完整下一任务提示词 `next-task-prompt.md`，只关闭真正验证的 E06 范围，明确外部设备/平台条件；由当前协调聊天统一创建下一 Sol/xhigh 开发聊天，不要自行再建开发/审查聊天。

不提交、不推送，不改规划本地维护/上传范围、不覆盖真实用户库/包。保留 E01～E05 原关闭范围、E02 稳定性观察、Android15 根因/迁移/门禁/交互及真机/iOS 待验；不关闭 E07、整图、A02、I03、D06、A09 整体、E 阶段或双端平台范围。
