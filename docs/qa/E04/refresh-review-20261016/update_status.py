"""同步主 Agent 本地验收结论，不扩大平台或其他任务关闭范围"""
from pathlib import Path
import re,sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app');OUT=ROOT/'docs/qa/E04/refresh-review-20261016'
summary='**P2-1 本地复审通过并关闭；E04 Windows 本地功能范围已完成（独立复审通过）**。第二轮原样竞态 2/2、第一轮返回 1/1、独立默认首次 416/416；E03 原 4/4、5/5，历史原样 11/2（U1 选择器）与旧适配 13/13 分列，六项边界 6/6；新增共享刷新/跨三代/双失败探针 3/3，确认取消隔离、文件状态新鲜度及显式重试。236 项源码、112 项本轮与 652 项旧证据、688 项旧固定源码和工作/固定 APK 核对一致，完整工作区及暂存区保全。ADB 无设备，新包未安装；Android15 初始化超时根因、设备迁移/原生门禁/交互继续待查，另一轮 Android12 正式包启动不替代本轮证据。E01～E03 原范围、E02 稳定性观察及整图/A02/I03/D06/A09整体/E阶段/平台边界保留，未改生产/正式测试/后端/原证据，未提交、未推送'
for name,link in [('开发计划.md','./docs/qa/E04/refresh-review-20261016/report.md'),('conductor/tracks.md','../docs/qa/E04/refresh-review-20261016/report.md'),('docs/agent-handoff.md','./qa/E04/refresh-review-20261016/report.md')]:
    path=ROOT/name;raw=path.read_bytes();backup=OUT/'status-before'/name
    if backup.exists():raise RuntimeError('不覆盖状态修改前副本')
    backup.parent.mkdir(parents=True,exist_ok=True);backup.write_bytes(raw)
    text=raw.decode('utf-8-sig').replace('\r\n','\n')
    if name=='开发计划.md':
        line='| E：照片视频、完整回看与备份 | 进行中（E01～E03 原本地范围保留；E04 Windows 本地范围已完成） | E04 P2-1 第三轮独立复审关闭；原样竞态 2/2、返回 1/1、默认 416/416、新共享边界 3/3 | [E04 第三轮独立复审]('+link+')；Android15 启动根因/设备迁移/原生门禁/交互仍待查，真机/iOS、后续任务及整阶段不关闭，E02 稳定性观察保留 |'
        text,count=re.subn(r'^\| E：照片视频、完整回看与备份 \|.*$',lambda _:line,text,flags=re.M);assert count==1
        def e04(match):
            cells=match.group().split('|')
            cells[-2]=' Windows 本地功能范围已完成（第三轮独立复审通过），P2-1 本地关闭：原样竞态 2/2、返回 1/1、默认首次 416/416、新共享刷新/跨代/失败边界 3/3；历史原样 11/2、适配 13/13，六项边界 6/6。ADB 无设备，新包未安装，Android15 启动/设备迁移/原生门禁及真机/iOS继续待验；D06/整图/其他平台不关闭，见 [第三轮独立复审]('+link+') '
            return '|'.join(cells)
        text,count=re.subn(r'^\| E04 \|.*$',e04,text,flags=re.M);assert count==1
    elif name=='conductor/tracks.md':
        line='| E：媒体、完整回看与备份 | 进行中（E01～E03 原本地范围保留；E04 Windows 本地范围已完成） | [E04 第三轮独立复审]('+link+') 通过，P2-1 本地关闭：原样 2/2、1/1、默认 416/416，新共享边界 3/3，旧边界 6/6，历史原样 11/2 与适配 13/13 分列。Android15 初始化超时/设备迁移/门禁仍待查，本轮无设备；真机/iOS、整图/A02/I03/D06/E阶段及 E02 稳定性观察保留 |'
        text,count=re.subn(r'^\| E：媒体、完整回看与备份 \|.*$',lambda _:line,text,flags=re.M);assert count==1
    text='> 最新 E04 第三轮独立复审（2026-10-16）：'+summary+'。见 [独立报告]('+link+')\n\n'+text
    if b'\r\n' in raw:text=text.replace('\n','\r\n')
    output=text.encode('utf-8')
    if raw.startswith(b'\xef\xbb\xbf'):output=b'\xef\xbb\xbf'+output
    path.write_bytes(output);print(name)
