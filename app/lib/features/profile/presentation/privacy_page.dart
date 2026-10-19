import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({
    this.imageImportAvailable = false,
    this.videoImportAvailable = false,
    super.key,
  });

  final bool imageImportAvailable;
  final bool videoImportAvailable;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('数据与隐私'),
      leading: BackButton(
        onPressed: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/me');
          }
        },
      ),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(AppTheme.spacing),
        children: [
          const Text(
            '这页说明当前版本的数据处理情况，不代表已经完成正式隐私政策审查。',
            style: TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 20),
          // 同语义说明块采用一致层级，保留原数据范围而不扩展业务
          _section(
            context,
            '记录留在本机',
            '旅程、地点、备忘录、评价和明确开启后的轨迹保存在本机。当前没有 APP 登录、云同步或云备份，更换设备不会自动带走这些记录。',
          ),
          _section(
            context,
            '记录与存储',
            '卸载应用、清除应用数据等操作可能导致记录丢失。导出与恢复尚未开放。本机记录页可查看统计，并前往旅程列表管理已结束旅程；逻辑删除不等于清空全部数据或释放磁盘空间。${videoImportAvailable
                ? '导入的照片和视频保存在应用目录，删除地点或旅程暂不会自动释放媒体占用的空间。'
                : imageImportAvailable
                ? '导入的照片保存在应用目录，删除地点或旅程暂不会自动释放照片占用的空间。'
                : ''}',
          ),
          _section(
            context,
            '地图与持续记录',
            'Android 地图页在你同意高德服务且授予系统定位权限后显示当前位置。地图需要联网，高德 SDK 会按其隐私政策处理地图和定位所需的数据；单独查看地图不会保存轨迹。只有在旅程详情明确开始记录后才启用采集，暂停或结束旅程可停止。锁屏、省电和系统限制可能中断采集，请在旅程详情查看记录状态。当前没有上传照片或视频，${videoImportAvailable
                ? '照片和视频只在你主动选择后导入本机，没有拍摄能力。系统选择器授予的单次访问不等于整个相册权限。'
                : imageImportAvailable
                ? '照片只在你主动选择后导入本机，没有拍摄能力。系统选择器授予的单次访问不等于整个相册权限。'
                : '也没有照片选择和拍摄能力。'}',
          ),
          _section(
            context,
            '如何撤回',
            '业务说明可在授权说明页撤回，仅影响本次应用运行的说明选择，不撤销 OS 权限、不停止采集、不删除记录。系统权限在设备设置中修改；高德服务同意在原地图页查看或撤回，进入前会明确提示其可能联网与申请定位。',
          ),
          FilledButton(
            onPressed: () => context.push('/authorization'),
            child: const Text('查看授权说明与撤回入口'),
          ),
        ],
      ),
    ),
  );

  /// 隐私段落共用标题和正文层级，长文字自然换行
  Widget _section(BuildContext context, String title, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Text(body),
          ],
        ),
      ),
    ),
  );
}
