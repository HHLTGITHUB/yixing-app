"""在真实验证结果齐备后生成修复报告及任务状态，不作独立验收结论"""
from pathlib import Path
import json,re
root=Path('D:/yixing-app');out=Path(__file__).resolve().parent
def read(name):return json.loads((out/name).read_text(encoding='utf-8'))
expected={'default-complete':0,'e06-final':0,'independent-confirm':0,'e05':0,'e05-independent':0,'latest':0,'first':0,'original':1,'adapted':0,'cover':0,'race':0,'boundary':0,'refresh':0,'windows-final':0,'crash':0,'resume':0,'post-crash':2,'post-resume':2,'apk-final':0,'isolated-apk':0,'diff-check':0,'adb':0}
for name,code in expected.items():assert int((out/f'{name}.exit.txt').read_text().strip())==code,name
default=(out/'default-complete.log').read_text(encoding='utf-8')
assert 'All tests passed!' in default and 'No issues found!' in default
count=int(re.findall(r'\+(\d+): All tests passed!',default)[-1])
assert count==498,count
assert '+60: All tests passed!' in (out/'e06-final.log').read_text(encoding='utf-8')
pages=read('windows-final/evidence.json');assert len(pages['checks'])==20 and all(r['matches'] for r in pages['checks']) and not pages['flutterErrors']
scope=read('scope-audit.json');assert not scope['unexpected'] and not scope['oldErrors'] and scope['stagedUnchanged']
scale=read('final-current-artifacts/scale.json')
pre=read('crash-resume.json');post=read('post-commit-result.json')
assert pre['differentProcess'] and pre['rolledBackTripCount']==0 and post['differentProcess'] and post['committedTripsPreserved']==1
assert all(r['packageMatches'] and r['e06DartSymbols'] and r['e06NativeBridge'] for r in read('apk-identity.json'))
summary=f'E06 两项 P2 修复交付（2026-10-19）：**E06 待验收，待主 Agent 独立复审**。提交前校验 v7 列类型/稳定 ID/时间范围与原读取契约；独占认领恢复根/媒体目录，核对父锚点/归属日志并拒绝未知数据库及辅助文件。最终默认 {count}/{count}、E06 60/60、Astra 原独立 10/10；E05 22/22+原七项 7/7，E03/E04 与历史组复跑。18 张实际页面/20 项通过；提交前后跨 PID 恢复成立，正式/隔离 debug APK 已固定，ADB 无设备。首次默认 495/2、静态失败、补充数据库复现及中断命令全部保留；历史 U1 11/2 与适配 13/13、E02 观察和原平台边界继续分列。未提交、未推送'
report=f'''# E06 两项 P2 修复自检与交付

状态：**E06 待验收，待主 Agent 独立复审**。没有自行关闭原两项 P2，没有启动下一开发任务。

## 目标、改动与使用

基于完整当前工作区和本轮开工基线，HEAD `{scope['head']}`、分支 `{scope['branch']}`。开工保全 {scope['baselineCount']} 项文件、暂存/工作区差异和工作 APK，位置 `.runtime/e06-fix-20261019`；没有从旧 E05/HEAD 重做，原后端/密钥配置/未提交成果保留。

P2-1 增加 `backup_record_validation.dart`：按 v7 准确列集合、必填/可空、String/int/finite num 校验，稳定 ID 非空且不强制 UUID，所有时间为 DateTime 可表示的整数毫秒；导出与恢复共用，提交前调用现有领域读取器验证。未知时区、旧可空时间、非 UUID ID 和全未知视频属性继续兼容。

P2-2 增加 `restore_directory_claim.dart`：系统原子 mkdir 独占新根与媒体目录；校验前创建随机父锚点，阶段间核对逐级真实目录、随机标记和操作日志 token。未知目标/祖先/媒体子树或日志替换被拒绝，不写 failed 到失去归属的目标，不扫描清理未知现场。另用真实探针确认并修复并发出现有效数据库的同类边界：打开前拒绝主文件、WAL/SHM/journal，独占建立本次空主文件。未知数据库哈希保全。

服务 `local_backup_service.dart` 接入上述两点；新增 `app/test/e06_restore_validation_test.dart` 30 项。已有 ffi **2.2.0** 提升为直接固定依赖，无版本升级、新增解析包、Maven/SDK 变更或 schema 迁移。更新 open-source、tech-stack、任务状态和本轮 QA，具体 [实现差异](./E06/fix-20261019/implementation.diff)、[修复契约](./E06/fix-20261019/contract.md)、[依赖评估](./E06/fix-20261019/dependencies.md)。原 E06 30 项及旧探针断言均未修改。

入口仍为“我的 → 本机记录 → 本地备份”，选择已结束且未删除旅程，分别选择照片/视频，生成并保存。实际字节数、媒体范围和保存位置由结果显示。Android 系统保存、桌面下载目录适配和未加密提示沿用原实现；本轮 Windows 页面用显式隔离保存目录执行真实写入/校验/恢复，保存取消/失败及准备暂停为标注的故障注入。iOS 正式入口不启用。

包含所选有效旅程、事件、文字、轨迹/分段、时区/时间、城市、排序、视频属性、媒体关联及有效照片封面；未选素材行/文件及其封面、逻辑删除内容、失效封面、采集会话、播放器占用、缩略图缓存、导入恢复日志、清理游标、配置/凭据不进入包。源绝对路径重新绑定到隔离根下 UUID 文件，去远程对象和账号归属，状态 LOCAL，不启动定位。缺失/不可读或大小不符的已选素材使整次失败。

`.yxb` 非压缩、未加密 v1 容器，清单/大小/SHA-256 校验；分批 256 记录，64 KiB 流式媒体，复用 E05 门禁与路径占用，不复制 SQLite 主文件/WAL。上限 500 旅程、10000 文件、1000000 记录、20 GiB 数据、4 MiB 清单、128 KiB 单记录；本机需容纳准备包及保存副本。完整包含/排除和保存语义见 [原契约](./E06/20261019-implementation/contract.md)。

隔离恢复调用 `IsolatedBackupRestore.restore(archive, target)`，只接受不存在的新目录，真实新 v7 库事务插入并验证关联后提交；正常返回且日志 complete 才可消费。失败/中断保留可识别现场，重启以新目标重试，不覆盖/合并现有库。成功释放父锚点，根/媒体保留小型归属标记；崩溃锚点保留，不自动扫删。业务格式、稳定 ID、排序与 E05 管理目录命名契约不变。

## 命令与真实结果

在项目根执行 `E:/python/install/python.exe -X utf8 docs/qa/E06/fix-20261019/run.py <组名>`；每组保存参数/cwd 的 command.json、原始 log 和 exit.txt。静态独立命令也保留日志/退出码。

| 组名或命令 | 实际结果 |
| --- | --- |
| `default-complete` → `scripts/app.ps1 -Action check` | 退出 0，format 无变化、analyze 无问题，默认 **{count}/{count}** |
| `e06-final` | 退出 0，旧 30 + 新 30，**60/60**；未知有效数据库被拒绝、哈希不变 |
| `independent-confirm` | 退出 0，Astra 原样 **10/10**；绝对原源码/断言，当前源码逐项相同沙盒执行，固定相对输出隔离，见 independent-current-origin.json / sandbox-source.json |
| `e05 e05-independent` | 均 0，**22/22、原七项 7/7** |
| `latest first` | 均 0，E03 **4/4、5/5** |
| `cover race boundary refresh` | 均 0，E04 **1/1、2/2、6/6、3/3** |
| `original` / `adapted` | 原样退出 1，**11 通过/2 既有 U1 多 Scrollable 选择器失败**；适配退出 0，**13/13**，分列 |
| `windows-final` | 0，**18 张、20 项检查、Flutter 错误 0**；四个页面保存包真实隔离恢复 |
| `crash resume` | 工具均 0；PID {pre['previousPid']}→{pre['resumedPid']}，提交前退出未主动关闭库；旧目标拒绝、回滚 0 旅程、新库照片视频各 1 |
| `post-crash post-resume` | 工具均 2（早退，DDS 未附着），不记工具成功；PID {post['crashedPid']}→{post['resumedPid']}，日志 preparing、已提交 1 旅程保留、旧目标拒绝、新目标回读旅程/照片/视频各 1 |
| `apk-final isolated-apk` | 均 0，正式/隔离 Android debug 构建通过，包名/编译符号核对；未安装 |
| `adb diff-check` | 均 0，无设备；无新增空白错误 |

首次默认 495 通过/2 旧测试失败（E01 超时、E02 任务顺序），定向原样 25/25；保留稳定性观察。两次新增静态提示、数据库归属真实复现、测试清理首次错误、主动终止的部分 default-second 以及后续复跑均见 [首次失败](./E06/fix-20261019/first-failures.md)，旧断言不改。default-final 只到静态失败，没有执行默认测试；最终采用不同名 default-complete。

新 30 项覆盖坏标量/必填 ID/时间越界、旧数据兼容、源库坏字段、校验中目标出现、父目录替换（普通目录/链接或联接）、根/日志替换、未知媒体子树和有效数据库冲突。原 30 继续覆盖正常/空/各媒体选择、缺失/不可读/写入失败/取消、恶意包与容量限额、重复 ID/关联、删除/运行状态、E05 导入清理占用及多阶段重试。

规模：12001 轨迹点、16 MiB 合成字节视频负载（不称可播放视频）、19205742 字节容器，本次定向导出/恢复 **{scale['elapsedMs']} ms**；RSS 起/终/进程历史峰值 **{scale['rssBefore']} / {scale['rssAfter']} / {scale['processPeakRss']}** 字节。负载哈希已比对，正常媒体闭环使用既有有来源的自制 MP4；该数值受同机运行构建等负载影响，不能认定单操作独占内存峰值或外推手机、20 GiB/百万点/万媒体。

实际查看双视口正常、处理中、保存取消、交接/缺失失败、仅元数据/含媒体成功等 8 张截图；中文/长路径可换行，窄屏可滚动，所看内容未见横向溢出。390×844/字 1.0 与 360×800/字 1.3、DPR1；准备暂停/保存取消失败明确注入，其他真实业务/文件/恢复。行为与恢复结果见 [页面 evidence](./E06/fix-20261019/windows-final/evidence.json)，查看说明见 page-inspection.json；不以图片存在或退出 0 单独认定通过，不扩展整图/系统手势结论。

## 固定材料、保全和限制

最终固定目录 `.runtime/e06-fix-20261019/delivery`；[sources](./E06/fix-20261019/sources.json)、[apks](./E06/fix-20261019/apks.json)、[范围审计](./E06/fix-20261019/scope-audit.json)、[固定核对](./E06/fix-20261019/fixed-audit.json)和 [证据索引](./E06/fix-20261019/artifact-index.json)记录实算哈希/结果。当前合法变化按本轮基线审计，旧固定副本单独核对；入场后保全审计核对 {scope['oldArtifactsChecked']} 项旧产物一致，暂存区不变。规划全文/快照仅存本地忽略目录，不改忽略或上传规则。

Windows FFI 和隔离恢复/实际 Flutter 页面已自检；Android 双 debug 构建通过，系统保存与新增 mkdir 的 Android 实机调用未验证；ADB 无设备，不安装/覆盖真实包；iOS 构建/设备未验证且保存入口未启用。SHA-256 不提供加密或发送者认证；与本应用同权限恶意进程在原生调用之间替换目录不在已验证防护结论内。长期中断准备包/失败恢复现场的容量维护仍需人工辨认，不自动删除未知目录。

E01～E05 原关闭范围、E02 稳定性观察、Android15 初始化超时根因/迁移/原生门禁/交互及真机/iOS 待验保留；不关闭 E07、整图、A02、I03、D06、A09 整体、E 阶段或双端。中文 [交接](./E06/fix-20261019/handoff.md) 交由原 Astra/xhigh 会话独立复审；通过且由其生成完整下一提示词后，才按用户授权启动 Sol/xhigh 开发。
'''
(root/'docs/qa/E06-fix-checks.md').write_text(report,encoding='utf-8')
checks=root/'docs/qa/E06-checks.md'
checks.write_text('> 最新修复交付：**E06 待验收，待主 Agent 独立复审**。原两项 P2 修复及补充数据库归属边界已自检，见 [本轮修复报告](./E06-fix-checks.md)。以下保留初次实现历史，不代替最新验证\n\n'+checks.read_text(encoding='utf-8'),encoding='utf-8')
for rel,link in [('开发计划.md','./docs/qa/E06-fix-checks.md'),('conductor/tracks.md','../docs/qa/E06-fix-checks.md'),('docs/agent-handoff.md','./qa/E06-fix-checks.md')]:
 path=root/rel;text=path.read_text(encoding='utf-8')
 text='> '+summary+f'。见 [修复自检]({link})\n\n'+text
 lines=text.splitlines()
 for i,line in enumerate(lines):
  if line.startswith('| E06 |'):
   lines[i]=f'| E06 | 实现本地备份导出并验证恢复 | E05、C02 | 备份含必要元数据和选定媒体，可在隔离测试数据中恢复；说明容量与保存范围 | **E06 待验收，待主 Agent 独立复审**：两项 P2 与补充未知库冲突已修复自检；默认 {count}/{count}、E06 60/60、原独立 10/10，双视口 18/20、双 APK 构建；无设备，原平台边界保留，见 [修复报告]({link}) |'
  elif line.startswith('| E：'):
   label='E：照片视频、完整回看与备份' if rel=='开发计划.md' else 'E：媒体、完整回看与备份'
   detail=f'[E06 修复]({link})：默认 {count}/{count}、60/60、原独立 10/10，18 张页面/20 项，双 debug 构建；无设备，E07、整阶段/平台与 E02 观察不关闭'
   stage='进行中（E06 待验收，待主 Agent 独立复审；E01～E05 原关闭范围保留）'
   lines[i]=f'| {label} | {stage} | E06 两项 P2 和补充库归属修复已自检；E07 待开始 | {detail} |' if rel=='开发计划.md' else f'| {label} | {stage} | {detail} |'
 path.write_text('\n'.join(lines)+'\n',encoding='utf-8')
print('报告和三份任务状态同步，待独立复审')
