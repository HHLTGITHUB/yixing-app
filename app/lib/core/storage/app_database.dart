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
        version: 2,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          // SQLite 保存毫秒时间，网络接口统一转换为 UTC ISO 8601
          final batch = db.batch();
          batch.execute('''
            CREATE TABLE trip (
              id TEXT PRIMARY KEY,
              owner_id TEXT,
              title TEXT NOT NULL,
              status TEXT NOT NULL CHECK(status IN ('ACTIVE', 'PAUSED', 'ENDED')),
              time_zone TEXT NOT NULL,
              started_at INTEGER NOT NULL,
              ended_at INTEGER,
              version INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER,
              sync_state TEXT NOT NULL DEFAULT 'LOCAL',
              CHECK(length(trim(title)) BETWEEN 1 AND 120)
            )
          ''');
          batch.execute(
            'CREATE INDEX idx_trip_started ON trip(started_at DESC, id)',
          );
          batch.execute('''
            CREATE UNIQUE INDEX idx_trip_single_open ON trip (
              CASE WHEN status IN ('ACTIVE', 'PAUSED') AND deleted_at IS NULL THEN 1 END
            )
          ''');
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
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            // 旧版已结束记录补齐摘要需要的结束时间
            await db.execute('''
              UPDATE trip
              SET ended_at = updated_at
              WHERE status = 'ENDED' AND ended_at IS NULL
            ''');
            // 旧库若存在多段未结束旅程，保留最新一段，其余记录结束后再加唯一约束
            final openTrips = await db.query(
              'trip',
              columns: ['id', 'started_at', 'updated_at'],
              where: "status IN ('ACTIVE', 'PAUSED') AND deleted_at IS NULL",
              orderBy: 'updated_at DESC, started_at DESC, id',
            );
            for (final row in openTrips.skip(1)) {
              await db.update(
                'trip',
                {
                  'status': 'ENDED',
                  'ended_at': row['updated_at'] ?? row['started_at'],
                  'updated_at': row['updated_at'] ?? row['started_at'],
                },
                where: 'id = ?',
                whereArgs: [row['id']],
              );
            }
            await db.execute('''
              CREATE UNIQUE INDEX idx_trip_single_open ON trip (
                CASE WHEN status IN ('ACTIVE', 'PAUSED') AND deleted_at IS NULL THEN 1 END
              )
            ''');
            await db.execute('''
              CREATE TRIGGER trip_title_insert_check
              BEFORE INSERT ON trip
              WHEN length(trim(NEW.title)) NOT BETWEEN 1 AND 120
              BEGIN
                SELECT RAISE(ABORT, '旅程名称长度不合法');
              END
            ''');
            await db.execute('''
              CREATE TRIGGER trip_title_update_check
              BEFORE UPDATE OF title ON trip
              WHEN length(trim(NEW.title)) NOT BETWEEN 1 AND 120
              BEGIN
                SELECT RAISE(ABORT, '旅程名称长度不合法');
              END
            ''');
          }
        },
      ),
    );
    return AppDatabase._(connection);
  }

  Future<void> close() => connection.close();
}
