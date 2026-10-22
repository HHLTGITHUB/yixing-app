"""同步复审结论，完整规划差异仅保存到本地被忽略目录"""
from pathlib import Path
import difflib

ROOT=Path('D:/yixing-app')
LOCAL=ROOT/'.runtime/e06-review-20261019-astra'
summary='**E06 待修复，本轮 Astra 独立复审未通过（2 项 P2）**。哈希正确的异常时间/空媒体 ID 被写为 complete 后 repository 回读失败；目标在校验期间出现会被错误认领并覆盖已有标记。默认 468/468、E06 30/30、E05 22/22+原独立 7/7，新增独立 5 通过/5 失败；E03/E04 原样回归通过，历史 U1 选择器 11/2 与适配 13/13 分列。双视口 18 张/20 项检查、Flutter 错误 0；提交后退出的不同 PID/现场/新目录恢复已核对，两条 Flutter 工具均退出 2，不记工具成功。双固定 APK 身份核对，ADB 无设备，未重建/安装；Android 系统保存、Android15 根因/迁移/门禁/交互及 iOS 等范围待验。E01～E05 原关闭范围和 E02 稳定性观察保留，不关闭 E07/整图/A02/I03/D06/A09整体/E阶段/双端，未提交、未推送。'
diff=[]
for name,link in [('开发计划.md','./docs/qa/E06/review-20261019-astra/report.md'),('conductor/tracks.md','../docs/qa/E06/review-20261019-astra/report.md'),('docs/agent-handoff.md','./qa/E06/review-20261019-astra/report.md')]:
    path=ROOT/name
    old=path.read_bytes().decode('utf-8')
    assert not old.startswith('> E06 Astra 独立复审')
    new=f'> E06 Astra 独立复审（2026-10-19）：{summary}见 [独立报告]({link})\n\n'+old
    lines=new.splitlines(keepends=True)
    for i,line in enumerate(lines):
        if name=='开发计划.md' and line.startswith('| E：照片视频、完整回看与备份 |'):
            lines[i]='| E：照片视频、完整回看与备份 | 进行中（E06 待修复，Astra 独立复审未通过；E01～E05 原关闭范围保留） | E06 正常闭环已验证，异常字段/目标归属两项 P2 待修复；E07 待开始 | [E06 独立复审](./docs/qa/E06/review-20261019-astra/report.md)；默认 468/468，新增独立 5 通过/5 失败；构建与设备分列，原平台待查及 E02 观察保留 |\n'
        if name=='开发计划.md' and line.startswith('| E06 |'):
            lines[i]='| E06 | 实现本地备份导出并验证恢复 | E05、C02 | 备份含必要元数据和选定媒体，可在隔离测试数据中恢复；说明容量与保存范围 | **待修复，Astra 独立复审未通过（2 项 P2）**：异常字段仍 complete、目标竞态覆盖旧标记；默认 468/468、E06 30/30，新增独立 5 通过/5 失败，双视口 18 张/20 项；修复后原样复审，见 [独立报告](./docs/qa/E06/review-20261019-astra/report.md)，平台边界保留 |\n'
        if name=='conductor/tracks.md' and line.startswith('| E：媒体、完整回看与备份 |'):
            lines[i]='| E：媒体、完整回看与备份 | 进行中（E06 待修复，Astra 独立复审未通过；E01～E05 原关闭范围保留） | [E06 独立复审](../docs/qa/E06/review-20261019-astra/report.md)：异常字段回读和目标归属两项 P2；默认 468/468、E06 30/30、E05 22/22+7/7，新增独立 5 通过/5 失败。18 张实际页面/20 项通过；固定 APK 核对、无设备，Android 系统保存/原平台待查与 iOS 未验，不关闭 E07/整阶段和 E02 观察 |\n'
    new=''.join(lines)
    path.write_bytes(new.encode('utf-8'))
    diff.extend(difflib.unified_diff(old.splitlines(True),new.splitlines(True),fromfile='复审前/'+name,tofile='复审后/'+name))
(LOCAL/'status-update.diff').write_text(''.join(diff),encoding='utf-8')
print('仅同步开发计划总览/E06编号行、tracks摘要和交接顶部，历史结论保留')
