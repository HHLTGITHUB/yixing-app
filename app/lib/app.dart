import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'core/theme/app_theme.dart';
import 'features/backup/data/backup_saver.dart';
import 'features/backup/data/local_backup_service.dart';
import 'features/backup/presentation/backup_page.dart';
import 'features/journeys/presentation/trip_selection.dart';
import 'features/journeys/presentation/trip_tab_page.dart';
import 'features/journeys/presentation/journey_list_page.dart';
import 'features/journeys/data/place_event_repository.dart';
import 'features/journeys/data/trip_repository.dart';
import 'features/journeys/presentation/journey_detail_page.dart';
import 'features/journeys/presentation/journeys_page.dart';
import 'features/journeys/presentation/new_journey_page.dart';
import 'features/journeys/presentation/place_event_detail_page.dart';
import 'features/journeys/presentation/place_event_form_page.dart';
import 'features/journeys/presentation/place_timeline_page.dart';
import 'features/map/presentation/map_page.dart';
import 'features/media/data/image_import_service.dart';
import 'features/media/data/media_repository.dart';
import 'features/media/data/thumbnail_cache.dart';
import 'features/media/presentation/photo_preview_page.dart';
import 'features/media/data/video_import_service.dart';
import 'features/media/data/video_cover_cache.dart';
import 'features/media/presentation/video_playback_page.dart';
import 'features/profile/data/local_record_repository.dart';
import 'features/profile/presentation/local_record_page.dart';
import 'features/profile/presentation/profile_page.dart';
import 'features/profile/presentation/authorization_page.dart';
import 'features/profile/presentation/authorization_state.dart';
import 'features/profile/presentation/privacy_page.dart';
import 'features/tracking/data/tracking_repository.dart';

class YixingApp extends StatefulWidget {
  const YixingApp({
    required this.repository,
    required this.eventRepository,
    required this.localRecordRepository,
    this.trackingRepository,
    this.mediaRepository,
    this.imageImportService,
    this.thumbnailCache,
    this.imageRecoveryNotice,
    this.videoImportService,
    this.videoCoverCache,
    this.hasSeenOnboarding = false,
    this.onOnboardingComplete,
    this.backupService,
    this.backupSaver,
    super.key,
  });
  final TripRepository repository;
  final LocalBackupService? backupService;
  final BackupSaver? backupSaver;
  final PlaceEventRepository eventRepository;
  final LocalRecordRepository localRecordRepository;
  final TrackingRepository? trackingRepository;
  final MediaRepository? mediaRepository;
  final ImageImportService? imageImportService;
  final ThumbnailCache? thumbnailCache;
  final String? imageRecoveryNotice;
  final VideoImportService? videoImportService;
  final VideoCoverCache? videoCoverCache;
  // 引导进度由启动入口读取，与本次运行的业务说明选择分开
  final bool hasSeenOnboarding;
  final Future<void> Function()? onOnboardingComplete;

  @override
  State<YixingApp> createState() => _YixingAppState();
}

