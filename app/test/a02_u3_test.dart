import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/core/theme/app_theme.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journeys_page.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';
import 'package:yixing_app/features/profile/data/onboarding_store.dart';
import 'package:yixing_app/features/profile/domain/local_record_summary.dart';
import 'package:yixing_app/features/profile/presentation/authorization_page.dart';
import 'package:yixing_app/features/profile/presentation/authorization_state.dart';
import 'package:yixing_app/features/profile/presentation/local_record_page.dart';
import 'package:yixing_app/features/profile/presentation/privacy_page.dart';
import 'package:yixing_app/features/profile/presentation/profile_page.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  // 所有原生请求都截获并计数，不访问地图、定位、系统设置或真实服务
  final nativeCalls = <String>[];
  setUp(() {
    nativeCalls.clear();
    for (final channel in ['map', 'tracking']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel('com.yixing.app/$channel'), (
            call,
          ) async {
            nativeCalls.add('$channel/${call.method}');
            return null;
          });
    }
  });
  tearDown(() {
    for (final channel in ['map', 'tracking']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            MethodChannel('com.yixing.app/$channel'),
            null,
          );
    }
  });

  testWidgets('首次空库可跳过说明，进入首页后重看保留稍后选择且不调用原生服务', (tester) async {
    var completions = 0;
    await _mountApp(
      tester,
      hasSeenOnboarding: false,
      onOnboardingComplete: () async => completions++,
    );
    expect(find.byType(AuthorizationPage), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    final session = tester
        .widget<AuthorizationPage>(find.byType(AuthorizationPage))
        .session;
    expect(nativeCalls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('defer-authorization')));
    await tester.pumpAndSettle();
    expect(find.byType(JourneysPage), findsOneWidget);
    expect(completions, 1);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('授权说明'));
    await tester.pumpAndSettle();
    expect(find.text('业务说明：稍后处理，未同意'), findsWidgets);
    expect(
      session.permissionFor(AuthorizationCapability.location),
      SystemPermissionStatus.unknown,
    );
    expect(nativeCalls, isEmpty);
  });

  for (final systemBack in [false, true]) {
    testWidgets('首次${systemBack ? '系统' : '页内'}返回进入首页，未决定与系统未知状态保持不变', (
      tester,
    ) async {
      var completions = 0;
      await _mountApp(
        tester,
        hasSeenOnboarding: false,
        onOnboardingComplete: () async => completions++,
      );
      final session = tester
          .widget<AuthorizationPage>(find.byType(AuthorizationPage))
          .session;
      if (systemBack) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byType(BackButton));
      }
      await tester.pumpAndSettle();
      expect(find.byType(JourneysPage), findsOneWidget);
      expect(completions, 1);
      expect(
        session.decisionFor(AuthorizationCapability.location),
        ExplanationDecision.undecided,
      );
      expect(
        session.permissionFor(AuthorizationCapability.location),
        SystemPermissionStatus.unknown,
      );
      expect(nativeCalls, isEmpty);
    });
  }

  testWidgets('首次继续浏览不要求同意，隐私子页返回仍在引导', (tester) async {
    await _mountApp(tester, hasSeenOnboarding: false);
    final session = tester
        .widget<AuthorizationPage>(find.byType(AuthorizationPage))
        .session;
    await _tap(tester, find.text('查看数据与隐私说明'));
    expect(find.byType(PrivacyPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AuthorizationPage), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('continue-authorization')));
    expect(find.byType(JourneysPage), findsOneWidget);
    expect(session.agreedCount, 0);
    expect(
      session.decisionFor(AuthorizationCapability.location),
      ExplanationDecision.undecided,
    );
    expect(nativeCalls, isEmpty);
  });

  testWidgets('引导标记保存失败仍可浏览，重复点击只发起一次保存', (tester) async {
    final save = Completer<void>();
    var completions = 0;
    await _mountApp(
      tester,
      hasSeenOnboarding: false,
      onOnboardingComplete: () {
        completions++;
        return save.future;
      },
    );
    final skip = find.byKey(const ValueKey('defer-authorization'));
    await tester.tap(skip);
    await tester.pump();
    await tester.tap(skip);
    await tester.pump();
    expect(completions, 1);
    save.completeError(const FileSystemException('隔离测试：保存失败'));
    await tester.pumpAndSettle();
    expect(find.byType(JourneysPage), findsOneWidget);
    expect(find.textContaining('未能保存引导进度'), findsOneWidget);
    expect(nativeCalls, isEmpty);
  });

  testWidgets('已看标记重新启动直接首页且业务同意仍重置', (tester) async {
    var hasSeen = false;
    await _mountApp(
      tester,
      hasSeenOnboarding: hasSeen,
      onOnboardingComplete: () async {
        hasSeen = true;
      },
    );
    await tester.tap(find.byKey(const ValueKey('defer-authorization')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await _mountApp(tester, hasSeenOnboarding: hasSeen);
    expect(find.byType(JourneysPage), findsOneWidget);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    final session = tester
        .widget<ProfilePage>(find.byType(ProfilePage))
        .authorization;
    expect(session.agreedCount, 0);
    expect(
      session.decisionFor(AuthorizationCapability.location),
      ExplanationDecision.undecided,
    );
    expect(nativeCalls, isEmpty);
  });

  test('标记独立持久化，损坏或无法读取不推断为已看，写失败不冒认保存成功', () async {
    final dir = await Directory.systemTemp.createTemp(
      'yixing-onboarding-test-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/test.db';
    final store = OnboardingStore(path);
    expect(await store.hasSeen(), isFalse);
    await store.markSeen();
    expect(await OnboardingStore(path).hasSeen(), isTrue);
    await File('$path.onboarding').writeAsString('partial');
    expect(await OnboardingStore(path).hasSeen(), isFalse);
    await File('$path.onboarding').writeAsBytes([255]);
    expect(await OnboardingStore(path).hasSeen(), isFalse);
    final missingParent = OnboardingStore('${dir.path}/missing/test.db');
    expect(await missingParent.hasSeen(), isFalse);
    await expectLater(
      missingParent.markSeen(),
      throwsA(isA<FileSystemException>()),
    );
  });

  for (final path in [
    '/records',
    '/journeys/deep-trip?source=test',
    '/journeys/deep-trip/journal',
    '/profile',
  ]) {
    testWidgets('首次启动有效平台深链 $path 保持可达', (tester) async {
      tester.binding.platformDispatcher.defaultRouteNameTestValue = path;
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );
      final router = await _mountApp(tester, hasSeenOnboarding: false);
      expect(find.byType(AuthorizationPage), findsNothing);
      expect(
        router.routeInformationProvider.value.uri.toString(),
        path == '/profile' ? '/me' : path,
      );
      expect(nativeCalls, isEmpty);
    });
  }

  testWidgets('正式页面未知状态提供系统设置提示，去掉开发接口和测试文案', (tester) async {
    await _mountApp(tester, hasSeenOnboarding: false);
    await _reveal(
      tester,
      find.text(SystemPermissionStatus.unknown.guidance).first,
    );
    expect(find.text('本页暂无法读取系统权限，请在系统设置中查看。'), findsWidgets);
    expect(find.textContaining('无副作用'), findsNothing);
    expect(find.textContaining('待平台验证'), findsNothing);
    expect(find.textContaining('无效的申请按钮'), findsNothing);
    expect(nativeCalls, isEmpty);
  });

  test('业务选择与系统状态正交，稍后不覆盖同意和撤回，新会话重置', () {
    final session = AuthorizationSession(platform: TargetPlatform.android);
    addTearDown(session.dispose);
    session.decide(
      AuthorizationCapability.location,
      ExplanationDecision.agreed,
    );
    session.decide(
      AuthorizationCapability.background,
      ExplanationDecision.withdrawn,
    );
    session.deferUndecided();
    expect(session.agreedCount, 1);
    expect(
      session.decisionFor(AuthorizationCapability.location),
      ExplanationDecision.agreed,
    );
    expect(
      session.decisionFor(AuthorizationCapability.background),
      ExplanationDecision.withdrawn,
    );
    expect(
      session.decisionFor(AuthorizationCapability.localData),
      ExplanationDecision.deferred,
    );
    expect(
      session.permissionFor(AuthorizationCapability.location),
      SystemPermissionStatus.unknown,
    );
    final next = AuthorizationSession(platform: TargetPlatform.android);
    addTearDown(next.dispose);
    expect(next.agreedCount, 0);
    expect(
      next.decisionFor(AuthorizationCapability.location),
      ExplanationDecision.undecided,
    );
  });

  testWidgets('已看引导后首页三入口无隐式调用，我的进入、普通返回及重新查看保留选择', (tester) async {
    await _mountApp(tester);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.byType(AuthorizationPage), findsNothing);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    final session = tester
        .widget<ProfilePage>(find.byType(ProfilePage))
        .authorization;
    await tester.tap(find.text('授权说明'));
    await tester.pumpAndSettle();
    expect(find.byType(AuthorizationPage), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('decide-location')));
    expect(session.agreedCount, 1);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('本次已同意 1 项'), findsOneWidget);
    expect(
      session.decisionFor(AuthorizationCapability.background),
      ExplanationDecision.undecided,
    );
    await tester.tap(find.text('授权说明'));
    await tester.pumpAndSettle();
    expect(find.text('业务说明：已同意业务说明'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('decide-location')));
    expect(find.text('业务说明：已撤回业务同意'), findsOneWidget);
    expect(session.agreedCount, 0);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('按需阅读、稍后处理或撤回'), findsOneWidget);
    expect(nativeCalls, isEmpty);
  });

  testWidgets('稍后仅标记未决定，返回我的并重新查看无权限或服务调用', (tester) async {
    await _mountApp(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    final session = tester
        .widget<ProfilePage>(find.byType(ProfilePage))
        .authorization;
    await tester.tap(find.text('授权说明'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('defer-authorization')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    for (final capability in AuthorizationCapability.values) {
      expect(session.decisionFor(capability), ExplanationDecision.deferred);
    }
    await tester.tap(find.text('授权说明'));
    await tester.pumpAndSettle();
    expect(find.text('业务说明：稍后处理，未同意'), findsWidgets);
    expect(nativeCalls, isEmpty);
  });

  for (final status in SystemPermissionStatus.values) {
    testWidgets('OS ${status.name} 单独展示，不被业务同意或撤回改写', (tester) async {
      final session = AuthorizationSession(
        platform: TargetPlatform.android,
        permissionStates: {AuthorizationCapability.location: status},
      );
      addTearDown(session.dispose);
      await _mountAuthorization(tester, session);
      await _reveal(tester, find.text('系统状态：${status.label}').first);
      expect(find.text(status.guidance), findsWidgets);
      await _tap(tester, find.byKey(const ValueKey('decide-location')));
      expect(find.text('业务说明：已同意业务说明'), findsOneWidget);
      expect(find.text('系统状态：${status.label}'), findsWidgets);
      await _tap(tester, find.byKey(const ValueKey('decide-location')));
      expect(session.permissionFor(AuthorizationCapability.location), status);
      expect(find.text('业务说明：已撤回业务同意'), findsOneWidget);
      expect(nativeCalls, isEmpty);
    });
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.windows]) {
    testWidgets('$platform 暂未接入，没有假授权、地图或设置按钮', (tester) async {
      final session = AuthorizationSession(platform: platform);
      addTearDown(session.dispose);
      await _mountAuthorization(tester, session);
      expect(
        session.permissionFor(AuthorizationCapability.location),
        SystemPermissionStatus.unavailable,
      );
      await _reveal(tester, find.text('当前平台地图服务暂未接入'));
      expect(find.text('查看或撤回高德服务同意'), findsNothing);
      await _reveal(tester, find.text('照片与视频 · 暂未接入'));
      expect(find.byKey(const ValueKey('open-system-settings')), findsNothing);
      expect(find.text('申请权限'), findsNothing);
      expect(nativeCalls, isEmpty);
    });
  }

  testWidgets('设置显式点击、加载保护、失败重试及返回均不猜测授权', (tester) async {
    final session = AuthorizationSession(platform: TargetPlatform.android);
    addTearDown(session.dispose);
    final pending = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.yixing.app/map'), (
          call,
        ) async {
          nativeCalls.add('map/${call.method}');
          if (nativeCalls.length == 1) {
            await pending.future;
            throw PlatformException(code: 'test_settings_unavailable');
          }
          return null;
        });
    await _mountAuthorization(tester, session);
    final button = find.byKey(const ValueKey('open-system-settings'));
    await _reveal(tester, button);
    expect(nativeCalls, isEmpty);
    await tester.tap(button);
    await tester.pump();
    expect(find.text('正在打开设置…'), findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(nativeCalls, ['map/openSettings']);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('重试打开系统设置'), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(nativeCalls, ['map/openSettings', 'map/openSettings']);
    expect(find.textContaining('已发送打开请求；返回后权限仍未读取'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(nativeCalls, hasLength(2));
    expect(
      session.permissionFor(AuthorizationCapability.location),
      SystemPermissionStatus.unknown,
    );
  });

  testWidgets('地图入口二次确认，取消不进入，确认后返回保持阅读位置', (tester) async {
    final session = AuthorizationSession(platform: TargetPlatform.android);
    addTearDown(session.dispose);
    final router = await _mountAuthorization(tester, session);
    final entry = find.text('查看或撤回高德服务同意');
    await _tap(tester, entry);
    expect(find.text('进入地图服务页？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AuthorizationPage), findsOneWidget);
    expect(nativeCalls, isEmpty);
    final before = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    await tester.tap(entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认进入地图服务页'));
    await tester.pumpAndSettle();
    expect(find.text('隔离测试地图目标，不接入 SDK'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      before,
    );
    expect(find.textContaining('已返回授权说明'), findsOneWidget);
    expect(nativeCalls, isEmpty);
  });

  testWidgets('旧profile/records可达，隐私直链返回我的，授权从隐私返回原上下文', (tester) async {
    final router = await _mountApp(tester);
    router.go('/profile');
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/me');
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    await _tap(tester, find.text('本机记录'));
    expect(find.text('还没有本机记录'), findsOneWidget);
    expect(find.byType(LocalRecordPage), findsOneWidget);
    router.go('/privacy');
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyPage), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    await _tap(tester, find.text('数据与隐私'));
    await _tap(tester, find.text('查看授权说明与撤回入口'));
    await tester.tap(find.byKey(const ValueKey('defer-authorization')));
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyPage), findsOneWidget);
    expect(nativeCalls, isEmpty);
  });

  testWidgets('授权直链稍后安全回我的，网页不启用 Android 设置入口', (tester) async {
    final session = AuthorizationSession(
      platform: TargetPlatform.android,
      isWeb: true,
    );
    addTearDown(session.dispose);
    final router = await _mountAuthorization(tester, session);
    expect(session.supportsAndroidSettings, isFalse);
    await tester.tap(find.byKey(const ValueKey('defer-authorization')));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/me');
    expect(nativeCalls, isEmpty);
  });

  testWidgets('本机记录加载、失败、重试真实空结果不回归', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    final repository = _ControlledRecords(db.connection);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: LocalRecordPage(repository: repository),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    repository.pending.completeError(const LocalRecordStorageException());
    await tester.pumpAndSettle();
    expect(find.text('本机记录暂时没有读取成功'), findsOneWidget);
    expect(find.text('还没有本机记录'), findsNothing);
    repository.failFirst = false;
    await tester.tap(find.text('重新读取'));
    await tester.pumpAndSettle();
    expect(find.text('还没有本机记录'), findsOneWidget);
    expect(nativeCalls, isEmpty);
  });

  for (final width in [360.0, 390.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('我的/授权/隐私长中文、安全区 $width 宽 $scale 字号全页不溢出', (tester) async {
        tester.view.physicalSize = Size(width, width == 360 ? 800 : 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final session = AuthorizationSession(platform: TargetPlatform.android);
        addTearDown(session.dispose);
        final router = await _mountAuthorization(
          tester,
          session,
          scale: scale,
          initial: '/me',
        );
        for (final path in ['/me', '/authorization', '/privacy']) {
          router.go(path);
          await tester.pumpAndSettle();
          for (var i = 0; i < 28; i++) {
            expect(tester.takeException(), isNull);
            await tester.drag(
              find.byType(ListView).first,
              const Offset(0, -350),
            );
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        }
        expect(nativeCalls, isEmpty);
      });
    }
  }
}

Future<AppDatabase> _database() => AppDatabase.open(
  factory: databaseFactoryFfiNoIsolate,
  path: inMemoryDatabasePath,
);

// 正式路由使用隔离内存库，不插入真实用户数据
Future<GoRouter> _mountApp(
  WidgetTester tester, {
  bool hasSeenOnboarding = true,
  Future<void> Function()? onOnboardingComplete,
}) async {
  final db = await _database();
  addTearDown(db.close);
  await tester.pumpWidget(
    YixingApp(
      hasSeenOnboarding: hasSeenOnboarding,
      onOnboardingComplete: onOnboardingComplete,
      repository: TripRepository(db.connection),
      eventRepository: PlaceEventRepository(db.connection),
      localRecordRepository: LocalRecordRepository(db.connection),
    ),
  );
  await tester.pumpAndSettle();
  return tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
      as GoRouter;
}

// 状态注入只用于隔离测试；地图目标为占位路由，不执行真实 SDK
Future<GoRouter> _mountAuthorization(
  WidgetTester tester,
  AuthorizationSession session, {
  double scale = 1,
  String initial = '/authorization',
}) async {
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/authorization',
        builder: (_, _) => AuthorizationPage(session: session),
      ),
      GoRoute(
        path: '/me',
        builder: (_, _) => ProfilePage(authorization: session),
      ),
      GoRoute(path: '/privacy', builder: (_, _) => const PrivacyPage()),
      GoRoute(
        path: '/map',
        builder: (_, _) => const Scaffold(body: Text('隔离测试地图目标，不接入 SDK')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      theme: AppTheme.light,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          padding: const EdgeInsets.only(top: 24, bottom: 34),
        ),
        child: child!,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

// 同语义操作先滚动到可见区域，避免小屏测试点击屏幕外的按钮
Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    350,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 40,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await _reveal(tester, target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

class _ControlledRecords extends LocalRecordRepository {
  _ControlledRecords(super.database);
  final pending = Completer<LocalRecordSummary>();
  bool failFirst = true;
  @override
  Future<LocalRecordSummary> readSummary() =>
      failFirst ? pending.future : super.readSummary();
}
