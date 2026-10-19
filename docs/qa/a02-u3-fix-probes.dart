// A02-U3 主 agent 独立探针，使用隔离内存库和原生通道模拟，不访问真实设备
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';
import 'package:yixing_app/features/profile/presentation/authorization_page.dart';
import 'package:yixing_app/features/profile/presentation/authorization_state.dart';
import 'package:yixing_app/features/profile/presentation/profile_page.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  final calls = <String>[];
  setUp(() {
    calls.clear();
    for (final name in ['map', 'tracking']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel('com.yixing.app/$name'), (
            call,
          ) async {
            calls.add('$name/${call.method}');
            // 状态值仅为测试注入，不能作为真实 OS 授权证据
            if (name == 'map' && call.method == 'state') {
              return {
                'permission': 'precise',
                'consent': 'agreed',
                'serviceEnabled': true,
              };
            }
            return null;
          });
    }
  });
  tearDown(() {
    for (final name in ['map', 'tracking']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            MethodChannel('com.yixing.app/$name'),
            null,
          );
    }
  });

  testWidgets('新应用空库先展示可跳过的能力说明，且不隐式调用原生服务', (tester) async {
    expect(defaultTargetPlatform, TargetPlatform.android);
    await _mountFreshApp(tester);
    expect(calls, isEmpty);
    // 大纲第五节规定图 01 承担首次能力说明，而不只有我的重看入口
    expect(find.byType(AuthorizationPage), findsOneWidget);
    expect(find.byKey(const ValueKey('defer-authorization')), findsOneWidget);
  });

  testWidgets('正式路由手动重看和系统返回保留业务选择，OS 状态保持未知', (tester) async {
    expect(defaultTargetPlatform, TargetPlatform.android);
    await _mountFreshApp(tester);
    // 修复后首访先跳过引导，再验证原有重看和系统返回断言
    await tester.tap(find.byKey(const ValueKey('defer-authorization')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    final session = tester
        .widget<ProfilePage>(find.byType(ProfilePage))
        .authorization;
    await tester.tap(find.text('授权说明'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('decide-location')));
    await tester.tap(find.byKey(const ValueKey('decide-location')));
    await tester.pumpAndSettle();
    expect(session.agreedCount, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.textContaining('本次已同意 1 项'), findsOneWidget);
    await tester.tap(find.text('授权说明'));
    await tester.pumpAndSettle();
    expect(
      session.permissionFor(AuthorizationCapability.location),
      SystemPermissionStatus.unknown,
    );
    expect(calls, isEmpty);
    debugPrint('A02-U3 正式路由：系统返回保留业务选择；OS=unknown；原生调用=0');
  });
}

// 正式 YixingApp 路由，隔离内存库，不用另建路由代替应用入口
Future<void> _mountFreshApp(WidgetTester tester) async {
  final db = await AppDatabase.open(
    factory: databaseFactoryFfiNoIsolate,
    path: inMemoryDatabasePath,
  );
  addTearDown(db.close);
  await tester.pumpWidget(
    YixingApp(
      repository: TripRepository(db.connection),
      eventRepository: PlaceEventRepository(db.connection),
      localRecordRepository: LocalRecordRepository(db.connection),
    ),
  );
  await tester.pumpAndSettle();
}
