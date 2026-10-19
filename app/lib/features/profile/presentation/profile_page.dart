import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import 'authorization_state.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({required this.authorization, super.key});

  final AuthorizationSession authorization;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('我的')),
    body: SafeArea(
      child: ListView(
        key: const PageStorageKey('profile-body'),
        padding: const EdgeInsets.all(AppTheme.spacing),
        children: [
          Text(
            '把回忆留给自己',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          const Text(
            '现在的忆行，记录保存在本机。\n没有登录、云同步或云备份。',
            style: TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 24),
          Text('记录与存储', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Card(
            child: _entry(
              context,
              icon: Icons.storage_outlined,
              title: '本机记录',
              subtitle: '记录概览、旅程管理与已结束旅程删除',
              path: '/records',
            ),
          ),
          const SizedBox(height: 24),
          Text('授权与隐私', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListenableBuilder(
                  listenable: authorization,
                  builder: (context, _) => _entry(
                    context,
                    icon: Icons.fact_check_outlined,
                    title: '授权说明',
                    subtitle: authorization.agreedCount == 0
                        ? '按需阅读、稍后处理或撤回；不自动申请权限'
                        : '本次已同意 ${authorization.agreedCount} 项业务说明，不代表 OS 授权',
                    path: '/authorization',
                  ),
                ),
                const Divider(height: 1, indent: 20, endIndent: 20),
                _entry(
                  context,
                  icon: Icons.lock_outline,
                  title: '数据与隐私',
                  subtitle: '本机保存范围、数据丢失风险与撤回方式',
                  path: '/privacy',
                ),
                const Divider(height: 1, indent: 20, endIndent: 20),
                _entry(
                  context,
                  icon: Icons.map_outlined,
                  title: '高德地图服务设置',
                  subtitle: authorization.supportsAndroidSettings
                      ? '先查看授权说明，再明确选择进入地图服务页'
                      : '当前平台暂未接入；可阅读 Android 能力说明',
                  path: '/authorization',
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Card(
            child: _entry(
              context,
              icon: Icons.info_outline,
              title: '关于忆行',
              subtitle: '产品说明与开源许可',
              path: '/about',
            ),
          ),
        ],
      ),
    ),
  );

  /// 我的页面同语义入口共用可换行布局，不固定列表项高度
  Widget _entry(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required String path,
  }) => InkWell(
    borderRadius: BorderRadius.circular(AppTheme.radius),
    onTap: () => context.push(path),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppTheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(subtitle, style: const TextStyle(color: AppTheme.muted)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, color: AppTheme.muted),
        ],
      ),
    ),
  );
}
