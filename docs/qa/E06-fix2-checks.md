# E06 第二轮复审后修复自检

状态：**E06 待验收，待主 Agent 独立复审**。本轮实现不自行关闭 P2-3/P3-1；第二轮报告对 P2-1/P2-2 的限定独立关闭保留。

## 改动、范围与使用

工程 `D:/yixing-app`，HEAD `6cb91c1de1f273931b0c9de46876d5e2c6d914fd`，分支 `codex/b02-ios-testflight`。本轮开工 3240 项完整当前文件及工作 APK/暂存差异保存在 `.runtime/e06-fix2-20261020`；不从旧 E05/HEAD 重建，后端和密钥配置等已有工作保留。

只改两个生产文件：`local_backup_service.dart` 在同一事务内以 SQLite 内部 rowid 分批推进，每批 256，首批无下界以覆盖负 rowid；游标不进入 NDJSON。所有应包含记录均到达原校验器，NULL/空 ID 明确失败，不自动修库、补造业务 ID 或静默过滤。FormatException 提示“备份记录无效，未导出”；未选媒体、逻辑删除及已删除父事件的媒体仍按原范围排除。稳定 ID、sort_order、时间/时区、城市和实体关系不变，表间保持父子顺序；同表 NDJSON 枚举顺序不作为业务排序，rowid 不作跨库标识。

`restore_directory_claim.dart` 用既有系统原子 mkdir 独占随机 UUID 父锚点，替换长路径失败的 createTempSync；Windows mkdir 与隔离 SQLite 打开共用扩展路径，业务媒体路径仍为规范绝对路径。用超过 260 字符的 Unicode 父目录验证完整恢复、关闭/重开回读及同目标拒绝；不外推 UNC、全部 Windows 文件系统或任意路径。目录/日志/数据库归属保护沿用上轮，不合并覆盖现有用户库。

新正式 `e06_export_cursor_test.dart` 14 项，其余正式测试和两轮独立探针源码/断言原样保留。无新增依赖、版本/SDK/Maven 升级、SQLite v7 迁移、格式/API 变更。实现差异见 [implementation.diff](./E06/fix2-20261020/implementation.diff)，简短方案与官方复用依据见 [contract.md](./E06/fix2-20261020/contract.md)。继续使用原 sqflite/SQLite/Dart IO 和已评估的 ffi 2.2.0；许可证及精确版本/树/OSV 上轮评估不改，不声称新做完整漏洞审计或复制上游代码。

正式入口仍为“我的 → 本机记录 → 本地备份”，选中未删除的已结束旅程，分别选择照片/视频，点击生成并保存；结果显示实际容量、包含类型和保存位置。Android 系统文档保存，桌面下载目录适配；本轮实际页面使用明确隔离保存目录，真实生成/保存/校验/恢复。准备暂停、保存取消/失败为标注故障注入；iOS 备份入口不启用。

备份含所选旅程/事件/文字、轨迹/分段、城市/时区/时间、稳定 ID/排序、选定媒体和有效照片封面；排除逻辑删除、未选原件及关联、失效封面、运行采集会话/播放器占用、缓存、导入日志/游标和凭据。所选缺失/不可读素材、大小或写入错误整次失败。恢复去账号/远程对象，状态 LOCAL、媒体重绑新管理目录 UUID 文件，不启动定位。

`.yxb` v1 非压缩/未加密，清单、大小和 SHA-256 校验，64 KiB 媒体流；复用 E05 门禁与路径占用、同事务元数据快照，不复制 SQLite/WAL。500 旅程、10000 文件、1000000 记录、20 GiB 数据、4 MiB 清单、128 KiB 单记录限额沿用；本机需容纳准备包与保存副本，SHA-256 不提供加密/发送者认证。原包含/排除、取消和文件生命周期见 [原契约](./E06/20261019-implementation/contract.md)。

真实恢复为 `IsolatedBackupRestore.restore(archive, newTarget)`，只接受不存在的新目录和新 v7 库；正式提交前校验字段/关联/选择/哈希，返回成功且日志 complete 才消费。失败/中断保留可识别自有现场，新目录重试；未知/共享文件不删，失去归属不写日志到新目标。中断准备包/锚点/失败现场不自动扫删，长期空间维护限制保留。

## 实际验证与首次失败

统一命令：项目根执行 `E:/python/install/python.exe -X utf8 docs/qa/E06/fix2-20261020/run.py <组名>`。每组 command.json/log/exit.txt 保存参数、cwd、原输出和退出码，首次日志不覆盖。

