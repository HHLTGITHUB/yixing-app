"""仅同步三份状态文档，完整规划差异保存在被忽略的本地目录"""
from pathlib import Path
import difflib
ROOT=Path('D:/yixing-app');LOCAL=ROOT/'.runtime/e06-review-fix-20261019-astra'
summary='**E06 继续待修复，第二轮 Astra 独立复审未通过**。原 P2-1 恢复字段、P2-2 目标认领在 Windows 原复现范围关闭（原十项 10/10）；新增 P2-3：空/NULL 源 ID 被分页跳过，备份可成功却漏内容或无法恢复；另有非阻断 P3-1 Windows 长路径父锚点失败。默认首次 498/498、E06 60/60、E05 22/22+原七项 7/7，新增独立 7 通过/5 失败；E03/E04 原样回归通过，历史 U1 原样 11/2 与旧适配 13/13 分列。18 张实际页面/20 项通过，提交前后不同 PID/现场/新目录恢复成立；提交后 Flutter 工具均退出 2，不记工具成功。新双固定 APK 与输入核对，无设备、未重建安装；Android 系统保存/mkdir 实机、Android15 根因/迁移/门禁/交互及 iOS 等边界保留。E01～E05 原关闭范围和 E02 观察不扩大，不关闭 E07/整图/A02/I03/D06/A09整体/E阶段/双端；未提交、未推送，未生成下一任务提示词。'
changes=[]
for name,link in [('开发计划.md','./docs/qa/E06/review-fix-20261019-astra/report.md'),('conductor/tracks.md','../docs/qa/E06/review-fix-20261019-astra/report.md'),('docs/agent-handoff.md','./qa/E06/review-fix-20261019-astra/report.md')]:
    path=ROOT/name; old=path.read_bytes().decode('utf-8')
    assert not old.startswith('> E06 第二轮 Astra 独立复审')
    new=f'> E06 第二轮 Astra 独立复审（2026-10-19）：{summary}见 [第二轮独立报告]({link})\n\n'+old
    lines=new.splitlines(keepends=True)
    for i,line in enumerate(lines):
        if name=='开发计划.md' and line.startswith('| E：照片视频、完整回看与备份 |'):
            lines[i]='| E：照片视频、完整回看与备份 | 进行中（E06 继续待修复，第二轮 Astra 复审未通过；E01～E05 原范围保留） | 原两项 P2 本地原复现关闭，新增 P2-3 源 ID 分页遗漏及非阻断 P3-1 长路径限制；E07 待开始 | [E06 第二轮复审](./docs/qa/E06/review-fix-20261019-astra/report.md)；默认 498/498、原独立 10/10、新独立 7 通过/5 失败；平台/构建/设备分列，E02 观察保留 |\n'
        if name=='开发计划.md' and line.startswith('| E06 |'):
            lines[i]='| E06 | 实现本地备份导出并验证恢复 | E05、C02 | 备份含必要元数据和选定媒体，可在隔离测试数据中恢复；说明容量与保存范围 | **继续待修复，第二轮 Astra 独立复审未通过**：原 P2-1/P2-2 本地原复现关闭；新 P2-3 源空/NULL ID 分页遗漏，非阻断 P3-1 长路径父锚点失败。默认 498/498、E06 60/60、原独立 10/10、新独立 7/5，18 张页面/20 项；见 [第二轮独立报告](./docs/qa/E06/review-fix-20261019-astra/report.md)，平台边界保留 |\n'
        if name=='conductor/tracks.md' and line.startswith('| E：媒体、完整回看与备份 |'):
            lines[i]='| E：媒体、完整回看与备份 | 进行中（E06 继续待修复，第二轮 Astra 未通过；E01～E05 原范围保留） | [E06 第二轮复审](../docs/qa/E06/review-fix-20261019-astra/report.md)：原两项 P2 本地原复现关闭；新 P2-3 源 ID 分页遗漏、非阻断 P3-1 长路径。默认 498/498、E06 60/60、原独立 10/10，新独立 7 通过/5 失败；18 张实际页面/20 项、固定 APK 核对。无设备，原平台待查/iOS/E02 观察不扩大，不启动下一任务 |\n'
    new=''.join(lines);path.write_bytes(new.encode('utf-8'))
    changes.extend(difflib.unified_diff(old.splitlines(True),new.splitlines(True),fromfile='第二轮复审前/'+name,tofile='第二轮复审后/'+name))
(LOCAL/'status-update.diff').write_text(''.join(changes),encoding='utf-8')
print('已同步三份状态、计划总览和 E06 行；完整规划差异仅留本地')
