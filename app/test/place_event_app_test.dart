import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/journey_time.dart';
import 'package:yixing_app/features/journeys/domain/place_event.dart';
import 'package:yixing_app/features/journeys/presentation/place_event_form_page.dart';
import 'package:yixing_app/features/journeys/presentation/place_timeline_page.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets('已结束旅程完成新增详情编辑清空和删除闭环且状态不变', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final endedAt = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    await _insertEndedTrip(database.connection, 'trip-ui', endedAt);
    final tripRepository = TripRepository(database.connection);
    final eventRepository = PlaceEventRepository(database.connection);
    await tester.pumpWidget(
      YixingApp(
        hasSeenOnboarding: true,
        repository: tripRepository,
        eventRepository: eventRepository,
        localRecordRepository: LocalRecordRepository(database.connection),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('测试旅程 trip-ui'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试旅程 trip-ui'));
    await tester.pumpAndSettle();
    expect(find.text('旅程摘要'), findsOneWidget);
    // 图 03 增加顶部地图与状态区，先滚动到原时间线入口再验证业务闭环
    await tester.ensureVisible(find.text('查看地点时间线'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看地点时间线'));
    await tester.pumpAndSettle();
    expect(find.textContaining('还没有地点记录'), findsOneWidget);

    await tester.tap(find.text('补记这一站').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('place-name-field')), '湖边小馆');
    await tester.enterText(find.byKey(const Key('memo-field')), '靠窗的位置');
    await tester.enterText(find.byKey(const Key('review-field')), '下次还会来');
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    await tester.tap(find.byKey(const Key('save-place-event')));
    await tester.pumpAndSettle();

    expect(find.text('湖边小馆'), findsOneWidget);
    expect(find.text('手动记录'), findsOneWidget);
    expect(find.text('离开时间未填写'), findsOneWidget);
    await tester.tap(find.text('湖边小馆'));
    await tester.pumpAndSettle();
    expect(find.text('靠窗的位置'), findsOneWidget);
    expect(find.text('下次还会来'), findsOneWidget);

    await tester.tap(find.byTooltip('编辑地点记录'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('place-name-field')), '不保存的名称');
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃修改'));
    await tester.pumpAndSettle();
    expect(find.text('湖边小馆'), findsOneWidget);
    expect(find.text('不保存的名称'), findsNothing);

    await tester.tap(find.byTooltip('编辑地点记录'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('memo-field')), '');
    await tester.enterText(find.byKey(const Key('review-field')), '');
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    await tester.tap(find.byKey(const Key('save-place-event')));
    await tester.pumpAndSettle();
    expect(find.text('未填写'), findsNWidgets(3));

    await tester.tap(find.byTooltip('删除地点记录'));
    await tester.pumpAndSettle();
    expect(find.text('删除这条地点记录？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await database.connection.query('place_event'), hasLength(1));

    await tester.tap(find.byTooltip('删除地点记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('还没有地点记录'), findsOneWidget);
    final trip = await tripRepository.getById('trip-ui');
    expect(trip.status.name, 'ended');
    expect(
      trip.endedAt?.millisecondsSinceEpoch,
      endedAt.millisecondsSinceEpoch,
    );
    expect(
      (await database.connection.query('place_event')).single['deleted_at'],
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('保存失败保留输入，小屏键盘出现时表单仍可滚动', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    final database = await _openWidgetDatabase();
    final endedAt = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    await _insertEndedTrip(database.connection, 'trip-failure', endedAt);
    await tester.pumpWidget(
      MaterialApp(
        home: PlaceEventFormPage(
          tripRepository: TripRepository(database.connection),
          eventRepository: PlaceEventRepository(database.connection),
          tripId: 'trip-failure',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('place-name-field')),
      '不能丢失的地点',
    );
    await tester.enterText(find.byKey(const Key('memo-field')), '不能丢失的备忘录');
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    expect(tester.takeException(), isNull);

    await database.close();
    await tester.tap(find.byKey(const Key('save-place-event')));
    await tester.pumpAndSettle();
    expect(find.text('地点记录保存失败，请稍后重试'), findsWidgets);
    expect(find.text('不能丢失的地点'), findsOneWidget);
    expect(find.text('不能丢失的备忘录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未保存修改返回前需要确认，取消返回不会写库', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final endedAt = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    await _insertEndedTrip(database.connection, 'trip-discard', endedAt);
    await tester.pumpWidget(
      MaterialApp(
        home: PlaceEventFormPage(
          tripRepository: TripRepository(database.connection),
          eventRepository: PlaceEventRepository(database.connection),
          tripId: 'trip-discard',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('place-name-field')), '未保存地点');
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的修改？'), findsOneWidget);
    await tester.tap(find.text('继续填写'));
    await tester.pumpAndSettle();
    expect(find.text('未保存地点'), findsOneWidget);
    expect(await database.connection.query('place_event'), isEmpty);
  });

  testWidgets('快速切换日期时旧请求不会覆盖新日期结果', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await _insertEndedTrip(
      database.connection,
      'trip-race',
      DateTime.utc(2026, 9, 23),
    );
    final seedRepository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 23),
    );
    final firstEvent = await seedRepository.create(
      'trip-race',
      _eventId(1),
      _input('较早一天', DateTime.utc(2026, 9, 21, 9)),
    );
    final secondEvent = await seedRepository.create(
      'trip-race',
      _eventId(2),
      _input('较晚一天', DateTime.utc(2026, 9, 22, 9)),
    );
    final earlyCompleter = Completer<PlaceEventPage>();
    final lateCompleter = Completer<PlaceEventPage>();
    final repository = _DelayedDateRepository(
      database.connection,
      responses: {
        const JourneyDate(2026, 9, 21): earlyCompleter,
        const JourneyDate(2026, 9, 22): lateCompleter,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PlaceTimelinePage(
          tripRepository: TripRepository(database.connection),
          eventRepository: repository,
          tripId: 'trip-race',
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('2026-09-22'), findsOneWidget);
    await tester.tap(find.text('2026-09-21'));
    await tester.pump();

    earlyCompleter.complete(PlaceEventPage(items: [firstEvent]));
    await tester.pumpAndSettle();
    expect(find.text('较早一天'), findsOneWidget);
    lateCompleter.complete(PlaceEventPage(items: [secondEvent]));
    await tester.pumpAndSettle();
    expect(find.text('较早一天'), findsOneWidget);
    expect(find.text('较晚一天'), findsNothing);
  });

  testWidgets('加载更多失败保留已经展示的地点并提供重试', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await _insertEndedTrip(
      database.connection,
      'trip-more',
      DateTime.utc(2026, 9, 22),
    );
    final seedRepository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 22),
    );
    final event = await seedRepository.create(
      'trip-more',
      _eventId(3),
      _input('已经加载的地点', DateTime.utc(2026, 9, 21, 9)),
    );
    final repository = _LoadMoreFailureRepository(database.connection, event);
    await tester.pumpWidget(
      MaterialApp(
        home: PlaceTimelinePage(
          tripRepository: TripRepository(database.connection),
          eventRepository: repository,
          tripId: 'trip-more',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已经加载的地点'), findsOneWidget);
    await tester.tap(find.text('继续加载'));
    await tester.pumpAndSettle();
    expect(find.text('已经加载的地点'), findsOneWidget);
    expect(find.text('继续加载失败，点此重试'), findsOneWidget);
  });

  testWidgets('首次读取失败显示错误而非空状态并可重试', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await _insertEndedTrip(
      database.connection,
      'trip-initial-failure',
      DateTime.utc(2026, 9, 22),
    );
    final seedRepository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 22),
    );
    await seedRepository.create(
      'trip-initial-failure',
      _eventId(4),
      _input('重试后出现的地点', DateTime.utc(2026, 9, 21, 9)),
    );
    final repository = _InitialFailureRepository(database.connection);
    await tester.pumpWidget(
      MaterialApp(
        home: PlaceTimelinePage(
          tripRepository: TripRepository(database.connection),
          eventRepository: repository,
          tripId: 'trip-initial-failure',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('这一天的地点暂时没有读取成功'), findsOneWidget);
    expect(find.textContaining('还没有地点记录'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('重试后出现的地点'), findsOneWidget);
  });

  testWidgets('保存等待期间名称备忘录和评价统一禁止编辑', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final endedAt = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    await _insertEndedTrip(database.connection, 'trip-saving', endedAt);
    final repository = _ControlledSaveRepository(database.connection);
    await tester.pumpWidget(
      YixingApp(
        hasSeenOnboarding: true,
        repository: TripRepository(database.connection),
        eventRepository: repository,
        localRecordRepository: LocalRecordRepository(database.connection),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('测试旅程 trip-saving'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试旅程 trip-saving'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('查看地点时间线'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看地点时间线'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('补记这一站').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('place-name-field')), '保存中的地点');
    await tester.enterText(find.byKey(const Key('memo-field')), '提交时的备忘录');
    await tester.enterText(find.byKey(const Key('review-field')), '提交时的评价');
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    await tester.tap(find.byKey(const Key('save-place-event')));
    await tester.pump();

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('place-name-field')))
          .readOnly,
      isTrue,
    );
    expect(
      tester.widget<TextField>(find.byKey(const Key('memo-field'))).readOnly,
      isTrue,
    );
    expect(
      tester.widget<TextField>(find.byKey(const Key('review-field'))).readOnly,
      isTrue,
    );

    repository.release.complete();
    await tester.pumpAndSettle();
    final row = (await database.connection.query('place_event')).single;
    expect(row['place_name'], '保存中的地点');
    expect(row['memo'], '提交时的备忘录');
    expect(row['review'], '提交时的评价');
  });

  testWidgets('保存失败后文字恢复编辑并保留原输入', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final endedAt = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    await _insertEndedTrip(database.connection, 'trip-save-failure', endedAt);
    final repository = _ControlledSaveRepository(
      database.connection,
      failAfterRelease: true,
    );
    await tester.pumpWidget(
      YixingApp(
        hasSeenOnboarding: true,
        repository: TripRepository(database.connection),
        eventRepository: repository,
        localRecordRepository: LocalRecordRepository(database.connection),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('测试旅程 trip-save-failure'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试旅程 trip-save-failure'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('查看地点时间线'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看地点时间线'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('补记这一站').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('place-name-field')),
      '失败后保留地点',
    );
    await tester.enterText(find.byKey(const Key('memo-field')), '失败后保留备忘录');
    await tester.enterText(find.byKey(const Key('review-field')), '失败后保留评价');
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    await tester.tap(find.byKey(const Key('save-place-event')));
    await tester.pump();
    repository.release.complete();
    await tester.pumpAndSettle();

    expect(find.text('地点记录保存失败，请稍后重试'), findsWidgets);
    for (final key in const [
      Key('place-name-field'),
      Key('memo-field'),
      Key('review-field'),
    ]) {
      expect(tester.widget<TextField>(find.byKey(key)).readOnly, isFalse);
    }
    expect(find.text('失败后保留地点'), findsOneWidget);
    expect(find.text('失败后保留备忘录'), findsOneWidget);
    expect(find.text('失败后保留评价'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('memo-field')), '失败后继续编辑');
    expect(find.text('失败后继续编辑'), findsOneWidget);
    expect(await database.connection.query('place_event'), isEmpty);
  });

  testWidgets('日期往返后旧加载更多成功响应不会重复追加', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final tripRepository = TripRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 19),
    );
    final trip = await tripRepository.create('分页往返测试');
    final seed = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 23),
    );
    for (var index = 0; index < 3; index++) {
      await seed.create(
        trip.id,
        seed.newEventId(),
        PlaceEventInput(
          placeName: ['前一天', '当天第一页', '当天第二页'][index],
          category: PlaceCategory.other,
          arrivedAt: DateTime.utc(2026, 9, index == 0 ? 20 : 21, index),
        ),
      );
    }
    final repository = _DelayedMoreRepository(database.connection);
    await tester.pumpWidget(
      MaterialApp(
        home: PlaceTimelinePage(
          tripRepository: tripRepository,
          eventRepository: repository,
          tripId: trip.id,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续加载'));
    await tester.pump();
    await tester.tap(find.text('2026-09-20'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026-09-21'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续加载'));
    await tester.pumpAndSettle();
    expect(find.text('当天第二页'), findsOneWidget);

    repository.release.complete(repository.oldPage!);
    await tester.pumpAndSettle();
    expect(find.text('当天第二页'), findsOneWidget);
  });

  testWidgets('同日刷新后旧加载更多失败响应不会覆盖新列表状态', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final tripRepository = TripRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 19),
    );
    final trip = await tripRepository.create('分页同日刷新测试');
    final seed = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 23),
    );
    for (var index = 0; index < 2; index++) {
      await seed.create(
        trip.id,
        seed.newEventId(),
        PlaceEventInput(
          placeName: ['第一页', '第二页'][index],
          category: PlaceCategory.other,
          arrivedAt: DateTime.utc(2026, 9, 21, index),
        ),
      );
    }
    final repository = _DelayedMoreRepository(database.connection);
    await tester.pumpWidget(
      MaterialApp(
        home: PlaceTimelinePage(
          tripRepository: tripRepository,
          eventRepository: repository,
          tripId: trip.id,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续加载'));
    await tester.pump();
    await tester.tap(find.text('2026-09-21'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续加载'));
    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsOneWidget);

    repository.release.completeError(const PlaceEventStorageException());
    await tester.pumpAndSettle();
    expect(find.text('第二页'), findsOneWidget);
    expect(find.text('继续加载失败，点此重试'), findsNothing);
  });

  testWidgets('跨日时钟回拨时两个时间入口均提示且恢复后可继续选择', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final systemNow = DateTime.now().toUtc();
    var formNow = systemNow;
    final tripRepository = TripRepository(
      database.connection,
      clock: () => systemNow.add(const Duration(days: 2)),
    );
    final trip = await tripRepository.create('日期选择回拨测试');
    await tester.pumpWidget(
      MaterialApp(
        home: PlaceEventFormPage(
          tripRepository: tripRepository,
          eventRepository: PlaceEventRepository(database.connection),
          tripId: trip.id,
          clock: () => formNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('选择').first);
    await tester.pumpAndSettle();
    expect(find.text('设备时间早于旅程开始时间，请校正系统时间后重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('选择').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    formNow = systemNow.add(const Duration(days: 3));
    await tester.tap(find.text('选择').first);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择').last);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

final class _DelayedDateRepository extends PlaceEventRepository {
  _DelayedDateRepository(super.database, {required this.responses});

  final Map<JourneyDate, Completer<PlaceEventPage>> responses;

  @override
  Future<PlaceEventPage> listByDate(
    String tripId,
    JourneyDate date, {
    PlaceEventCursor? after,
    int pageSize = 50,
  }) => responses[date]!.future;
}

final class _LoadMoreFailureRepository extends PlaceEventRepository {
  _LoadMoreFailureRepository(super.database, this.event);

  final PlaceEvent event;

  @override
  Future<PlaceEventPage> listByDate(
    String tripId,
    JourneyDate date, {
    PlaceEventCursor? after,
    int pageSize = 50,
  }) async {
    if (after != null) throw const PlaceEventStorageException();
    return PlaceEventPage(
      items: [event],
      nextCursor: PlaceEventCursor(arrivedAt: event.arrivedAt, id: event.id),
    );
  }
}

final class _InitialFailureRepository extends PlaceEventRepository {
  _InitialFailureRepository(super.database);

  bool _failed = false;

  @override
  Future<PlaceEventPage> listByDate(
    String tripId,
    JourneyDate date, {
    PlaceEventCursor? after,
    int pageSize = 50,
  }) {
    if (!_failed) {
      _failed = true;
      throw const PlaceEventStorageException();
    }
    return super.listByDate(tripId, date, after: after, pageSize: pageSize);
  }
}

// 控制保存完成时机，放行成功时仍调用正式 SQLite repository
final class _ControlledSaveRepository extends PlaceEventRepository {
  _ControlledSaveRepository(super.database, {this.failAfterRelease = false});

  final bool failAfterRelease;
  final release = Completer<void>();

  @override
  Future<PlaceEvent> create(
    String tripId,
    String eventId,
    PlaceEventInput input,
  ) async {
    await release.future;
    if (failAfterRelease) throw const PlaceEventStorageException();
    return super.create(tripId, eventId, input);
  }
}

// 只延迟第一笔加载更多，分页内容仍来自真实 SQLite 查询
final class _DelayedMoreRepository extends PlaceEventRepository {
  _DelayedMoreRepository(super.database);

  final release = Completer<PlaceEventPage>();
  PlaceEventPage? oldPage;

  @override
  Future<PlaceEventPage> listByDate(
    String tripId,
    JourneyDate date, {
    PlaceEventCursor? after,
    int pageSize = 50,
  }) async {
    final page = await super.listByDate(
      tripId,
      date,
      after: after,
      pageSize: 1,
    );
    if (after != null && oldPage == null) {
      oldPage = page;
      return release.future;
    }
    return page;
  }
}

Future<AppDatabase> _openWidgetDatabase() => AppDatabase.open(
  factory: databaseFactoryFfiNoIsolate,
  path: inMemoryDatabasePath,
);

Future<void> _insertEndedTrip(
  Database database,
  String id,
  DateTime endedAt,
) async {
  await database.insert('trip', {
    'id': id,
    'title': '测试旅程 $id',
    'status': 'ENDED',
    'time_zone': 'Asia/Shanghai',
    'started_at': endedAt
        .subtract(const Duration(days: 3))
        .millisecondsSinceEpoch,
    'ended_at': endedAt.millisecondsSinceEpoch,
    'updated_at': endedAt.millisecondsSinceEpoch,
  });
}

PlaceEventInput _input(String name, DateTime arrivedAt) => PlaceEventInput(
  placeName: name,
  category: PlaceCategory.other,
  arrivedAt: arrivedAt,
);

String _eventId(int value) =>
    '10000000-0000-4000-8000-${value.toString().padLeft(12, '0')}';
