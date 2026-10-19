# E04 过程失败与复跑索引

以下保留失败，不用最终通过覆盖原结果。测试/分析/页面完整原始日志都在本目录；工具级输出仅保留明确标注的摘录，不冒充完整日志

| 记录 | 实际结果与后续 |
| --- | --- |
| baseline-check.log | 开工默认 377/377，退出 0 |
| targeted-first.log | 36 通过/6 失败；新增 8 项 repository 全过。原 U1 的任意 Scrollable 定位不适用于新搜索框，部分按钮尚未滚入视口；E02 最终布局点击失败 |
| targeted-second.log | 74 通过/2 失败；剩余 U1 旧页头可见性/滚动假设，保留原数据与位置断言，补滚动及布局等待 |
| widget-first.log | 22 通过/2 失败；新增测试把成功 SQL 计数误算为含失败的总调用数，改为断言刷新真实重读两页；旧 U1 页头定位适配 |
| targeted-third.log | 48 通过/1 失败；U1 删除回退后的懒构建页头尚未滚入视口 |
| widget-second.log | 23 通过/2 失败；选择旅程模式页头过重使目标不在首屏，生产选择模式收起统计/筛选区，保留完整分页和搜索 |
| u1-final.log | 原 U1 17/17 通过 |
| v7-first.log | v7 首批 33/33 通过 |
| v7-targeted.log | 99 通过/1 个 E02 长时间线分页交互失败。新增封面/城市操作区收紧为并列布局后，e02-layout-rerun.log 原分页/滚动断言 1/1 通过；默认第二次亦通过 |
| default-check-first.log | **395 通过/6 失败，退出 1**：C07 仍断言最近 50 条的旧文案；E02 三项未等新视口最终布局就点击；未改动 E01 的事件切换异步保存计数与 pumpAndSettle 超时各一项 |
| default-failures-rerun.log | C07/E02/E01 相关组串行 **40/40**；E01 源码及测试未改。首轮资源竞争/异步调度根因未确定，原稳定性观察保留 |
| default-check-second.log | 默认命令单独运行 **401/401，退出 0**，不能覆盖前次失败或证明历史测试不稳定已解决 |
| original-probes.log、final/original-probes.log | 两轮均原样 **11 通过/2 失败**，失败均为 U1 的任意 Scrollable 匹配到搜索框和主列表两个节点，尚未执行其位置断言；原探针未改 |
| selector-adaptation/adapted-probes.log、final/adapted-probes.log | 仅收紧 U1 为纵向列表选择器，保留全部原故障注入和断言；两轮均 **13/13**。原样失败与适配通过分别报告 |
| windows-first.log | 截图脚本未识别 TextButton.icon 的内部子节点，3 张过程图后中止。flutter run 原始退出 0，但存在 E04_VISUAL_ERROR 且缺少 evidence.json，不能计作通过 |
| windows-second、windows-third | 34 张旧口径过程图保留；第二轮部分图片尚在过渡帧，第三轮增加稳定帧与实际像素校验后通过。均早于城市与最终时区契约，不作为当前最终集合 |
| windows-v7-first | 50 张有效 v7 场景图。最终交付另补组合结果卡片与完整失效封面可视位置，使用 windows-v7-delivery 集合 |
| windows-v7-delivery / windows-v7-evidence | 前一集合 52 张；随后仅更正截图夹具中当前月份旅程/最早旅程的事件时间，使事件位于旅程起止范围，最终 **windows-v7-evidence 52 张**，0 Flutter 错误、两组返回偏移一致。早期集合全部保留 |
| android/initial-exit-info.log、final-exit-info.log | 新隔离包三次启动均被记录为 **INITIALIZATION FAILURE / start timeout**；am start 的 ok/UNKNOWN 不作为前台页面通过，未定位根因。安装成功、包哈希一致与设备功能失败分别报告 |
| android/capture-retry.log | 前台包检查失败，脚本拒绝捕获其他应用，未生成可用于验收的 Android 页面截图；本轮只停止 E04 隔离包并留存前后数据备份，没有重启/清理共享模拟器 |
| delivery-audit.log | 首次审计退出 1：脚本未统一 Windows 分隔符，把预期重建的 `app\\build\\app\\outputs\\flutter-apk\\app-debug.apk` 误当历史 APK。仅修正路径规范化判断，保留首次 229 文件快照为 `.runtime/e04-delivery-20261014/source-initial-229` 与初始清单，再生成当前源码快照。应用代码/APK 未因此改动，最终核对另存 delivery-audit-final.log |

最初 capture-baseline.py 已写出 1745 项文件和历史 APK 清单，最后输出中文时终端 cp1252 抛出以下错误，工具退出 1；没有重跑或覆盖该基线，后续仅修正脚本 stdout 编码：

```text
UnicodeEncodeError: 'charmap' codec can't encode characters in position 0-2: character maps to <undefined>
```

早期一次格式化日志路径误用了 app/docs/qa/E04，Out-File 报路径不存在；随后使用正确的 ../docs 路径执行。一次格式化 place_timeline_page.dart 时遇到 Windows 映射文件占用（error code 1224），后续该文件格式化成功。以上为本聊天工具输出摘录，未据此宣称已验证。所有 apply_patch 校验失败都在写入前停止，没有将失败补丁视为已实施

默认检查与临时探针分开；默认第二次未与 Flutter 截图/构建并发。没有修改 E01 测试、放宽媒体异步断言、取消失败重试、把逻辑删除当物理清理，或改写 E03 已关闭的恢复/播放器规则
