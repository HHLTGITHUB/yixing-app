import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'features/journeys/data/trip_repository.dart';
import 'features/journeys/presentation/journey_detail_page.dart';
import 'features/journeys/presentation/journeys_page.dart';
import 'features/journeys/presentation/new_journey_page.dart';
import 'features/profile/presentation/profile_page.dart';

class YixingApp extends StatefulWidget {
  const YixingApp({required this.repository, super.key});
  final TripRepository repository;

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
            selectedIndex: state.uri.path == '/me' ? 1 : 0,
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
        path: '/privacy',
        builder: (context, state) => Scaffold(
          appBar: AppBar(title: const Text('数据与隐私')),
          body: const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              '当前版本只使用本机数据，没有开启位置采集或云端上传。\n\n卸载应用可能移除本机数据；云备份和导出功能尚未开放。',
            ),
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
