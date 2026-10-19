"""只同步 E05 独立复审状态，保留原交付及历史复审全文"""
from pathlib import Path
import difflib

ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
summary = '> 最新 E05 主 Agent 独立复审（2026-10-19）：**E05 Windows 本地功能范围已完成（独立复审通过）**。本轮未发现新的可确认阻断缺陷；主 Agent 默认首次 438/438、E05 22/22、新增独立边界 7/7，E03 4/4、5/5，E04 返回/竞态/边界/共享 1/1、2/2、6/6、3/3；历史原样 11 通过/2 个 U1 选择器失败与旧适配 13/13 分列。独立重生成双视口实际页面 18 张、18 项检查通过、Flutter 错误 0。399 项交付源码/证据、双工作/固定 APK 及 2856 项旧产物入场核对一致；本轮仅新增复审材料并同步三份状态文档，生产/正式测试/后端/暂存区及原证据保全。ADB 无设备，本轮未重建或安装 APK；Android15 初始化超时根因、设备迁移/原生门禁/交互及真机/iOS 待验，E01～E04 原范围与 E02 稳定性观察保留。E06、整图/A02/I03/D06/A09整体/E阶段/双端范围不关闭，未提交、未推送。见 [E05 独立复审]({link})'
plan_stage = '| E：照片视频、完整回看与备份 | 进行中（E05 Windows 本地范围独立复审通过；E01～E04 原范围保留） | E05 删除与清理通过独立复审：默认 438/438、E05 22/22、新边界 7/7、双视口实际页面 18/18；E06 待开始 | [E05 独立复审](./docs/qa/E05/review-20261019/report.md)；Android debug 构建证据与双包哈希核对，本轮无设备、未重建/安装；Android15 启动根因/迁移/门禁/交互、真机/iOS、整阶段及 E02 稳定性观察保留 |'
plan_task = '| E05 | 补齐删除与磁盘清理规则 | E01～E04 | 删除事件和旅程后关联文件按规则处理，不误删其他事件仍使用的媒体 | 已完成，Windows 本地功能范围独立复审通过：默认首次 438/438、E05 22/22、新边界 7/7、实际页面 18/18，旧探针回归与历史选择器失败分列；双 debug 构建证据/源码/APK 哈希核对。本轮无设备、未重建或安装，Android/iOS 与原平台边界待验，见 [E05 独立复审](./docs/qa/E05/review-20261019/report.md) |'
track_stage = '| E：媒体、完整回看与备份 | 进行中（E05 Windows 本地范围独立复审通过；E01～E04 原范围保留） | [E05 独立复审](../docs/qa/E05/review-20261019/report.md)：默认首次 438/438、E05 22/22、新边界 7/7、双视口实际页面 18/18；E03/E04 旧探针通过，历史原样 11/2（U1 选择器）与适配 13/13 分列。双 debug 构建证据与源码/APK 哈希核对，本轮无设备、未重建/安装；Android15 初始化超时/迁移/门禁/交互、真机/iOS、E06、整图/A02/I03/D06/A09整体/E阶段及 E02 稳定性观察保留 |'
changes = []
for name, link in [('开发计划.md', './docs/qa/E05/review-20261019/report.md'), ('conductor/tracks.md', '../docs/qa/E05/review-20261019/report.md'), ('docs/agent-handoff.md', './qa/E05/review-20261019/report.md')]:
    path = ROOT/name
    original = path.read_bytes().decode('utf-8')
    assert '最新 E05 主 Agent 独立复审（2026-10-19）' not in original
    lines = original.splitlines(keepends=True)
    replaced = 0
    for index, line in enumerate(lines):
        value = None
        if name == '开发计划.md' and line.startswith('| E：照片视频、完整回看与备份 |'):
            value = plan_stage
        elif name == '开发计划.md' and line.startswith('| E05 |'):
            value = plan_task
        elif name == 'conductor/tracks.md' and line.startswith('| E：媒体、完整回看与备份 |'):
            value = track_stage
        if value:
            lines[index] = value + ('\r\n' if line.endswith('\r\n') else '\n')
            replaced += 1
    assert replaced == (2 if name == '开发计划.md' else 1 if name == 'conductor/tracks.md' else 0)
    updated = summary.format(link=link) + '\r\n\r\n' + ''.join(lines)
    path.write_bytes(updated.encode('utf-8'))
    changes.extend(difflib.unified_diff(original.splitlines(True), updated.splitlines(True), fromfile='复审前/'+name, tofile='复审后/'+name))
(OUT/'status-update.diff').write_bytes(''.join(changes).encode('utf-8'))
print('已同步开发计划顶部、阶段总览、E05 行及 tracks、交接顶部，保留原记录')
