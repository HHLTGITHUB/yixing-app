# 开源来源与采用记录

| 项目 | 用法 | 许可证及状态 |
| --- | --- | --- |
| [RuoYi-Vue](https://github.com/yangzongzhuan/RuoYi-Vue) | 导入 springboot3 分支作为 server，3.9.2 / Spring Boot 3.5.16 | MIT，原许可证位于 server/LICENSE |
| [RuoYi-Vue3](https://github.com/yangzongzhuan/RuoYi-Vue3) | 导入 master 作为 admin，3.9.2 | MIT，原许可证位于 admin/LICENSE |
| [Flutter](https://github.com/flutter/flutter) | 官方 SDK、平台工程生成 | BSD-3-Clause，客户端依赖许可可在关于页查看 |
| [Flutter packages](https://github.com/flutter/packages) | go_router 18.0.1；material_ui 1.2.0；cupertino_ui 1.0.1 | BSD-3-Clause，UI 包为 Flutter 3.44.9 临时兼容约束 |
| [sqflite](https://github.com/tekartik/sqflite) | 本地 SQLite 与桌面测试 | BSD-2-Clause |
| [Maven Wrapper](https://github.com/apache/maven-wrapper) | 固定 Maven 构建工具 | Apache-2.0，脚本保留上游声明 |

若依来源与下载包 SHA256 保存在 [upstream-lock.json](./upstream-lock.json)。上游代码保留，项目自己的新增业务不自动声明为 MIT；项目整体对外发布许可仍由用户决定

## 已评估但本轮未采用

- [WorldTrace](https://github.com/Katania91/world-trace-travel-journal)：公开代码使用受限协作许可，不能直接用于本项目再发布
- [flutter_background_geolocation](https://github.com/transistorsoft/flutter_background_geolocation)：Android release 需要商业授权，本轮不作为依赖
- [Traccar Client SDK](https://github.com/traccar/traccar-client-sdk)：Apache-2.0，可作为 B 阶段定位验证候选，尚未验证其协议、本地记录与本项目的适配

新增 SDK 时检查实际版本、原生依赖、许可和数据采集行为；公开仓库和免费调试能力不能直接推导为可免费商业发布
