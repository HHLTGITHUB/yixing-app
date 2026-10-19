"""仅同步 E04 第二轮独立复审结果，保留其他任务和历史交付"""
from pathlib import Path
import re,sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/fix-review-20261016'
summary='**E04 继续待修复，本轮独立复审未通过；P2-1 部分改善但未关闭**。上轮已显示封面返回探针原样 1/1，独立默认 408/408，原 E03 4/4、5/5，历史原样 11/2（U1 选择器）、适配 13/13，六项边界 6/6；新增生产历史页竞态 0/2：新投影与旧需求释放均成立，但新需求共用刷新前 Future，原图缺失/恢复首次刷新状态过期，再刷新对照正确。230 项源码、90 项本轮及 498 项旧证据、458 项旧固定源码、工作/固定 APK 核对一致。ADB 无设备，Android15 隔离初始化超时根因及设备迁移/交互继续待查；另一轮 Android12 正式包启动不替代本轮证据。E01～E03 原范围、E02 稳定性观察及整图/A02/I03/D06/A09整体/E阶段/平台边界保留，未改生产/正式测试/原证据，未提交、未推送'
for name,link in [
 ('开发计划.md','./docs/qa/E04/fix-review-20261016/report.md'),
 ('conductor/tracks.md','../docs/qa/E04/fix-review-20261016/report.md'),
 ('docs/agent-handoff.md','./qa/E04/fix-review-20261016/report.md')]:
    path=ROOT/name
    raw=path.read_bytes()
    backup=OUT/'status-before'/name
    if backup.exists():raise RuntimeError('不覆盖状态修改前副本')
    backup.parent.mkdir(parents=True,exist_ok=True);backup.write_bytes(raw)
    text=raw.decode('utf-8-sig').replace('\r\n','\n')
    if name=='开发计划.md':
        line='| E：照片视频、完整回看与备份 | 进行中（E01/E02/E03 原范围保留；E04 继续待修复） | E04 原封面返回探针 1/1、默认 408/408；新增进行中缓存跨刷新竞态 0/2，缺失/恢复状态首次刷新过期 | [E04 第二轮独立复审]('+link+') 未通过，P2-1 部分改善未关闭；Android15 启动/设备迁移/原生门禁待查，其他任务和平台边界保留 |'
        text,count=re.subn(r'^\| E：照片视频、完整回看与备份 \|.*$',lambda _:line,text,flags=re.M)
        assert count==1
        def e04(match):
            cells=match.group().split('|')
            cells[-2]=' 继续待修复，第二轮独立复审未通过：原封面返回探针 1/1，但进行中缓存任务跨新投影复用旧文件状态，新增生产页缺失/恢复竞态 0/2；默认 408/408，旧边界 6/6，历史原样 11/2、适配 13/13。P2-1 部分改善未关闭；ADB 无设备，Android15 初始化超时与设备范围继续待查，见 [第二轮独立复审]('+link+') '
            return '|'.join(cells)
        text,count=re.subn(r'^\| E04 \|.*$',e04,text,flags=re.M);assert count==1
    elif name=='conductor/tracks.md':
        line='| E：媒体、完整回看与备份 | 进行中（E01/E02/E03 原范围保留；E04 继续待修复） | [E04 第二轮独立复审]('+link+') 未通过：原封面返回 1/1、默认 408/408，但新增生产历史页进行中缓存跨刷新竞态 0/2，P2-1 部分改善未关闭；旧边界 6/6，历史原样 11/2、适配 13/13。Android15 原启动根因/设备迁移仍待查，本轮无设备，其他任务和平台范围保留 |'
        text,count=re.subn(r'^\| E：媒体、完整回看与备份 \|.*$',lambda _:line,text,flags=re.M);assert count==1
    text='> 最新 E04 第二轮独立复审（2026-10-16）：'+summary+'。见 [独立报告]('+link+')\n\n'+text
    if b'\r\n' in raw:text=text.replace('\n','\r\n')
    output=text.encode('utf-8')
    if raw.startswith(b'\xef\xbb\xbf'):output=b'\xef\xbb\xbf'+output
    path.write_bytes(output)
    print(name)
