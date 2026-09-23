import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'features/journeys/data/place_event_repository.dart';
import 'features/journeys/data/trip_repository.dart';
import 'features/journeys/presentation/journey_detail_page.dart';
import 'features/journeys/presentation/journeys_page.dart';
import 'features/journeys/presentation/new_journey_page.dart';
import 'features/journeys/presentation/place_event_detail_page.dart';
import 'features/journeys/presentation/place_event_form_page.dart';
import 'features/journeys/presentation/place_timeline_page.dart';
import 'features/profile/data/local_record_repository.dart';
import 'features/profile/presentation/local_record_page.dart';
import 'features/profile/presentation/profile_page.dart';

class YixingApp extends StatefulWidget {
  const YixingApp({
    required this.repository,
    required this.eventRepository,
    required this.localRecordRepository,
    super.key,
  });
  final TripRepository repository;
  final PlaceEventRepository eventRepository;
  final LocalRecordRepository localRecordRepository;

  @override
  State<YixingApp> createState() => _YixingAppState();
}

class _YixingAppState extends State<YixingApp> {
  // 路由只创建一次，后续界面重绘不会重置导航栈
  late final GoRouter _router = GoRouter(
    initialLocation: '/journeys',
    routes: [
      ShellRoute(
        builder: (context, state, child) => Scaffold(
          body: child,
          bottomNavigationBar: NavigationBar(
            selectedIndex:
                state.uri.path == '/me' || state.uri.path == '/records' ? 1 : 0,
            onDestinationSelected: (index) =>
                context.go(index == 0 ? '/journeys' : '/me'),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.route_outlined),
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
            builder: (_, _) => JourneysPage(repository: widget.repository),
          ),
          GoRoute(path: '/me', builder: (_, _) => const ProfilePage()),
          GoRoute(
            path: '/records',
            builder: (_, _) =>
                LocalRecordPage(repository: widget.localRecordRepository),
          ),
        ],
      ),
      GoRoute(
        path: '/journeys/new',
        builder: (_, _) => NewJourneyPage(repository: widget.repository),
      ),
      GoRoute(
        path: '/journeys/:id',
        builder: (_, state) => JourneyDetailPage(
          repository: widget.repository,
          tripId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events',
        builder: (_, state) => PlaceTimelinePage(
          tripRepository: widget.repository,
          eventRepository: widget.eventRepository,
          tripId: state.pathParameters['tripId']!,
        ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events/new',
        builder: (_, state) => PlaceEventFormPage(
          tripRepository: widget.repository,
          eventRepository: widget.eventRepository,
          tripId: state.pathParameters['tripId']!,
        ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events/:eventId/edit',
        builder: (_, state) => PlaceEventFormPage(
          tripRepository: widget.repository,
          eventRepository: widget.eventRepository,
          tripId: state.pathParameters['tripId']!,
          eventId: state.pathParameters['eventId']!,
        ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events/:eventId',
        builder: (_, state) => PlaceEventDetailPage(
          tripRepository: widget.repository,
          eventRepository: widget.eventRepository,
          tripId: state.pathParameters['tripId']!,
          eventId: state.pathParameters['eventId']!,
        ),
      ),
      GoRoute(
        path: '/privacy',
        builder: (context, state) => Scaffold(
          appBar: AppBar(title: const Text('数据与隐私')),
          body: ListView(
            padding: const EdgeInsets.all(24),
            children: const [
              Text(
                '这页说明当前版本的数据处理情况，不代表已经完成正式隐私政策审查。\n\n当前旅程、地点、备忘录和评价保存在本机。当前没有 APP 登录、云同步或云备份，更换设备不会自动带走这些记录。\n\n卸载应用、清除应用数据等操作可能导致记录丢失。导出与恢复尚未开放。\n\n当前没有开始采集位置，也没有上传照片或视频。',
              ),
            ],
          ),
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

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: '忆行',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF286355)),
        scaffoldBackgroundColor: const Color(0xFFFAF9F6),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFFAF9F6),
          centerTitle: false,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
        ),
      ),
      routerConfig: _router,
    );
  }
}
