"""同步 E06 限定完成状态；规划全文差异仅保存在本地被忽略目录"""
from pathlib import Path
import difflib
ROOT=Path('D:/yixing-app');LOCAL=ROOT/'.runtime/e06-review-fix2-20261020-astra'
summary='**E06 Windows 本地功能范围已完成（第三轮 Astra 独立复审通过），按用户最新要求结束本次任务，不接续下一开发任务**。P2-3 分页漏行与 P3-1 长路径恢复失败关闭，原 P2-1/P2-2 限定关闭保留。默认首次 512/512、E06 74/74、原两轮独立 10/10 与 12/12；新增 4 通过/1 长路径枚举观察失败，另起现场观察通过，明确保留非阻断 P3-2 小型父锚点残留，不改写首次失败。E05 22/22+7/7、E03/E04 原回归通过；历史 U1 原样11/2与旧适配13/13、E02稳定性观察分列保留。18张实际页面/20项通过，提交前后跨PID现场及新目录恢复成立；提交后工具2/2不记成功。431项固定材料、双APK及旧证据核对；无设备、未重建安装，Android系统保存/mkdir实机、Android15根因/迁移/门禁/交互和iOS等待验。E01～E05原范围保留，不关闭E07/整图/A02/I03/D06/A09整体/E阶段/双端；未提交、未推送。'
diff=[]
for name,link in [('开发计划.md','./docs/qa/E06/review-fix2-20261020-astra/report.md'),('conductor/tracks.md','../docs/qa/E06/review-fix2-20261020-astra/report.md'),('docs/agent-handoff.md','./qa/E06/review-fix2-20261020-astra/report.md')]:
    file=ROOT/name;old=file.read_bytes().decode('utf-8');assert not old.startswith('> E06 第三轮 Astra 独立复审')
    new=f'> E06 第三轮 Astra 独立复审（2026-10-19，客户端 UTC-8）：{summary}见 [第三轮独立报告]({link})\n\n'+old
    lines=new.splitlines(keepends=True)
    for i,line in enumerate(lines):
        if name=='开发计划.md' and line.startswith('| E：照片视频、完整回看与备份 |'):
            lines[i]='| E：照片视频、完整回看与备份 | 进行中（E06 Windows 本地功能独立复审通过；用户要求本次任务到此结束） | E01～E06 原限定本地范围保留；E07 待开始，平台/整图/稳定性观察未关闭 | [E06 第三轮复审](./docs/qa/E06/review-fix2-20261020-astra/report.md)：默认512/512、E06 74/74、原独立10/10+12/12；保留非阻断小锚点残留与设备边界，不继续派发下一任务 |\n'
        if name=='开发计划.md' and line.startswith('| E06 |'):
            lines[i]='| E06 | 实现本地备份导出并验证恢复 | E05、C02 | 备份含必要元数据和选定媒体，可在隔离测试数据中恢复；说明容量与保存范围 | **已完成，Windows 本地功能第三轮 Astra 独立复审通过**：P2-3/P3-1关闭，原P2-1/P2-2范围保留；默认512/512、E06 74/74、原两轮独立10/10+12/12、18张页面/20项；非阻断长路径小锚点残留、稳定性/平台边界保留。按用户要求结束，不接续新任务，见 [独立报告](./docs/qa/E06/review-fix2-20261020-astra/report.md) |\n'
        if name=='conductor/tracks.md' and line.startswith('| E：媒体、完整回看与备份 |'):
            lines[i]='| E：媒体、完整回看与备份 | 进行中（E06 Windows 本地功能第三轮独立复审通过；本次任务结束） | [第三轮独立复审](../docs/qa/E06/review-fix2-20261020-astra/report.md)：P2-3/P3-1关闭，原P2-1/P2-2限定关闭；默认512/512、E06 74/74、原独立10/10+12/12、页面18张/20项。新增4通过/1观察失败及补充观察分列，非阻断小锚点残留；E02观察和原平台/整阶段边界保留，按用户最新要求不继续创建开发任务 |\n'
    new=''.join(lines);file.write_bytes(new.encode('utf-8'))
    diff.extend(difflib.unified_diff(old.splitlines(True),new.splitlines(True),fromfile='第三轮复审前/'+name,tofile='第三轮复审后/'+name))
(LOCAL/'status-update.diff').write_text(''.join(diff),encoding='utf-8')
print('三份状态及计划总览/E06行已同步；用户要求不接续下一任务')
