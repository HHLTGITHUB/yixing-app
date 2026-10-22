# 恢复目录独占创建的开源与依赖评估

本轮检索官方 [dart-lang/native 的 ffi](https://github.com/dart-lang/native/tree/main/pkgs/ffi)、[pub.dev 2.2.0](https://pub.dev/packages/ffi/versions/2.2.0)及 [Windows CreateDirectory 官方说明](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-createdirectory)。GitHub 目录抓取失败、POSIX 官方规范页抓取 403，如实保留检索限制；pub 官方版本 API、本机完整包源码/元数据及许可证可读。未复制公开仓库代码，目录包装和校验由本项目实现。

选择 ffi **2.2.0**，官方 dart.dev 发布者，2026-02-11 发布；仓库为 Dart 官方维护的 native 工作区。用途只限 UTF-8/UTF-16 分配与释放，配合 Dart 原生 FFI 调用系统 mkdir。它无运行时依赖，SDK 要求 >=3.7.0 <4.0.0，本机 Dart 3.12.2 可满足。完整元数据和精确版本 OSV 查询见 [dependency-audit.json](./dependency-audit.json)。OSV 返回空对象，仅表示此查询没有已知条目，不代表所有漏洞已排除。

许可证为 BSD-3-Clause，保留原作者、条款和免责声明；Dart 包许可继续由既有 Flutter 开源许可页收集。LICENSE SHA-256 为 `0371d1da6a57fb791db29d29b95333429205f51f3cb2eb3a0c12d91838a38744`。锁定发布包 SHA-256 为 `6d7fd89431262d8f3125e81b50d3847a091d846eafcd4fdb88dd06f36d705a45`，与 pub API、现有 lock 相同。

原生能力匹配：Windows CreateDirectoryW 对已存在目录返回失败；POSIX mkdir 同样只创建不存在的目录。现有 Dart Directory.create 幂等语义不适用于认领目标；新增文件选择器、归档或数据库库均不能修复此边界，因此不引入它们。Windows kernel32.dll、Android libc.so / 其他 POSIX 进程符号为系统实现，无网络请求和新权限。FFI 风险集中于签名、字符编码、内存释放、平台符号及目录竞态；字符串分配使用官方包并 finally 释放，Windows 同步实测，Android debug 编译，Android 实机/iOS 调用尚未验证。

此包已在原锁文件中作为传递依赖存在，本轮只提高为固定直接依赖；除 dependency 字段外包版本、包哈希及依赖树不变。无 schema 迁移、SDK 或 Maven 升级，不对其他平台作通过结论。
