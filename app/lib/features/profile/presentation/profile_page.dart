import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              '把回忆留给自己',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: const Text('本机记录'),
            subtitle: const Text('记录概览与旅程管理'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/records'),
          ),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('数据与隐私'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/privacy'),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('关于忆行'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/about'),
          ),
        ],
      ),
    );
  }
}
