"""只更新本轮 E04 当前状态，保留复审失败与 Android 启动排查的历史记录"""
from pathlib import Path
import json
import sys
sys.dont_write_bytecode = True
from run import ROOT, OUT

for name in ['default-check-second', 'cover-after', 'cover-regressions', 'latest', 'first', 'adapted', 'independent', 'windows-preview', 'formal-apk', 'isolated-apk']:
    if (OUT / f'{name}.exit.txt').read_text(encoding='utf-8').strip() != '0':
        raise RuntimeError(f'自检尚未完成：{name}')
if not (OUT / 'apks.json').is_file():
    raise RuntimeError('尚未固定 APK')

def update(name, link, table_prefix=None):
    path = ROOT / name
    text = path.read_text(encoding='utf-8')
    entry = f'> 最新 E04 封面返回修复交付（2026-10-15）：**E04 待验收，待主 Agent 独立复审**。确认 P2 已完成修复自检：新查询投影重新核对封面文件状态，普通重建/追加分页保留需求；原图缺失提示、恢复、无有效缓存回退覆盖首页/历史/旅记。原样封面探针修复前 0/1、修复后 1/1；新增 7/7，默认 408/408，E03 原 4/4、5/5，历史原样 11 通过/2 选择器失败、适配 13/13，新增边界原样 6/6。24 张双视口实际 Flutter 截图、正式/隔离 debug APK 已固定；ADB 无设备，本轮新包未安装，历史初始化超时根因与设备迁移/交互继续待查。首次定向组 48/1（新增测试返回选择器）、首次默认静态提示失败均保留；E02 稳定性观察与全部既有任务/平台边界不扩大。见 [修复自检]({link})，未提交、未推送\n\n'
    if entry in text:
        raise RuntimeError('本轮状态已写入，不重复追加')
    lines = (entry + text).splitlines()
    for index, line in enumerate(lines):
        if name == '开发计划.md' and line.startswith('| E：照片视频、完整回看与备份 |'):
            lines[index] = f'| E：照片视频、完整回看与备份 | 进行中（E01/E02/E03 原本地范围保留；E04 待验收） | E04 确认 P2 已完成修复自检，默认 408/408、新增 7/7、原样封面 1/1、新边界 6/6；历史原样 11/2 与适配 13/13 分列 | [E04 修复自检]({link})，待主 Agent 独立复审；Android 历史初始化超时根因未定，本轮无设备、新包未安装；真机/iOS、后续任务及整阶段不关闭 |'
        elif name == '开发计划.md' and line.startswith('| E04 |'):
            fields = line.split(' | ')
            fields[-1] = f'待验收，待主 Agent 独立复审。封面返回/刷新原图缺失、恢复与无缓存回退完成修复自检；原探针 1/1、新增 7/7、默认 408/408，双视口 24 张与新双 APK 固定。原复审失败及本轮失败均保留；Android 初始化超时未关闭，本轮无设备，新包未安装，见 [修复自检]({link}) |'
            lines[index] = ' | '.join(fields)
        elif name == 'conductor/tracks.md' and line.startswith('| E：媒体、完整回看与备份 |'):
            lines[index] = f'| E：媒体、完整回看与备份 | 进行中（E01/E02/E03 原本地范围保留；E04 待验收） | [E04 修复自检]({link})：封面返回文件状态修复自检，默认 408/408、新增 7/7、原封面探针 1/1、边界原样 6/6，历史原样 11/2、适配 13/13 分列。24 张双视口截图与双 APK 固定；Android 历史初始化超时根因未定、本轮无设备，新包未安装，E02 稳定性观察及整图/A02/I03/D06/E阶段/平台边界保留，待主 Agent 独立复审 |'
    path.write_text('\n'.join(lines) + '\n', encoding='utf-8')

update('开发计划.md', './docs/qa/E04-fix-checks.md')
update('conductor/tracks.md', '../docs/qa/E04-fix-checks.md')
update('docs/agent-handoff.md', './qa/E04-fix-checks.md')
print('已同步计划顶部、阶段总览、E04 编号行、tracks 与交接，保留原独立复审及 Android 记录')
