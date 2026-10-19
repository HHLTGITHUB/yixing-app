"""仅同步 E04 复审状态，原交付证据及其他任务范围保持原样"""
from pathlib import Path
import sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/review-20261015'
summary='**E04 待修复，本轮主 Agent 独立复审未通过（1 项 P2）**。已显示封面在离页期间原图缺失，返回刷新不更新缺失提示，完整重建页面对照正常；独立默认 401/401、最新 4/4、首轮 5/5，原样历史 11/2（U1 选择器）与适配 13/13 分列，新增边界探针 6/6，封面缺失对照 0/1。229 项源码、426 项原证据与工作/固定 APK 核对一致。Android 原三次初始化超时证据成立，本轮无在线设备，根因未定位、设备迁移/交互不计通过。E01～E03 原范围、E02 稳定性观察及整图/A02/I03/D06/A09整体/E阶段/平台边界保留，未改生产源码/正式测试/原交付证据，未提交、未推送'
files=['开发计划.md','conductor/tracks.md','docs/agent-handoff.md']
for name in files:
    path=ROOT/name
    backup=OUT/'status-before'/name
    if backup.exists(): raise RuntimeError('不覆盖同步前备份')
    backup.parent.mkdir(parents=True,exist_ok=True)
    raw=path.read_bytes()
    backup.write_bytes(raw)
    source=raw.decode('utf-8-sig')
    if name=='开发计划.md':
        link='./docs/qa/E04/review-20261015/report.md'
        lines=source.splitlines()
        for i,line in enumerate(lines):
            if line.startswith('| E：照片视频、完整回看与备份 |'):
                lines[i]='| E：照片视频、完整回看与备份 | 进行中（E01/E02/E03 原本地范围保留；E04 待修复） | E04 独立默认 401/401、新边界 6/6，封面缺失返回对照 0/1；原样历史 11/2 与适配 13/13 分列 | [E04 独立复审]('+link+') 未通过（1 项 P2）；Android 初始化超时/根因待查，本轮无设备，不计迁移/交互通过；真机/iOS、后续任务及整阶段不关闭 |'
            if line.startswith('| E04 |'):
                cells=line.split('|')
                cells[-2]=' 待修复，本轮主 Agent 独立复审未通过（1 项 P2）：封面原图缺失后返回刷新提示不更新，重建对照正常；默认 401/401，新边界 6/6，缺失对照 0/1，原样历史 11/2、适配 13/13；Android 原初始化超时根因待查，本轮无在线设备，平台范围不关闭，见 [E04 独立复审]('+link+') '
                lines[i]='|'.join(cells)
        source='\n'.join(lines)+'\n'
    elif name=='conductor/tracks.md':
        link='../docs/qa/E04/review-20261015/report.md'
        lines=source.splitlines()
        for i,line in enumerate(lines):
            if line.startswith('| E：媒体、完整回看与备份 |'):
                lines[i]='| E：媒体、完整回看与备份 | 进行中（E01/E02/E03 原本地范围保留；E04 待修复） | [E04 独立复审]('+link+') 未通过（1 项 P2）：封面原图缺失后的返回刷新遗漏；默认 401/401、边界 6/6、缺失对照 0/1，原样历史 11/2 与适配 13/13。Android 初始化超时根因待查，本轮无在线设备；E01～E03、真机/iOS/整图/A02/I03/D06 及 E02 稳定性观察保留 |'
        source='\n'.join(lines)+'\n'
    else:link='./qa/E04/review-20261015/report.md'
    note='> 最新 E04 主 Agent 独立复审（2026-10-15）：'+summary+'。见 [独立复审报告]('+link+')\n\n'
    # 沿用原文件换行与 BOM，不额外改变无关正文
    output=(note+source).replace('\r\n','\n')
    if b'\r\n' in raw:output=output.replace('\n','\r\n')
    encoded=output.encode('utf-8')
    if raw.startswith(b'\xef\xbb\xbf'):encoded=b'\xef\xbb\xbf'+encoded
    path.write_bytes(encoded)
    print(name)