class _YixingAppState extends State<YixingApp> {
  late final ThumbnailCache _cache =
      widget.thumbnailCache ?? ThumbnailCache.local();
  late final VideoCoverCache _videoCache =
      widget.videoCoverCache ?? VideoCoverCache.production();
  @override
  void initState() {
    super.initState();
    // 恢复只保存原操作所属事件，提示不会把照片绑定到当前页面
    if (widget.imageRecoveryNotice case final String notice) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(notice)),
        );
      });
    }
  }

  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final TripSelection _selection = TripSelection();
  // 说明选择仅在当前应用会话保存，不启动平台权限读取或采集
  final AuthorizationSession _authorization = AuthorizationSession(
    platform: defaultTargetPlatform,
    isWeb: kIsWeb,
  );

  // 路由只创建一次，后续界面重绘不会重置导航栈
  late final GoRouter _router = GoRouter(
    // 仅普通首访显示引导，保留 go_router 对平台深链的优先处理
    initialLocation: widget.hasSeenOnboarding
        ? '/journeys'
        : '/authorization?firstUse=1',
    observers: [
      _TripReturnObserver(() {
        if (mounted) _selection.refresh();
      }),
    ],
    routes: [
      ShellRoute(
        builder: (context, state, child) => Scaffold(
          body: child,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _selectedNavigationIndex(state.uri.path),
            onDestinationSelected: (index) {
              context.go(['/journeys', '/journey-list', '/me'][index]);
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: '首页',
              ),
              NavigationDestination(
                icon: Icon(Icons.route_outlined),
                selectedIcon: Icon(Icons.route),
                label: '旅程',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                label: '我的',
              ),
            ],
          ),
        ),
        routes: [
          GoRoute(
            path: '/journeys',
            builder: (_, _) => JourneysPage(
              repository: widget.repository,
              selection: _selection,
              thumbnailCache: _cache,
            ),
          ),
          GoRoute(
            path: '/timeline',
            builder: (_, _) => TripTabPage(
              repository: widget.repository,
              eventRepository: widget.eventRepository,
              selection: _selection,
              timeline: true,
              mediaRepository: widget.mediaRepository,
              thumbnailCache: _cache,
              videoCoverCache: _videoCache,
            ),
          ),
          GoRoute(
            path: '/tracks',
            builder: (_, _) => TripTabPage(
              repository: widget.repository,
              eventRepository: widget.eventRepository,
              selection: _selection,
              timeline: false,
            ),
          ),
          GoRoute(
            path: '/journey-list',
            builder: (_, state) => JourneyListPage(
              repository: widget.repository,
              selection: _selection,
              selectOnly: state.uri.queryParameters['select'] == '1',
              thumbnailCache: _cache,
            ),
          ),
          GoRoute(
            path: '/journeys/:tripId/tracks',
            builder: (_, state) => TripTabPage(
              key: ValueKey(state.pathParameters['tripId']),
              repository: widget.repository,
              eventRepository: widget.eventRepository,
              selection: _selection,
              tripId: _rememberTrip(state.pathParameters['tripId']!),
              timeline: false,
            ),
          ),
          GoRoute(
            path: '/journeys/:tripId/journal',
            builder: (_, state) => PlaceTimelinePage(
              key: ValueKey(state.pathParameters['tripId']),
              tripRepository: widget.repository,
              eventRepository: widget.eventRepository,
              tripId: _rememberTrip(state.pathParameters['tripId']!),
              mediaRepository: widget.mediaRepository,
              thumbnailCache: _cache,
              videoCoverCache: _videoCache,
            ),
          ),
          GoRoute(
            path: '/me',
            builder: (_, _) => ProfilePage(authorization: _authorization),
          ),
          GoRoute(
            path: '/records',
            builder: (_, _) => LocalRecordPage(
              repository: widget.localRecordRepository,
              cleanup: widget.repository.cleanup,
              backupAvailable: widget.backupService != null,
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/backup',
        builder: (_, _) => widget.backupService == null
            ? const Scaffold(body: Center(child: Text('备份暂不可用')))
            : BackupPage(
                service: widget.backupService!,
                saver: widget.backupSaver ?? PlatformBackupSaver(),
              ),
      ),
      GoRoute(
        path: '/journeys/new',
        builder: (_, _) => NewJourneyPage(repository: widget.repository),
      ),
      GoRoute(
        path: '/journeys/:id',
        builder: (_, state) => JourneyDetailPage(
          key: ValueKey(state.pathParameters['id']),
          repository: widget.repository,
          eventRepository: widget.eventRepository,
          trackingRepository: widget.trackingRepository,
          mediaRepository: widget.mediaRepository,
          tripId: _rememberTrip(state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events',
        builder: (_, state) => PlaceTimelinePage(
          key: ValueKey(state.pathParameters['tripId']),
          tripRepository: widget.repository,
          eventRepository: widget.eventRepository,
          tripId: _rememberTrip(state.pathParameters['tripId']!),
          mediaRepository: widget.mediaRepository,
          thumbnailCache: _cache,
          videoCoverCache: _videoCache,
        ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events/new',
        builder: (_, state) => PlaceEventFormPage(
          tripRepository: widget.repository,
          eventRepository: widget.eventRepository,
          tripId: _rememberTrip(state.pathParameters['tripId']!),
        ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events/:eventId/videos/:mediaId',
        builder: (_, state) => widget.mediaRepository == null
            ? const Scaffold(body: Center(child: Text('视频暂时无法读取')))
            : VideoPlaybackPage(
                tripId: state.pathParameters['tripId']!,
                eventId: state.pathParameters['eventId']!,
                mediaId: state.pathParameters['mediaId']!,
                repository: widget.mediaRepository!,
              ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events/:eventId/photos/:mediaId',
        builder: (_, state) => widget.mediaRepository == null
            ? const Scaffold(body: Center(child: Text('照片暂时无法读取')))
            : PhotoPreviewPage(
                tripId: state.pathParameters['tripId']!,
                eventId: state.pathParameters['eventId']!,
                mediaId: state.pathParameters['mediaId']!,
                repository: widget.mediaRepository!,
                cache: _cache,
              ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events/:eventId/edit',
        builder: (_, state) => PlaceEventFormPage(
          tripRepository: widget.repository,
          eventRepository: widget.eventRepository,
          tripId: _rememberTrip(state.pathParameters['tripId']!),
          eventId: state.pathParameters['eventId']!,
        ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events/:eventId',
        builder: (_, state) => PlaceEventDetailPage(
          key: ValueKey(
            '${state.pathParameters['tripId']}/${state.pathParameters['eventId']}',
          ),
          tripRepository: widget.repository,
          eventRepository: widget.eventRepository,
          mediaRepository: widget.mediaRepository,
          imageImportService: widget.imageImportService,
          thumbnailCache: _cache,
          videoImportService: widget.videoImportService,
          videoCoverCache: _videoCache,
          tripId: _rememberTrip(state.pathParameters['tripId']!),
          eventId: state.pathParameters['eventId']!,
        ),
      ),
      GoRoute(path: '/map', builder: (_, _) => const MapPage()),
      GoRoute(path: '/profile', redirect: (_, _) => '/me'),
      GoRoute(
        path: '/authorization',
        builder: (_, state) => AuthorizationPage(
          session: _authorization,
          // 与本机记录入口使用同一能力来源，未注入时不承诺可导出
          backupAvailable: widget.backupService != null,
          imageImportAvailable: widget.imageImportService != null,
          videoImportAvailable:
              widget.videoImportService?.platform.supported ?? false,
          firstUse: state.uri.queryParameters['firstUse'] == '1',
          onFirstUseComplete: widget.onOnboardingComplete,
        ),
      ),
      GoRoute(
        path: '/privacy',
        builder: (_, _) => PrivacyPage(
          backupAvailable: widget.backupService != null,
          // 两类删除入口都接入清理时，才显示统一的自动清理规则
          mediaCleanupAvailable:
              widget.repository.cleanup != null &&
              widget.eventRepository.cleanup != null,
          imageImportAvailable: widget.imageImportService != null,
          videoImportAvailable:
              widget.videoImportService?.platform.supported ?? false,
        ),
      ),
      GoRoute(
        path: '/about',
        builder: (context, state) => Scaffold(
          appBar: AppBar(title: const Text('关于忆行')),
          body: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                '忆行',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              const Text('把这一路，留在记忆里。'),
              const SizedBox(height: 24),
              TextButton(
                onPressed: () =>
                    showLicensePage(context: context, applicationName: '忆行'),
                child: const Text('开源许可'),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  // 兼容旧详情与事件深链，返回列表时重新校验存在性和删除状态
  String _rememberTrip(String id) {
    _selection.tripId = id;
    return id;
  }

  int _selectedNavigationIndex(String path) {
    if (path == '/journey-list' ||
        path == '/timeline' ||
        path == '/tracks' ||
        (path.startsWith('/journeys/') &&
            (path.endsWith('/tracks') || path.endsWith('/journal')))) {
      return 1;
    }
    if (path == '/me' || path == '/records') return 2;
    return 0;
  }

  @override
  void dispose() {
    _router.dispose();
    _selection.dispose();
    _authorization.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: '忆行',
      scaffoldMessengerKey: _messengerKey,
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.light,
      routerConfig: _router,
    );
  }
}

/// 根导航上的详情和编辑页退出后，下一帧刷新仍保留的页面
class _TripReturnObserver extends NavigatorObserver {
  _TripReturnObserver(this.onReturn);
  final VoidCallback onReturn;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    WidgetsBinding.instance.addPostFrameCallback((_) => onReturn());
  }
}
