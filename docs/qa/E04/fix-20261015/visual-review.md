# E04 封面修复实际页面核对

日期：2026-10-15。Windows，Flutter 3.44.9 `flutter-tester` 实际引擎，正式 `YixingApp` 及生产路由；不模拟页面排版，不使用设计稿代替运行截图

- 视口：390×844 / 文字缩放 1.0；360×800 / 文字缩放 1.3；DPR 均为 1
- 字体：本机 Microsoft YaHei，以 Roboto 注册，只用于 Windows 截图，不复制或分发字体
- 数据：新建隔离 SQLite，2 段标记测试旅程、3 个标记地点、1 张 E01 自制图形照片，无真实用户照片、位置或轨迹
- 输出：`windows/` 24 张 PNG，每个视口 12 张；`windows/evidence.json` 记录页面、视口、封面 ID 和缺失提示/实际像素断言
- 场景：首页、历史、旅记各正常/返回原图缺失/返回原图恢复；历史返回原图及缓存均缺失、安全重试恢复、主动刷新原图缺失

运行退出码 0；证据 JSON 存在，24 项状态断言全部匹配，Flutter 错误 0。正常及恢复场景有实际封面像素，原图缺失且有效缓存存在时保留像素并显示提示；无有效缓存时没有旧封面像素，显示“照片文件缺失”和“重试”

人工查看原始 PNG 7 张：

- `history-return-missing-390-844-1.0.png`
- `home-return-missing-390-844-1.0.png`
- `journal-return-restored-390-844-1.0.png`
- `history-return-no-cache-390-844-1.0.png`
- `home-return-missing-360-800-1.3.png`
- `journal-return-missing-360-800-1.3.png`
- `history-return-no-cache-360-800-1.3.png`

提示与回退均可见，未发现 Flutter 溢出。首页 360 宽/1.3 的紧凑封面中“原图缺失”自然换为两行，文字仍完整可见；列表截图处于定位封面的滚动位置，顶部内容或底部卡片超出视口属于滚动范围。未为本次修复修改 E02 缩略图样式

这些是 Windows 真实引擎页面证据，不记作 Android 或 iOS 实测。原 E04 的 52 张全场景截图继续保留；本次只补充与确认 P2 匹配的返回/刷新/恢复场景，不扩张整图或平台验收结论
