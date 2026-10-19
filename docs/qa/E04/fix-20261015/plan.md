# E04 封面返回修复方案

日期：2026-10-15。依据主 Agent 独立复审确认的 P2，E04 当前为待修复；本轮完成后只记待验收，交主 Agent 独立复审

## 范围与原因

`TripHistoryRepository` 每次 SQL 读取生成新的不可变 `TripHistoryItem`，历史返回/下拉刷新、首页刷新与旅记概览刷新均已取得新投影。`JourneyCover` 未把这个刷新边界传给 `PhotoThumbnail`，所以同一 ID/path/cache 的组件保留上一次 `originalMissing`，即便已有缓存请求确认原图缺失

最小修复只改 `journey_cover.dart`：以查询投影身份作为子组件的 `ObjectKey`。同一投影的普通重建与追加分页保留缩略图；新投影重新登记 E02 的可释放显示需求，复用派生缓存并重查原图状态。原图缺失且缓存有效时继续显示并提示；原图恢复时移除缺失提示；无有效缓存或读取失败时使用既有安全回退。封面关联仍由数据库稳定 ID 决定，不因文件状态自动清除或换图

不改 E02 缓存、媒体生命周期、播放器、SQL/共享契约、数据库版本和原生门禁，不新增依赖。E04 原复用方案与许可证评估继续见 `docs/open-source.md`，本轮使用 Flutter 自带 `ObjectKey`，其对象身份比较语义以本机 Flutter framework 源码核对

## 官方复用补充核对

2026-10-15 复查 [Flutter ObjectKey 官方 API](https://api.flutter.dev/flutter/widgets/ObjectKey-class.html) 与 [Flutter 3.44.9 GitHub 许可证](https://github.com/flutter/flutter/blob/3.44.9/LICENSE)，并核对本机 `packages/flutter/lib/src/widgets/framework.dart:89`。`ObjectKey` 按 `identical` 比较对象身份，与不可变查询投影的刷新边界适配；属于当前已使用的官方 Flutter framework，不添加库、传递依赖或版本变更。维护情况以当前本机 3.44.9 与官方版本源码可用为限，不根据 star 推断质量。许可证为 BSD-3-Clause，沿用已有 Flutter 版权/许可分发方式，本轮未复制或改写上游源码

该键只影响本地 Widget 复用，没有网络、定位、文件写入、反序列化或新增权限；文件读取仍经过 E02 的既有大小/像素限制、有界解码和需求释放。基本安全评估未发现本次新增攻击入口，不作整个依赖树无漏洞的保证

## 验证与保全

- 修改前保存当前完整客户端源码、正式测试、规划/契约/交接、工作 APK 与历史证据哈希到独立 `.runtime/e04-fix-20261015/baseline`，不覆盖旧交付与复审目录
- 原样复跑主 Agent 封面返回探针，保存修复前失败与修复后结果；新增正式回归验证有效缓存、原图恢复、无缓存/坏缓存回退、主动刷新与跨首页/历史/旅记、普通重建及分页不重复请求
- 运行定向 repository/Widget/E02 回归、默认 `scripts/app.ps1 -Action check`、原 E03 4/5 项及历史原样/纵向适配探针，保留全部失败
- 两种要求视口使用实际 Flutter 引擎保存缺失/恢复/回退截图，构建并固定新正式/隔离 APK。设备若可用，仅操作明确隔离包，先保存可恢复数据并核对实际安装包哈希
- 更新计划、tracks 与交接，仅记 E04 待验收。Android 历史初始化超时根因未定，不能以另外的正式包首页启动或本轮 Widget 测试关闭；其他任务和平台边界保留
