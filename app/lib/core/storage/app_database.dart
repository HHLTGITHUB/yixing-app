import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

/// 本地数据库版本只能向前迁移，已有数据不能通过清库升级
final class AppDatabase {
  AppDatabase._(this.connection);

  // 同一应用实例共用的连接，业务访问集中在各自 repository
  final Database connection;

  static Future<AppDatabase> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    // 测试可注入真正的 SQLite 内存库，手机使用原生插件
    final selectedFactory = factory ?? databaseFactory;
    final databasePath =
        path ??
        paths.join(await selectedFactory.getDatabasesPath(), 'yixing.db');
    final connection = await selectedFactory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: 3,
        // 迁移可能重建父表，完成后会立即校验并重新开启外键
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = OFF'),
        onCreate: (db, version) async {
          // SQLite 保存毫秒时间，网络接口统一转换为 UTC ISO 8601
          final batch = db.batch();
          batch.execute('''
            CREATE TABLE trip (
              id TEXT PRIMARY KEY,
              owner_id TEXT,
              title TEXT NOT NULL CHECK(length(title) > 0),
              status TEXT NOT NULL CHECK(status IN ('ACTIVE', 'PAUSED', 'ENDED')),
              time_zone TEXT NOT NULL,
              started_at INTEGER NOT NULL,
              ended_at INTEGER,
              version INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER,
              sync_state TEXT NOT NULL DEFAULT 'LOCAL'
            )
          ''');
          batch.execute(
            'CREATE INDEX idx_trip_started ON trip(started_at DESC, id)',
          );
          batch.execute('''
            CREATE TABLE place_event (
              id TEXT PRIMARY KEY,
              trip_id TEXT NOT NULL REFERENCES trip(id),
              place_name TEXT NOT NULL,
              category TEXT NOT NULL CHECK(category IN ('SIGHT', 'FOOD', 'STAY', 'OTHER')),
              source TEXT NOT NULL CHECK(source IN ('AUTO', 'MANUAL')),
              confirmation TEXT NOT NULL CHECK(confirmation IN ('SUGGESTED', 'CONFIRMED')),
              latitude REAL,
              longitude REAL,
              coordinate_system TEXT NOT NULL DEFAULT 'WGS84',
              arrived_at INTEGER NOT NULL,
              departed_at INTEGER,
              memo TEXT,
              review TEXT,
              version INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER,
              UNIQUE(id, trip_id)
            )
          ''');
          batch.execute(
            'CREATE INDEX idx_event_trip_time ON place_event(trip_id, arrived_at, id)',
          );
          batch.execute('''
            CREATE TABLE track_point (
              id TEXT PRIMARY KEY,
              trip_id TEXT NOT NULL REFERENCES trip(id),
              recorded_at INTEGER NOT NULL,
              latitude REAL NOT NULL CHECK(latitude BETWEEN -90 AND 90),
              longitude REAL NOT NULL CHECK(longitude BETWEEN -180 AND 180),
              accuracy_meters REAL NOT NULL CHECK(accuracy_meters >= 0),
              coordinate_system TEXT NOT NULL DEFAULT 'WGS84'
            )
          ''');
          batch.execute(
            'CREATE INDEX idx_track_trip_time ON track_point(trip_id, recorded_at, id)',
          );
          batch.execute('''
            CREATE TABLE media (
              id TEXT PRIMARY KEY,
              trip_id TEXT NOT NULL,
              event_id TEXT NOT NULL,
              media_type TEXT NOT NULL CHECK(media_type IN ('IMAGE', 'VIDEO')),
              local_path TEXT NOT NULL,
              object_key TEXT,
              byte_size INTEGER NOT NULL,
              content_type TEXT NOT NULL,
              captured_at INTEGER,
              sort_order INTEGER NOT NULL DEFAULT 0,
              version INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER,
              FOREIGN KEY(event_id, trip_id) REFERENCES place_event(id, trip_id)
            )
          ''');
          await batch.commit(noResult: true);

          // 新库没有历史冲突，同时用唯一索引和触发器保护当前旅程
          await _installOpenTripGuards(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 3) {
            await db.execute('DROP TRIGGER IF EXISTS trip_title_insert_check');
            await db.execute('DROP TRIGGER IF EXISTS trip_title_update_check');

            // v2 全新库带有无法兼容字素簇的标题 CHECK，需要原样重建父表
            final tripSchema = await db.query(
              'sqlite_master',
              columns: ['sql'],
              where: "type = 'table' AND name = 'trip'",
              limit: 1,
            );
            final createSql = tripSchema.single['sql'] as String;
            if (createSql.contains('length(trim(title)) BETWEEN 1 AND 120')) {
              await _rebuildTripWithoutTitleLimit(db);
            }

            // 旧旅程的状态和时间保持原样，只约束迁移后的新写入
            await _installOpenTripGuards(db);

            final foreignKeyErrors = await db.rawQuery(
              'PRAGMA foreign_key_check',
            );
            if (foreignKeyErrors.isNotEmpty) {
              throw StateError('数据库迁移后外键校验失败');
            }
          }
        },
        onOpen: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    return AppDatabase._(connection);
  }

  Future<void> close() => connection.close();

  /// 安装未结束旅程约束，历史冲突存在时保留原数据并阻止新增冲突
  static Future<void> _installOpenTripGuards(Database db) async {
    await db.execute('DROP TRIGGER IF EXISTS trip_single_open_insert');
    await db.execute('DROP TRIGGER IF EXISTS trip_single_open_update');

    final openTripCount = Sqflite.firstIntValue(
      await db.rawQuery('''
        SELECT COUNT(*)
        FROM trip
        WHERE status IN ('ACTIVE', 'PAUSED') AND deleted_at IS NULL
      '''),
    )!;
    if (openTripCount <= 1) {
      await db.execute('''
        CREATE UNIQUE INDEX IF NOT EXISTS idx_trip_single_open ON trip (
          CASE WHEN status IN ('ACTIVE', 'PAUSED') AND deleted_at IS NULL THEN 1 END
        )
      ''');
    }

    await db.execute('''
      CREATE TRIGGER trip_single_open_insert
      BEFORE INSERT ON trip
      WHEN NEW.status IN ('ACTIVE', 'PAUSED')
        AND NEW.deleted_at IS NULL
        AND EXISTS (
          SELECT 1 FROM trip
          WHERE status IN ('ACTIVE', 'PAUSED') AND deleted_at IS NULL
        )
      BEGIN
        SELECT RAISE(ABORT, '已有未结束旅程');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER trip_single_open_update
      BEFORE UPDATE OF status, deleted_at ON trip
      WHEN NEW.status IN ('ACTIVE', 'PAUSED')
        AND NEW.deleted_at IS NULL
        AND NOT (
          OLD.status IN ('ACTIVE', 'PAUSED') AND OLD.deleted_at IS NULL
        )
        AND EXISTS (
          SELECT 1 FROM trip
          WHERE id <> OLD.id
            AND status IN ('ACTIVE', 'PAUSED')
            AND deleted_at IS NULL
        )
      BEGIN
        SELECT RAISE(ABORT, '已有未结束旅程');
      END
    ''');
  }

  /// 重建 v2 旅程表，移除 SQLite 无法按用户可见字符计算的长度上限
  static Future<void> _rebuildTripWithoutTitleLimit(Database db) async {
    await db.execute('DROP INDEX IF EXISTS idx_trip_single_open');
    await db.execute('DROP INDEX IF EXISTS idx_trip_started');
    await db.execute('''
      CREATE TABLE trip_v3 (
        id TEXT PRIMARY KEY,
        owner_id TEXT,
        title TEXT NOT NULL CHECK(length(title) > 0),
        status TEXT NOT NULL CHECK(status IN ('ACTIVE', 'PAUSED', 'ENDED')),
        time_zone TEXT NOT NULL,
        started_at INTEGER NOT NULL,
        ended_at INTEGER,
        version INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_state TEXT NOT NULL DEFAULT 'LOCAL'
      )
    ''');
    await db.execute('''
      INSERT INTO trip_v3 (
        id, owner_id, title, status, time_zone, started_at, ended_at,
        version, updated_at, deleted_at, sync_state
      )
      SELECT
        id, owner_id, title, status, time_zone, started_at, ended_at,
        version, updated_at, deleted_at, sync_state
      FROM trip
    ''');
    await db.execute('DROP TABLE trip');
    await db.execute('ALTER TABLE trip_v3 RENAME TO trip');
    await db.execute(
      'CREATE INDEX idx_trip_started ON trip(started_at DESC, id)',
    );
  }
}
