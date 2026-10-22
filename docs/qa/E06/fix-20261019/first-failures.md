# 首次失败与处理记录

保留首次原始输出，不修改旧测试断言。

| 命令 / 入口 | 退出码 | 实际结果与处理 |
| --- | --- | --- |
| `flutter --no-version-check pub get` | 0 | ffi 2.2.0 仅从传递提高为直接依赖，见 pub-get.log |
| `flutter --no-version-check analyze` | 1 | restore_directory_claim.dart 的多行 if 缺括号，一项 style 提示；dart fix 指定 curly_braces_in_flow_control_structures 后 format，见 analyze-first.log |
| `flutter --no-version-check test --concurrency=1 --reporter expanded test/e06_restore_validation_test.dart test/e06_backup_test.dart` | 0 | 首轮 58/58；随后新增父目录在校验中被链接/联接替换探针，最终结果另列，见 targeted-first.log |
| `pwsh -NoProfile -File D:/yixing-app/scripts/app.ps1 -Action check` | 1 | 默认并行 495 通过/2 失败：e01_page_test 的“读取失败不能报零张，重新读取展示真实数据库数量” pumpAndSettle 超时；e02_fix_test 的“预览优先于当前缩略图，当前缩略图优先于后台读取”首两个任务顺序不符。原输出见 default-first.log，命令与 cwd 见 default-first.command.json |

首次默认格式与分析阶段已通过，失败发生在旧 E01/E02 测试。原源码/断言不变，后续定向与默认复跑分别记录。保留稳定性观察，不把单次重跑通过当作根因已经排除。

补充数据库归属探针：`database-guard-before.log` 退出 1，恢复返回数据库后断言失败，未关闭返回值又触发测试清理文件占用；随后仅修正新探针的 finally 关闭，再运行 `database-guard-before-second.log` 退出 1，明确打印 `rejected=false, unknownDatabaseUnchanged=false`，证明真实存在未知有效库被写入的边界。生产前态另存 source-before-db-guard.dart；之后加入打开前主文件/辅助文件冲突检查和独占空主文件创建。最终正式新增 30 项，旧 30 项仍原样，未以清理错误冒充生产复现。

补充边界前启动的第二条流水线主动终止，见 pipeline-interruption.txt。核对收尾：其中 failed-prior 已实际 25/25、退出 0；default-second 仅执行依赖阶段即终止，没有测试成功结论和最终退出码。后续未执行；在最终生产源码固定后使用 default-final 等新日志重跑。

`default-final` 退出 1：新增数据库归属测试的 print 触发 avoid_print，一项静态提示，尚未执行默认测试；改为 Flutter debugPrint，断言和故障注入不变，使用另一新日志再次默认检查。原输出保留。

最终 `default-complete` 退出 0：格式无变化、分析无问题、默认 498/498。`e06-final` 退出 0，60/60；数据库探针打印 rejected=true、unknownDatabaseUnchanged=true。历史原样 U1 两项选择器失败仍单列，未改为原样通过。

一次探索读取命令在 app cwd 使用 app/lib 前缀导致路径不存在，改用正确路径继续；一次文档补丁上下文不匹配被工具拒绝，随后按真实标题写入。二者均未修改生产逻辑或覆盖旧材料，不计为测试通过。
