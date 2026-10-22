"""只更新三份状态的顶部和 E/E06 行，旧正文原字节保留，规划快照仅保存在 .runtime"""
from pathlib import Path

root=Path('D:/yixing-app')
summary='> E06 实现交付（2026-10-19）：**E06 待验收，待主 Agent 独立复审**。正式“本机记录”接入已结束旅程范围选择、照片/视频原件选择与未加密备份说明；版本化非压缩容器、大小/SHA-256 校验、真实隔离 v7 恢复及原 repository 回读已实现。最终默认 468/468、E06 30/30，E05 22/22 与七项独立边界 7/7，E03 4/4、5/5，E04 1/1、2/2、6/6、3/3；历史原样 11/2（U1 选择器）与适配 13/13 分列。双视口实际页面 18 张、20 项检查通过；Android debug 构建与产物详情见本轮 QA，ADB 无设备，真机/iOS及 Android15 根因/迁移/门禁/交互未验。E01～E05 原关闭范围和 E02 稳定性观察保留，不关闭 E07、整图/A02/I03/D06/A09整体/E阶段/双端范围；未提交、未推送。见 [E06 自检]({link})'
for name,link in [('开发计划.md','./docs/qa/E06-checks.md'),('conductor/tracks.md','../docs/qa/E06-checks.md'),('docs/agent-handoff.md','./qa/E06-checks.md')]:
    path=root/name
    data=path.read_bytes()
    if not data.startswith('> E06 实现交付'.encode()):data=(summary.format(link=link)+'\n\n').encode()+data
    lines=data.splitlines(keepends=True)
    for i,line in enumerate(lines):
        text=line.decode('utf-8')
        ending='\r\n' if text.endswith('\r\n') else '\n'
        if text.startswith('| E06 |'):
            lines[i]=('| E06 | 实现本地备份导出并验证恢复 | E05、C02 | 备份含必要元数据和选定媒体，可在隔离测试数据中恢复；说明容量与保存范围 | **E06 待验收，待主 Agent 独立复审**；默认 468/468、定向 30/30、双视口 18 张/20 项，Android debug 与隔离重启结果见 [E06 自检](./docs/qa/E06-checks.md)，平台待验边界保留 |'+ending).encode()
        elif text.startswith('| E：照片视频、完整回看与备份 |'):
            lines[i]=('| E：照片视频、完整回看与备份 | 进行中（E06 待验收，待主 Agent 独立复审；E01～E05 原关闭范围保留） | E06 真实导出/校验/隔离恢复，默认 468/468、定向 30/30、双视口 18 张/20 项；E07 待开始 | [E06 自检](./docs/qa/E06-checks.md)；Android debug 构建与真机分列，iOS 保存未接入，Android15 等平台待查和 E02 稳定性观察保留 |'+ending).encode()
        elif text.startswith('| E：媒体、完整回看与备份 |'):
            lines[i]=('| E：媒体、完整回看与备份 | 进行中（E06 待验收，待主 Agent 独立复审；E01～E05 原关闭范围保留） | [E06 自检](../docs/qa/E06-checks.md)：正式入口导出、版本/哈希校验、真实隔离恢复及 repository 回读；默认 468/468、定向 30/30，E05 22/22+7/7，双视口 18 张/20 项。历史原样 11/2 与适配 13/13 分列；无设备，Android15 根因/迁移/门禁/交互、iOS保存与真机范围待验，不关闭 E07/整阶段及 E02 稳定性观察 |'+ending).encode()
    path.write_bytes(b''.join(lines))
print('三份状态同步为 E06 待验收，待主 Agent 独立复审')
