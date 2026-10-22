import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import 'authorization_state.dart';

class AuthorizationPage extends StatefulWidget {
  const AuthorizationPage({
    required this.session,
    this.firstUse = false,
    this.onFirstUseComplete,
    this.imageImportAvailable = false,
    this.videoImportAvailable = false,
    this.backupAvailable = false,
    super.key,
  });

  final AuthorizationSession session;
  final bool firstUse;
  final Future<void> Function()? onFirstUseComplete;
  final bool imageImportAvailable;
  final bool videoImportAvailable;
  final bool backupAvailable;

  @override
  State<AuthorizationPage> createState() => _AuthorizationPageState();
}

enum _SettingsAction { idle, opening, returned, failed }

class _AuthorizationPageState extends State<AuthorizationPage> {
  // 持有正文位置，从隐私或地图页返回时继续阅读
  final _scrollController = ScrollController();
  _SettingsAction _settingsAction = _SettingsAction.idle;
  bool _leaving = false;

  Future<void> _leave({bool defer = false}) async {
    if (_leaving) return;
    _leaving = true;
    // 普通返回保留未决定，只有明确选择稍后才标记推迟
    if (defer) widget.session.deferUndecided();
    if (widget.firstUse) {
      var saved = true;
      try {
        await widget.onFirstUseComplete?.call();
      } catch (_) {
        saved = false;
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      context.go('/journeys');
      if (!saved) {
        messenger.showSnackBar(
          const SnackBar(content: Text('未能保存引导进度，下次打开时可能再次显示；你仍可继续浏览')),
        );
      }
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/me');
    }
  }

  Future<void> _openSettings() async {
    if (_settingsAction == _SettingsAction.opening) return;
    setState(() => _settingsAction = _SettingsAction.opening);
    try {
      // 复用现有显式设置操作，不构造会占用消息处理器的地图 gateway
      await const MethodChannel(
        'com.yixing.app/map',
      ).invokeMethod<void>('openSettings');
      if (!mounted) return;
      setState(() => _settingsAction = _SettingsAction.returned);
    } catch (_) {
      if (!mounted) return;
      setState(() => _settingsAction = _SettingsAction.failed);
    }
  }

  Future<void> _openMap() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('进入地图服务页？'),
        content: const SingleChildScrollView(
          child: Text(
            '这是现有的当前位置地图工具，不是旅程轨迹。进入后会读取高德服务状态；若此前已同意高德服务，可能联网、申请系统定位权限并显示当前位置。\n\n本页的业务说明选择不等于高德服务同意。实际服务同意及撤回仍在地图页管理。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认进入地图服务页'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await context.push('/map');
    // 返回不猜测高德同意或系统权限，也不调用有副作用的 state()
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已返回授权说明；系统权限及高德同意未在本页读取，请以原页面或系统设置为准')),
    );
  }

  void _decide(
    AuthorizationCapability capability,
    ExplanationDecision decision,
  ) {
    widget.session.decide(capability, decision);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          decision == ExplanationDecision.withdrawn
              ? '已撤回本次业务同意；不会撤销系统权限、停止采集或删除记录'
              : '已保存本次说明选择；未申请权限或启动记录',
        ),
      ),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // 首次说明的系统返回与页内返回都进入首页，重看仍使用原导航栈
    canPop: !widget.firstUse,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && widget.firstUse) _leave();
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('授权说明'),
        leading: BackButton(onPressed: _leave),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.session,
          builder: (context, _) => ListView(
            key: const PageStorageKey('authorization-body'),
            controller: _scrollController,
            padding: const EdgeInsets.all(AppTheme.spacing),
            children: [
              Text(
                '出发前，先了解授权',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '按需了解，自主选择。阅读、同意说明或稍后处理都不会申请系统权限，也不会启动定位、地图、后台服务或媒体访问。',
              ),
              const SizedBox(height: 12),
              const Text(
                '说明选择仅在本次应用运行内保存，重启后重置；可从“我的”重新查看及撤回。它不替代系统权限或高德服务同意。',
                style: TextStyle(color: AppTheme.muted),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const ValueKey('defer-authorization'),
                onPressed: () => _leave(defer: true),
                child: const Text('稍后处理，仅浏览'),
              ),
              const SizedBox(height: 24),
              // 同语义的说明卡片共用排版，系统状态始终单独展示
              _explanationCard(
                capability: AuthorizationCapability.location,
                icon: Icons.location_on_outlined,
                title: '定位权限与使用范围',
                description:
                    '用于 Android 当前位置地图，以及在旅程详情主动开始记录后采集位置。浏览本机旅程不需要定位；大致定位与精确定位可能影响结果。',
                showPermission: true,
              ),
              _explanationCard(
                capability: AuthorizationCapability.background,
                icon: Icons.route_outlined,
                title: '后台定位与持续记录',
                description:
                    'Android 已有前台服务采集入口，只有在旅程详情明确开始记录后才启用。离开页面、锁屏或系统省电策略都可能影响记录，不能承诺连续采集。后台权限、通知及厂商限制需分别在设备上核对；不等于必须授予“始终允许”。暂停或结束请返回对应旅程操作。',
                showPermission: true,
              ),
              _explanationCard(
                capability: AuthorizationCapability.mapService,
                icon: Icons.map_outlined,
                title: '地图与地点服务',
                description:
                    'Android 高德当前位置地图需要联网，SDK 会按其隐私政策处理地图与定位所需的数据。单独查看地图不会保存旅程轨迹。自动地点识别、地点搜索和旅程轨迹回看不在本页接入。',
                extra: [
                  Text(
                    widget.session.supportsAndroidSettings
                        ? '高德服务同意：未读取，请在原地图页查看或撤回'
                        : '当前平台地图服务暂未接入',
                  ),
                  if (widget.session.supportsAndroidSettings) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _openMap,
                      child: const Text('查看或撤回高德服务同意'),
                    ),
                  ],
                ],
              ),
              _explanationCard(
                capability: AuthorizationCapability.localData,
                icon: Icons.shield_outlined,
                title: '本机保存与隐私',
                description:
                    '旅程、地点、文字及明确开启后的轨迹保存在本机。没有登录、云同步或云备份；卸载或清除数据可能导致丢失。${widget.backupAvailable ? '本机记录页已开放本地备份，可选择已结束旅程及是否包含照片、视频原件；备份文件未加密，请妥善保管并确认已完成保存。' : '当前平台的本地备份导出尚未开放。'}普通用户恢复入口尚未开放。撤回本页业务同意不会删除已有记录，也不会自动停止正在运行的采集。',
                extra: [
                  TextButton(
                    onPressed: () => context.push('/privacy'),
                    child: const Text('查看数据与隐私说明'),
                  ),
                ],
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.videoImportAvailable
                            ? '照片与视频 · 按需选择'
                            : widget.imageImportAvailable
                            ? '照片 · 按需选择'
                            : '照片与视频 · 暂未接入',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.videoImportAvailable
                            ? '在地点详情点击“添加照片”或“添加视频”后，才打开系统选择器。选中的素材只保存到本机；单次文件访问不代表整个相册已授权。拍摄和上传尚未开放。'
                            : widget.imageImportAvailable
                            ? '在地点详情点击“添加照片”后，才打开系统选择器。选中的照片只保存到本机；单次文件访问不代表整个相册已授权。视频、拍摄和上传尚未开放。'
                            : '当前没有照片选择、相机拍摄或媒体上传能力，不申请相册、相机权限，也不展示授权成功。',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              if (widget.session.supportsAndroidSettings) ...[
                Text('系统权限单独管理', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  '若要撤销 OS 权限，请进入系统设置。打开设置及返回都不代表授权成功，本页不会自动读取权限或启动服务。',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const ValueKey('open-system-settings'),
                  onPressed: _settingsAction == _SettingsAction.opening
                      ? null
                      : _openSettings,
                  icon: const Icon(Icons.settings_outlined),
                  label: Text(switch (_settingsAction) {
                    _SettingsAction.opening => '正在打开设置…',
                    _SettingsAction.failed => '重试打开系统设置',
                    _ => '打开系统应用设置',
                  }),
                ),
                if (_settingsAction == _SettingsAction.opening)
                  const LinearProgressIndicator(),
                if (_settingsAction == _SettingsAction.failed)
                  const Text(
                    '未能打开系统设置，请重试，或手动前往系统设置中的忆行应用权限。',
                    style: TextStyle(color: AppTheme.ink),
                  ),
                if (_settingsAction == _SettingsAction.returned)
                  const Text('已发送打开请求；返回后权限仍未读取，请以系统设置显示为准。'),
                const SizedBox(height: 24),
              ],
              FilledButton(
                key: const ValueKey('continue-authorization'),
                onPressed: () => _leave(defer: !widget.firstUse),
                child: Text(widget.firstUse ? '继续浏览首页' : '返回，稍后再看'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// 各项业务说明共享卡片，权限和业务选择不合并成一个授权标记
  Widget _explanationCard({
    required AuthorizationCapability capability,
    required IconData icon,
    required String title,
    required String description,
    bool showPermission = false,
    List<Widget> extra = const [],
  }) {
    final decision = widget.session.decisionFor(capability);
    final permission = widget.session.permissionFor(capability);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        key: ValueKey('explanation-${capability.name}'),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: AppTheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(description),
              const SizedBox(height: 16),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.pale,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('业务说明：${decision.label}'),
                ),
              ),
              if (showPermission) ...[
                const SizedBox(height: 12),
                Text(
                  '系统状态：${permission.label}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(permission.guidance),
              ],
              const SizedBox(height: 12),
              ...extra,
              TextButton(
                key: ValueKey('decide-${capability.name}'),
                onPressed: () => _decide(
                  capability,
                  decision == ExplanationDecision.agreed
                      ? ExplanationDecision.withdrawn
                      : ExplanationDecision.agreed,
                ),
                child: Text(
                  decision == ExplanationDecision.agreed
                      ? '撤回这项业务同意'
                      : '我已阅读并同意这项说明',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
