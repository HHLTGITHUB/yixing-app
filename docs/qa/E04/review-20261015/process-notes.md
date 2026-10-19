# 本轮复审过程中的非产品失败

- `prepare.py` 首次已完成原字节副本、哈希和分组 JSON 写入，但最后中文 stdout 输出受本机 cp1252 编码影响退出 1。仅在复审脚本加入 stdout UTF-8 配置，没有改探针或业务断言。
- `run.py` 首次已完成 latest 原探针 4/4，Flutter 退出码 0 已写入 latest.exit.txt；输出中文日志尾部时遇到同一 stdout 编码问题，编排脚本退出 1，后续组尚未运行。修正编排 stdout 后从 first/original/adapted 继续，未覆盖 latest 原日志。
- 新 `independent_test.dart` 首轮为 5 通过/1 失败：保存释放用例故意阻塞缩略图 Future，却在点击前使用 pumpAndSettle 等待无限进度条，触发测试自身超时。原源码保存在 independent-initial.dart，原失败在 independent.log。修正为两次有限 pump，只等待候选查询；请求释放与禁止迟到写库断言未变，independent-fixed.log 为 6/6。
- 首次运行 cover_return_test.dart 前，format 命令在 app 工作目录使用了根目录相对路径，提示文件不存在且没有格式化文件；随后测试使用绝对路径正常执行并复现 0/1。原源码保存在 cover-return-initial.dart、失败日志为 cover-return.log。之后从根目录格式化复审探针，并加入完整重建页面对照，cover-return-control.log 仍为 0/1，失败断言确认为产品状态未刷新。
- 网络工具两次无法打开 Android 15 tag 的 AOSP ActivityManagerService 页面。本报告使用已成功读取的 Android 官方 ApplicationExitInfo 定义作有限解释，没有声称读到该设备精确构建的 framework 源码或定位底层根因。
- 最初文件枚举同时传入不存在的 app/tools 返回错误，其余列举结果可用；只读定位失误未影响生产源码。上述过程记录均与验收结果分列。
- 收尾审计首次在写出 audit-after.json 之前检查报告链接，将自身待生成输出误判为不存在，退出 1；原结果保存在 audit-after-initial.json。源码、固定产物和原证据比对没有错误。只修正复审脚本对自身输出的检查次序约定，再单独执行最终审计。
