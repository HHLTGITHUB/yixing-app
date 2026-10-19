// A02-U3 隔离截图入口：直接 flutter run，不读取用户数据库或调用原生服务
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/core/theme/app_theme.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';
import 'package:yixing_app/features/profile/domain/local_record_summary.dart';
import 'package:yixing_app/features/profile/presentation/authorization_page.dart';
import 'package:yixing_app/features/profile/presentation/authorization_state.dart';
import 'package:yixing_app/features/profile/presentation/local_record_page.dart';
import 'package:yixing_app/features/profile/presentation/privacy_page.dart';
import 'package:yixing_app/features/profile/presentation/profile_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  // 无窗口引擎显式加载本机系统中文字体，不将字体复制到工程或分发
  final font = FontLoader('A02U3PreviewChinese');
  font.addFont(
    File('C:/Windows/Fonts/msyh.ttc').readAsBytes().then(ByteData.sublistView),
  );
  await font.load();
  runApp(const _Preview());
}

class _Preview extends StatefulWidget {
  const _Preview();

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  final _captureKey = GlobalKey();
  AppDatabase? _database;
  GoRouter? _router;
  AuthorizationSession? _session;
  double _width = 390;
  double _height = 844;
  double _scale = 1;
  String _scene = 'profile';
  String _path = '/me';

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      await _load('profile', path: '/me');
      await _capture('profile-390-1.0');

      await _load('auth-unknown', path: '/authorization');
      await _capture('authorization-unknown-390-1.0');
      await _scrollToBottom();
      await _capture('authorization-unknown-bottom-390-1.0');

      await _load(
        'auth-agreed',
        path: '/authorization',
        locationStatus: SystemPermissionStatus.authorized,
        agreeLocation: true,
      );
      await _capture('authorization-agreed-390-1.0');

      await _load(
        'auth-withdrawn',
        path: '/authorization',
        locationStatus: SystemPermissionStatus.denied,
        withdrawLocation: true,
      );
      await _capture('authorization-withdrawn-390-1.0');

      await _load(
        'auth-deferred',
        path: '/authorization',
        locationStatus: SystemPermissionStatus.restricted,
        defer: true,
      );
      await _capture('authorization-deferred-390-1.0');

      await _load(
        'auth-unavailable',
        path: '/authorization',
        platform: TargetPlatform.iOS,
      );
      await _capture('authorization-unavailable-390-1.0');

      await _load('privacy', path: '/privacy');
      await _capture('privacy-390-1.0');

      await _load('record-loading', path: '/records');
      await _capture('records-loading-390-1.0');

      await _load('record-empty', path: '/records');
      await _capture('records-empty-390-1.0');

      await _load('record-error', path: '/records');
      await _capture('records-error-390-1.0');

      await _load(
        'auth-denied',
        path: '/authorization',
        width: 360,
        height: 800,
        scale: 1.3,
        locationStatus: SystemPermissionStatus.denied,
      );
      await _capture('authorization-denied-360-1.3');

      await _load(
        'auth-restricted',
        path: '/authorization',
        width: 360,
        height: 800,
        scale: 1.3,
        locationStatus: SystemPermissionStatus.restricted,
      );
      await _capture('authorization-restricted-360-1.3');
      await _scrollToBottom();
      await _capture('authorization-restricted-bottom-360-1.3');

