# E05 开源复用与基本安全评估

2026-10-17 检索 GitHub 与官方 API。采用既有能力，无新增依赖、无版本升级、无提取第三方源码。

| 方案 | 固定版本与来源 | 许可 | 评估与采用原因 |
| --- | --- | --- | --- |
| Dart dart:io | 当前 SDK 3.12.2；https://github.com/dart-lang/sdk；https://api.dart.dev/dart-io/File/delete.html | BSD-3-Clause，保留 SDK 原许可 | 官方活跃维护，原生单文件删除与路径解析足够，不需要第三方删除框架。明确非递归，存在检查不等于授权，处理 I/O 与链接 |
| path | 既有锁定 1.9.1；https://pub.dev/packages/path/versions/1.9.1；https://github.com/dart-lang/core/tree/main/pkgs/path | BSD-3-Clause，保留包 LICENSE | 官方跨平台路径处理库，已在当前应用使用；复用 isAbsolute/normalize/dirname/join，不能只依赖字符串前缀判断范围 |
| path_provider | 既有锁定 2.1.5；https://pub.dev/packages/path_provider/versions/2.1.5/license；https://github.com/flutter/packages/tree/main/packages/path_provider | BSD-3-Clause，保留包 LICENSE | Flutter 官方维护、多平台目录定位、现有媒体导入已使用。仅申请应用目录，不枚举相册、不增加权限或后台服务 |
| 现有 E01～E04 媒体与 SQLite 能力 | 当前完整工作区及 pubspec.lock | 沿用已有来源及许可 | 有逻辑删除、稳定 ID、导入日志、恢复补偿、派生路径、播放释放；局部接入比新任务框架更匹配 |

维护与社区：官方仓库仍有近期源码/CHANGELOG 更新；path_provider 为 Flutter 官方平台插件，现有工程已使用，不以 star 数决定采用。此次 path 1.9.1 的 license 子页检索返回错误，许可继续以已安装包 LICENSE 核对，不虚构该网页读取成功。

兼容：使用当前锁文件中的版本和已有 SDK，锁文件及依赖树不修改；Windows 默认静态/测试与 Android debug 构建分别验证。平台目录、文件占用和生命周期仍须设备验收。

基本安全：公开 advisory 检索未定位到针对上述两个固定包版本的新公告；这不是无漏洞证明。检索发现 Dart Pub 历史解压路径遍历公告 https://github.com/dart-lang/sdk/security/advisories/GHSA-q739-79rh-vmvp ，本轮不实现解压、外部代码执行或自动更新。当前 Dart 为 3.12.2，保留 SDK/包原许可证，不进行完整供应链安全审计。新增清理不联网、不反序列化外来对象、不执行外部命令；本地游标 JSON 只控制分批位置，不给予清理授权。媒体路径来自数据库也必须重新核对，禁止递归删除。