| 组 | 实际结果 |
| --- | --- |
| default-retry → scripts/app.ps1 -Action check | 退出 0，格式无变化、analyze 无问题、默认 **512/512** |
| failed-e01 | 退出0，原样旧E01页面 **13/13**，首轮默认509/3单列，原因未确定 |
| e06-final | 0，旧 30+30 与新 14，**74/74** |
| independent-confirm / second-confirm | 均 0，原两轮 **10/10、12/12**，源码/断言原样、当前源码一致的全新沙盒，固定相对输出隔离 |
| e05 / e05-independent | 均 0，**22/22 与原七项 7/7** |
| latest / first | 均 0，E03 **4/4、5/5** |
| cover / race / boundary / refresh | 均 0，E04 **1/1、2/2、6/6、3/3** |
| original / adapted | 原样退出 1，**11 通过/2 个既有 U1 多 Scrollable 选择器失败**；适配 0、**13/13**，不改写为原样通过 |
| windows-final | 0，双视口 **18 张/20 项、Flutter 错误 0**，四个页面保存产物真实新库恢复 |
| crash / resume | 工具 0/0；PID 34604→38076，beforeCommit 真退出、不主动关闭库，旧日志 preparing、回滚 0 旅程，旧目标拒绝、新目录照片视频各 1 |
| post-crash / post-resume | 工具 2/2；PID 57552→34212，committed 真退出、preparing 标记、已提交 1 旅程保全，旧目标拒绝、新目录旅程/照片/视频各 1；若工具退出 2，按早退/DDS 日志分列，不记工具成功 |
| apk-final / isolated-apk | 均 0，正式与独立 com.yixing.app.e06qa debug 构建；包名/符号核对，未安装 |
| adb / diff-check | 均 0，无设备；差异无新增空白错误 |

新增 14 项在修复前 **3 通过/11 失败**（源 ID 和长路径）；仅改分页/父锚点后 **13/1**，分阶段诊断确认长路径又在 SQLite 打开失败；补 Windows 扩展打开后 **14/14**，最终再加同测试内重开回读。首次默认在一项 null-aware 语法风格提示处退出 1、未运行默认测试；随后 default-complete 格式分析通过、默认509通过/3个旧E01页面失败，原输出保留，原样定向后再用default-retry复跑。没有修改旧断言或关闭稳定性观察；两轮原样探针首次与最终输出分别保存。详见 [first-failures.md](./E06/fix2-20261020/first-failures.md)，不以诊断退出 0 掩盖长路径首次失败。

新测试覆盖：选择空/空白旅程、事件/分段/点/媒体 NULL 或空 ID；超过一批未选 NULL 图片后仍检出选中坏视频；删除、未选、已删父事件的排除不变；负 rowid/600 条反向业务 ID 的多批轨迹无遗漏，内部游标不入包；Unicode 长路径恢复/重开/重复目标保护。旧 60 继续覆盖元数据/各媒体选择/空数据、恶意输入/容量/关联、导入清理播放占用、写入失败/取消和多阶段恢复。

规模记录为 12001 轨迹点、16 MiB 合成字节视频负载（非可播放视频），19205742 字节容器，定向导出恢复 **11583 ms**；RSS 起/终/进程历史峰值 **174571520 / 184729600 / 236503040**。正常媒体闭环用有来源自制 MP4；合成负载哈希核对，RSS 只是进程观测，不推断单操作独占峰值或真机/20 GiB/百万点/万媒体性能。

实际 Flutter 页面仍为 390×844/文字1.0、360×800/文字1.3、DPR1；正常/处理中/准备取消/保存取消/交接失败/仅元数据成功与封面排除/含媒体成功/缺失失败/空数据均操作。截图人工查看范围见 page-inspection.json；所看长中文/路径可换行、窄屏可滚动，不以图片存在或退出0单独判断，不扩展整图/系统手势结论。[行为证据](./E06/fix2-20261020/windows-final/evidence.json)。

## 固定、交接与边界

最终 `.runtime/e06-fix2-20261020/delivery` 固定当前源码/本轮证据/新双 debug APK；[sources.json](./E06/fix2-20261020/sources.json)、[apks.json](./E06/fix2-20261020/apks.json)、[scope-audit.json](./E06/fix2-20261020/scope-audit.json)、[fixed-audit.json](./E06/fix2-20261020/fixed-audit.json) 与 [artifact-index.json](./E06/fix2-20261020/artifact-index.json) 为实算清单。按3240项开工状态审计变化，旧固定源码/证据/APK 4021 项核对一致，暂存区不变；旧当前源码合法变化不按历史哈希误判。规划正文/完整快照只在本地忽略目录，未改上传范围。

收尾观察到开工后的并行后端 `server/ruoyi-admin/src/main/resources/application.yml` 一行配置值变动，作者未归因。本实现未改该文件，已保存开工副本、当前私有副本与前后哈希，值不进入QA或日志；见 [脱敏观察](./E06/fix2-20261020/concurrent-observation.json)。首次freeze范围断言因此退出1，未创建固定交付；随后只按已观察的精确哈希单列此并行变动，仍保留其他未知变化的审计拒绝。该配置不在E06固定源码或Flutter构建输入内，Flutter源码/沙盒哈希一致，未覆盖后端配置，未据此扩大后端验证结论。

Windows 实际页面、FFI、SQLite 隔离恢复自检与 Android debug 构建分列；ADB 无设备、未安装覆盖真实包，Android 系统保存/mkdir 实机、权限/系统回收/迁移和原 Android15 初始化超时根因/原生门禁/交互待验。iOS 保存入口未启用，构建/设备未验；macOS/release/签名亦未验。任意长路径、UNC/网络目录、同权限恶意进程逐原生调用抢占及实际超大盘耗尽不在通过结论内。

E01～E05 原关闭和 E02 稳定性观察保留；不关闭 E07、整图、A02、I03、D06、A09 整体、E 阶段或双端，未提交/推送。交由原 Astra/xhigh 会话在新目录独立复审，见 [中文交接](./E06/fix2-20261020/handoff.md)。独立通过且由其产出完整下一提示词才启动 Sol/xhigh，新会话统一由本协调聊天创建。
