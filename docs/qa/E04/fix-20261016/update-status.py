"""本轮完成后更新 E04 当前状态，保留此前两轮未通过结论"""
from pathlib import Path
import sys
sys.dont_write_bytecode = True
from run import ROOT, OUT

for name in ['default-check-second', 'targeted-final', 'cover', 'race', 'latest', 'first', 'adapted', 'independent', 'windows-preview', 'formal-apk', 'isolated-apk']:
    if (OUT / f'{name}.exit.txt').read_text(encoding='utf-8').strip() != '0':
        raise RuntimeError(f'对应自检尚未完成：{name}')
if not (OUT / 'apks.json').exists():
    raise RuntimeError('尚未固定双 APK')

for name, link in [('开发计划.md', './docs/qa/E04-refresh-fix-checks.md'), ('conductor/tracks.md', '../docs/qa/E04-refresh-fix-checks.md'), ('docs/agent-handoff.md', './qa/E04-refresh-fix-checks.md')]:
    path = ROOT / name
    original = path.read_text(encoding='utf-8')
    entry = f'> 最新 E04 进行中缓存刷新修复交付（2026-10-16）：**E04 待验收，待主 Agent 独立复审**。针对第二轮残留 P2 增加封面明确重校验：借用旧任务时串行读取刷新后的文件状态，新建/普通请求不重复校验；等待、排队与运行中释放继续绑定需求。原生产页双向探针 0/2→2/2，上轮原样 1/1，新增 8 项、定向 58/58、默认 416/416；E03 4/4、5/5，历史原样 11/2（U1 选择器）、适配 13/13，边界 6/6。32 张双视口实际截图及新双 debug APK 固定；首次默认静态失败与历次失败保留。本轮 ADB 无设备、新包未安装，Android15 初始化超时根因、设备迁移/原生门禁及其他平台边界未关闭。保全新增后端等现有未提交成果，未提交、未推送，见 [本轮自检]({link})\n\n'
    if entry in original:
        raise RuntimeError('状态已写入，不重复追加')
    lines = (entry + original).splitlines()
    for index, line in enumerate(lines):
        if line.startswith('| E：照片视频、完整回看与备份 |'):
            lines[index] = f'| E：照片视频、完整回看与备份 | 进行中（E01/E02/E03 原本地范围保留；E04 待验收） | E04 进行中缓存刷新竞态完成修复自检，原双向 2/2、上轮 1/1、新增 8 项、定向 58/58、默认 416/416，边界 6/6；原样历史 11/2、适配 13/13 分列 | [本轮自检]({link})，待主 Agent 独立复审；32 张截图和双 APK 固定，新包未安装。Android15 初始化超时根因与设备迁移/门禁/交互待查，平台及整阶段不关闭 |'
        elif line.startswith('| E04 |'):
            parts = line.split(' | ')
            parts[-1] = f'待验收，待主 Agent 独立复审。第二轮残留 P2 增加进行中任务后的明确重校验；原双向 0/2→2/2、上轮 1/1、新增 8 项、定向 58/58、默认 416/416。32 张双视口截图及新双 APK 固定；旧失败与 E02 稳定性观察保留。ADB 无设备，新包未安装，Android15 初始化超时及平台边界未关闭，见 [本轮自检]({link}) |'
            lines[index] = ' | '.join(parts)
        elif line.startswith('| E：媒体、完整回看与备份 |'):
            lines[index] = f'| E：媒体、完整回看与备份 | 进行中（E01/E02/E03 原本地范围保留；E04 待验收） | [E04 进行中刷新修复自检]({link})：旧任务结束后校验新文件状态，原双向 2/2、上轮 1/1、新增 8 项、定向 58/58、默认 416/416；原样历史 11/2、适配 13/13、边界 6/6。32 张实际页面及双 APK 固定，新包未安装、ADB 无设备，Android15 初始化超时及设备门禁/迁移待查；E02 稳定性观察、其他任务及平台范围保留，待主 Agent 独立复审 |'
    path.write_text('\n'.join(lines) + '\n', encoding='utf-8')
print('已同步顶部、阶段总览、E04 编号行、tracks 和交接，仅记待独立复审')
