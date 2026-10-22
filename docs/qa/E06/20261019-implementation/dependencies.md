# 开源复用与依赖评估

2026-10-19 检索 GitHub、官方文档和本机锁定包，不复制公开仓库代码。

| 方案 | 匹配、维护与许可 | 采用决定 |
| --- | --- | --- |
| [Dart crypto 3.0.7](https://pub.dev/packages/crypto/versions/3.0.7) / [dart-lang/core](https://github.com/dart-lang/core/tree/main/pkgs/crypto) | 官方 dart.dev 发布者，仍在 core 仓库维护；旧 dart-archive 已迁移，不使用归档源码；广泛使用与官方来源共同作为可信依据。BSD-3-Clause，保留包内 LICENSE，由 Flutter 关于页收集；SDK ^3.4.0，兼容本机 Dart 3.12.2 | 原锁文件已含此版本，仅从 transitive 提升为 direct main，SHA-256 包校验值不变，无新解析包或版本升级；流式 SHA-256 校验，不自写哈希算法 |
| [Flutter file_selector](https://github.com/flutter/packages/tree/main/packages/file_selector) | Flutter 官方 BSD-3-Clause，各平台持续发布；文件读取与桌面保存匹配，但官方功能表中 Android/iOS save location 未实现，不能当移动端完整保存方案 | 不新增该依赖；现有 image_picker 的传递依赖保留 |
| [Android Storage Access Framework](https://developer.android.com/training/data-storage/shared/documents-files) | 官方 ACTION_CREATE_DOCUMENT 支持 API 19+，工程 minSdk 24；系统避免覆盖同名文档，不需广泛存储权限；ContentResolver 流式 IO | 新写最小 Kotlin 桥接，后台复制与重读 SHA-256 校验，未复制示例源码，无新 Maven 依赖 |
| Dart IO / SQLite / path_provider | 已有 SDK / sqflite 2.4.4 / path_provider 2.1.5 与固定平台包；复用 v7 schema、读事务、平台目录 | 不引入通用归档/压缩依赖；非压缩顺序格式减少解包攻击面，不变更原生最低版本 |

crypto 3.0.7 运行依赖 typed_data 1.4.0 → collection 1.19.1，均为既有锁定 Dart 官方包。已读取本机实际 pubspec 和完整许可证；所有版本和包来源继续由 app/pubspec.lock 固定。对三包执行 OSV Pub 精确版本查询，均返回空对象，原响应见 [dependency-audit.json](./dependency-audit.json)、脚本 [dependency_audit.py](./dependency_audit.py)。这只是已收录漏洞的定向核对，不是未知漏洞已排除或完整供应链认证。

安全审查关注点：不调用网络上传；只允许系统保存本机生成包；恢复拒绝路径/链接/重复条目且不接受现有库；文件名由自身 UUID 生成，文件权限沿用应用目录；输入没有可执行反序列化，JSON 的字节、记录、文件及总量有界。SHA-256 不等于加密、签名或恶意改包认证。Android 目标 ContentProvider 若不能重读就按保存失败处理，不显示成功。

本次使用本机 Flutter 3.44.9 / Dart 3.12.2，官方已公布的 [Pub 解包路径穿越问题](https://github.com/dart-lang/sdk/security/advisories/GHSA-q739-79rh-vmvp)修复线为 Dart 3.11.0 / Flutter 3.41.0，本机版本在其后；这不替代本功能输入边界测试。没有将新 SDK 主干、star 数或文档示例存在当作构建/设备验证。