      debugPrint('A02_U3_CAPTURE_COMPLETE');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await _close();
      exit(0);
    } catch (error, stack) {
      debugPrint('A02_U3_CAPTURE_FAILED $error\n$stack');
      await _close();
      exit(1);
    }
  }

  Future<void> _load(
    String scene, {
    required String path,
    double width = 390,
    double height = 844,
    double scale = 1,
    TargetPlatform platform = TargetPlatform.android,
    SystemPermissionStatus? locationStatus,
    bool agreeLocation = false,
    bool withdrawLocation = false,
    bool defer = false,
  }) async {
    final oldRouter = _router;
    final oldDatabase = _database;
    final oldSession = _session;
    setState(() {
      _router = null;
      _database = null;
      _session = null;
    });
    await _frame();
    oldRouter?.dispose();
    await oldDatabase?.close();
    oldSession?.dispose();

    debugDefaultTargetPlatformOverride = platform;
    final session = AuthorizationSession(
      platform: platform,
      permissionStates: locationStatus == null
          ? const {}
          : {AuthorizationCapability.location: locationStatus},
    );
    if (agreeLocation) {
      session.decide(
        AuthorizationCapability.location,
        ExplanationDecision.agreed,
      );
    }
    if (withdrawLocation) {
      session.decide(
        AuthorizationCapability.location,
        ExplanationDecision.withdrawn,
      );
    }
    if (defer) session.deferUndecided();

    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    final repository = _recordRepository(scene, db.connection);
    final router = _routerFor(
      session: session,
      repository: repository,
      initialPath: path,
    );
    setState(() {
      _router = router;
      _database = db;
      _session = session;
      _scene = scene;
      _path = path;
      _width = width;
      _height = height;
      _scale = scale;
    });
    await _frame();
    await Future<void>.delayed(
      Duration(milliseconds: scene == 'record-loading' ? 150 : 450),
    );
    await _frame();
  }

  GoRouter _routerFor({
    required AuthorizationSession session,
    required LocalRecordRepository repository,
    required String initialPath,
  }) {
    return GoRouter(
      initialLocation: initialPath,
      routes: [
        ShellRoute(
          builder: (context, state, child) => Scaffold(
            body: child,
            bottomNavigationBar: NavigationBar(
              selectedIndex: 2,
              onDestinationSelected: (index) {
                context.go(['/journeys', '/journey-list', '/me'][index]);
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  label: '首页',
                ),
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
              path: '/me',
              builder: (_, _) => ProfilePage(authorization: session),
            ),
            GoRoute(
              path: '/records',
              builder: (_, _) => LocalRecordPage(repository: repository),
            ),
            GoRoute(
              path: '/journeys',
              builder: (_, _) => const Scaffold(body: Text('隔离预览首页')),
            ),
            GoRoute(
              path: '/journey-list',
              builder: (_, _) => const Scaffold(body: Text('隔离预览旅程')),
            ),
          ],
        ),
        GoRoute(
          path: '/authorization',
          builder: (_, _) => AuthorizationPage(session: session),
        ),
        GoRoute(path: '/privacy', builder: (_, _) => const PrivacyPage()),
        GoRoute(
          path: '/map',
          builder: (_, _) => const Scaffold(body: Text('隔离预览地图页')),
        ),
        GoRoute(
          path: '/about',
          builder: (_, _) => const Scaffold(body: Text('隔离预览关于页')),
        ),
      ],
    );
  }

  LocalRecordRepository _recordRepository(String scene, Database database) =>
      switch (scene) {
        'record-loading' => _PendingRecords(database),
        'record-error' => _ErrorRecords(database),
        _ => LocalRecordRepository(database),
      };

  Future<void> _frame() async {
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> _scrollToBottom() async {
    ScrollController? controller;
    void visit(Element element) {
      if (element.widget case final ListView list) {
        controller = list.controller;
      }
      element.visitChildren(visit);
    }

    _captureKey.currentContext!.visitChildElements(visit);
    final current = controller;
    if (current == null || !current.hasClients) return;
    current.jumpTo(current.position.maxScrollExtent);
    await _frame();
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }

  Future<void> _capture(String name) async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final bitmap = await boundary.toImage(pixelRatio: 1);
    final bytes = await bitmap.toByteData(format: ui.ImageByteFormat.png);
    const directory = String.fromEnvironment(
      'A02_CAPTURE_DIR',
      defaultValue: 'D:/yixing-app/docs/qa/A02-U3/screenshots',
    );
    await Directory(directory).create(recursive: true);
    final file = File('$directory/$name.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    debugPrint(
      'A02_U3_CAPTURE ${jsonEncode({
        'file': file.path,
        'scene': _scene,
        'path': _path,
        'size': [bitmap.width, bitmap.height],
        'scale': _scale,
        'platform': 'Windows flutter-tester run',
        'database': ':memory:',
        'service': '未启动；授权状态为隔离注入',
      })}',
    );
    bitmap.dispose();
  }

  Future<void> _close() async {
    debugDefaultTargetPlatformOverride = null;
    _router?.dispose();
    await _database?.close();
    _session?.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: OverflowBox(
        minWidth: _width,
        maxWidth: _width,
        minHeight: _height,
        maxHeight: _height,
        child: SizedBox(
          width: _width,
          height: _height,
          child: RepaintBoundary(
            key: _captureKey,
            child: _router == null
                ? const ColoredBox(color: Colors.white)
                : MaterialApp.router(
                    key: ValueKey('$_scene-$_width-$_scale'),
                    debugShowCheckedModeBanner: false,
                    theme: AppTheme.light.copyWith(
                      textTheme: AppTheme.light.textTheme.apply(
                        fontFamily: 'A02U3PreviewChinese',
                      ),
                    ),
                    routerConfig: _router,
                    builder: (context, child) => MediaQuery(
                      data: MediaQueryData(
                        size: Size(_width, _height),
                        devicePixelRatio: 1,
                        padding: const EdgeInsets.only(top: 24, bottom: 34),
                        textScaler: TextScaler.linear(_scale),
                      ),
                      child: child!,
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}

class _PendingRecords extends LocalRecordRepository {
  _PendingRecords(super.database);

  final _pending = Completer<LocalRecordSummary>();

  @override
  Future<LocalRecordSummary> readSummary() => _pending.future;
}

class _ErrorRecords extends LocalRecordRepository {
  _ErrorRecords(super.database);

  @override
  Future<LocalRecordSummary> readSummary() =>
      Future<LocalRecordSummary>.error(const LocalRecordStorageException());
}
