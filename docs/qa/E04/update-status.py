"""只更新 E04 交付状态和必要共享说明，原历史正文与其他任务结论保留"""
from pathlib import Path
import sys

sys.stdout.reconfigure(encoding='utf-8')
root = Path('D:/yixing-app')
date = '2026-10-14'

def rows(path, prefix, status):
    content = path.read_text(encoding='utf-8')
    found = 0
    result = []
    for line in content.splitlines():
        if line.startswith(prefix):
            cells = line.split('|')
            cells[-2] = f' {status} '
            line = '|'.join(cells)
            found += 1
        result.append(line)
    if found != 1:
        raise RuntimeError(f'目标状态行不唯一：{prefix}')
    path.write_text('\n'.join(result) + '\n', encoding='utf-8')

plan = root / '开发计划.md'
rows(plan, '| E04 |', '待验收，待主 Agent 独立复审：完整 SQL 历史/稳定分页、手动城市与旅程时区组合筛选、真实照片封面及 v6/v7 增量已实现；默认首次 395/6，复跑默认 401/401；最新探针 4/4、首轮 5/5，原样历史 11/2（U1 选择器失败）、适配 13/13；52 张 Windows 页面与正式/隔离 APK。新隔离包已安装并核对哈希，但启动未取得前台页面，真机/iOS 等待验，见 [E04 自检](./docs/qa/E04-checks.md)')
text = plan.read_text(encoding='utf-8')
old = next(line for line in text.splitlines() if line.startswith('| E：'))
new = '| E：照片视频、完整回看与备份 | 进行中（E01/E02/E03 本地范围已完成；E04 待验收） | E04 历史、搜索组合筛选、真实封面与 v6/v7 已实现；Windows 默认 401/401、52 张页面，双 debug APK；E01/E02/E03 原独立复审通过范围保留 | [E04 自检](./docs/qa/E04-checks.md) 待主 Agent 独立复审；新隔离包安装成功但启动未通过/待查，原样历史 11/2 与适配 13/13 分列；真机/iOS、E05～E07、整图/整阶段未关闭，E02 稳定性观察保留 |'
text = text.replace(old, new)
header = f'> 最新 E04 实现交付（{date}）：**E04 待验收，待主 Agent 独立复审**。完整历史 SQL/稳定分页、主 Agent 确认的手动城市与各旅程时区筛选、真实照片封面及 v6/v7 增量已实现。默认首次 395/6，原 E01 不改，相关组 40/40、再次默认 401/401；最新 4/4、首轮 5/5、原样历史 11/2（U1 选择器）、适配 13/13。52 张 Windows 实际页面，正式/隔离 debug APK 已固定；新隔离包安装哈希一致，但启动未取得有效前台页面，原因待查，不能计设备通过。E01～E03 原范围、E02 稳定性观察及整图/A02/I03/D06/平台边界保留，见 [E04 自检](./docs/qa/E04-checks.md)。未提交、未推送\n\n以下保留历次交付与复审，当前状态以顶部最新交付及对应独立复审为准\n\n'
if text.startswith('> 最新 E04'):
    raise RuntimeError('已有 E04 顶部记录，不重复追加')
plan.write_text(header + text, encoding='utf-8')

tracks = root / 'conductor/tracks.md'
text = tracks.read_text(encoding='utf-8')
old = next(line for line in text.splitlines() if line.startswith('| E：'))
new = '| E：媒体、完整回看与备份 | 进行中（E01/E02/E03 本地范围已完成；E04 待验收） | [E04 自检](../docs/qa/E04-checks.md)：完整历史 SQL、手动城市与旅程时区筛选、真实封面，v6/v7 增量；默认首次 395/6、再次 401/401，原样最新 4/4、首轮 5/5、历史 11/2（U1 选择器），适配 13/13，52 张 Windows 实际图，双 debug APK。新隔离包已安装但启动未通过/待查；E01～E03 原独立复审、真机/iOS/整图/A02/I03/D06 及 E02 稳定性观察保留 |'
text = text.replace(old, new)
header = f'> 最新 E04 实现交付（{date}）：**E04 待验收，待主 Agent 独立复审**。默认再次 401/401；首轮 395/6 及历史稳定性观察保留，原样探针 4/4、5/5、11/2（U1 选择器），适配 13/13。52 张 Windows 页面、双 debug APK，手动城市经主 Agent 局部确认，v6/v7 增量不回填旧数据。新隔离包安装与哈希核对成功，启动未取得前台页面，设备功能不计通过；其他任务与平台范围不关闭。见 [E04 自检](../docs/qa/E04-checks.md)，未提交、未推送\n\n'
if text.startswith('> 最新 E04'):
    raise RuntimeError('已有 E04 摘要，不重复追加')
tracks.write_text(header + text, encoding='utf-8')

handoff = root / 'docs/agent-handoff.md'
handoff.write_text(f'> E04 最新交付（{date}）：**待验收，待主 Agent 独立复审**。完整历史/稳定分页、名称/手动城市/地点搜索、旅程时区与城市组合筛选、照片封面和跨页刷新已实现，schema v6/v7 增量及原生门禁 v4～v7。城市局部契约已获主 Agent 确认，不关闭 A09 整体。默认再次 401/401，首轮 395/6 与 E01/E02 稳定性观察保留；原样探针最新 4/4、首轮 5/5、历史 11/2（U1 选择器），仅收紧纵向定位后 13/13。52 张 Windows 实际页面和双 debug APK已固定；新隔离 APK 安装哈希匹配，但三次启动未取得前台页面，根因待查，不能计设备功能通过。优先复审启动失败、迁移/时区边界、异步竞争、封面失效/需求释放与旧测试适配。完整证据见 [E04 自检](./qa/E04-checks.md)。E01～E03 原通过范围及所有平台边界保留，不关闭整图/A02/I03/D06/E 阶段。未提交、未推送\n\n' + handoff.read_text(encoding='utf-8'), encoding='utf-8')

architecture = root / '技术架构路线图.md'
text = architecture.read_text(encoding='utf-8')
old = next(line for line in text.splitlines() if line.startswith('以上为概念结构。实际字段'))
new = '以上为概念结构。实际字段以现有 SQLite、领域对象和 [数据契约](./docs/contracts/app-api-v1.md) 为准；C01/C02 的 v3 验收保留，I02 轨迹基础为 v4，E03 v5 媒体、E04 v6 封面/v7 手动城市均为增量，不能为还原图片重建数据。E04 手动单城市标签已获主 Agent 局部确认，未回填旧数据；地点级行政区、自动识别、评分/标签等仍未具备，不把概念表或本地自检当独立验收'
text = text.replace(old, new)
old = next(line for line in text.splitlines() if line.startswith('| 地区/城市/地点 |'))
new = '| 地区/城市/地点 | E04 使用用户手动保存的旅程级城市标签；定位与地点级行政区按 D04 后续接入 | 城市局部契约已确认、schema v7 增量，旧值保持 NULL，不猜标题/反查/自动定位；各旅程时区筛选与卡片一致；U1 页头无来源时仍为“位置未获取”，A09 整体及 D04 不因此关闭 |'
architecture.write_text(text.replace(old, new), encoding='utf-8')

stack = root / 'conductor/tech-stack.md'
text = stack.read_text(encoding='utf-8').replace('实现自检中，保留既有范围', 'E04 待独立复审，Android 隔离启动待查，保留既有范围')
stack.write_text(text, encoding='utf-8')
print('已同步开发计划顶部/阶段总览/E04 行、tracks 摘要、必要交接与共享说明，验收未关闭')
