import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

/// 本地数据库版本只能向前迁移，已有数据不能通过清库升级
final class AppDatabase {
  AppDatabase._(this.connection, this.path);

  // 同一应用实例共用的连接，业务访问集中在各自 repository
  final Database connection;
  final String path;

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
        version: 7,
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
              coordinate_system TEXT NOT NULL DEFAULT 'WGS84',
              segment_id TEXT REFERENCES tracking_segment(id)
            )
          ''');
          batch.execute(
            'CREATE INDEX idx_track_trip_time ON track_point(trip_id, recorded_at, id)',
          );
          batch.execute('''
            CREATE TABLE tracking_session (
              trip_id TEXT PRIMARY KEY REFERENCES trip(id),
              enabled INTEGER NOT NULL CHECK(enabled IN (0, 1)),
              state TEXT NOT NULL CHECK(state IN ('STARTING', 'RECORDING', 'PAUSED', 'INTERRUPTED', 'ENDED')),
              current_segment_id TEXT,
              error TEXT,
              updated_at INTEGER NOT NULL
            )
          ''');
          batch.execute('''
            CREATE TABLE tracking_segment (
              id TEXT PRIMARY KEY,
              trip_id TEXT NOT NULL REFERENCES trip(id),
              started_at INTEGER NOT NULL,
              ended_at INTEGER,
              end_reason TEXT
            )
          ''');
          batch.execute(
            'CREATE INDEX idx_segment_trip ON tracking_segment(trip_id, started_at)',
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

          await _addVideoMetadata(db);
          await _addHistoryMetadata(db);
          await _addCityMetadata(db);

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
          if (oldVersion < 4) {
            await db.execute('''
              CREATE TABLE tracking_session (
                trip_id TEXT PRIMARY KEY REFERENCES trip(id),
                enabled INTEGER NOT NULL CHECK(enabled IN (0, 1)),
                state TEXT NOT NULL CHECK(state IN ('STARTING', 'RECORDING', 'PAUSED', 'INTERRUPTED', 'ENDED')),
                current_segment_id TEXT,
                error TEXT,
                updated_at INTEGER NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE tracking_segment (
                id TEXT PRIMARY KEY,
                trip_id TEXT NOT NULL REFERENCES trip(id),
                started_at INTEGER NOT NULL,
                ended_at INTEGER,
                end_reason TEXT
              )
            ''');
            await db.execute(
              'CREATE INDEX idx_segment_trip ON tracking_segment(trip_id, started_at)',
            );
            final oldTrackTable = await db.rawQuery("""
              SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'track_point'
            """);
            if (oldTrackTable.isEmpty) {
              // 早期 v1/v2 库可以没有轨迹表，补建而不触碰已有旅程和地点
              await db.execute('''
                CREATE TABLE track_point (
                  id TEXT PRIMARY KEY,
                  trip_id TEXT NOT NULL REFERENCES trip(id),
                  recorded_at INTEGER NOT NULL,
                  latitude REAL NOT NULL CHECK(latitude BETWEEN -90 AND 90),
                  longitude REAL NOT NULL CHECK(longitude BETWEEN -180 AND 180),
                  accuracy_meters REAL NOT NULL CHECK(accuracy_meters >= 0),
                  coordinate_system TEXT NOT NULL DEFAULT 'WGS84',
                  segment_id TEXT REFERENCES tracking_segment(id)
                )
              ''');
              await db.execute(
                'CREATE INDEX idx_track_trip_time ON track_point(trip_id, recorded_at, id)',
              );
            } else {
              await db.execute(
                'ALTER TABLE track_point ADD COLUMN segment_id TEXT REFERENCES tracking_segment(id)',
              );
            }
            final errors = await db.rawQuery('PRAGMA foreign_key_check');
            if (errors.isNotEmpty) throw StateError('数据库迁移后外键校验失败');
          }
          if (oldVersion < 5) await _addVideoMetadata(db);
          if (oldVersion < 6) await _addHistoryMetadata(db);
          if (oldVersion < 7) await _addCityMetadata(db);
        },
        onOpen: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    return AppDatabase._(connection, databasePath);
  }

  /// v5 只追加可空视频字段，原照片、轨迹、事件和排序值原样保留
  static Future<void> _addVideoMetadata(Database db) async {
    // 早期旅程库尚无媒体表，补建空表后追加字段，不清理任何原有数据
    final tables = await db.query(
      'sqlite_master',
      columns: ['name'],
      where: "type = 'table' AND name = 'media'",
    );
    if (tables.isEmpty) {
      await db.execute('''CREATE TABLE media (
        id TEXT PRIMARY KEY, trip_id TEXT NOT NULL, event_id TEXT NOT NULL,
        media_type TEXT NOT NULL CHECK(media_type IN ('IMAGE', 'VIDEO')),
        local_path TEXT NOT NULL, object_key TEXT, byte_size INTEGER NOT NULL,
        content_type TEXT NOT NULL, captured_at INTEGER,
        sort_order INTEGER NOT NULL DEFAULT 0, version INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL, deleted_at INTEGER,
        FOREIGN KEY(event_id, trip_id) REFERENCES place_event(id, trip_id)
      )''');
    }
    // v3 试验库的媒体列较少，只补缺失的通用列，不回写原照片或时间
    final mediaColumns = (await db.rawQuery(
      'PRAGMA table_info(media)',
    )).map((row) => row['name']).toSet();
    for (final entry in <String, String>{
      'object_key': 'TEXT',
      'captured_at': 'INTEGER',
      'sort_order': 'INTEGER NOT NULL DEFAULT 0',
      'version': 'INTEGER NOT NULL DEFAULT 0',
      'updated_at': 'INTEGER NOT NULL DEFAULT 0',
      'deleted_at': 'INTEGER',
    }.entries) {
      if (!mediaColumns.contains(entry.key)) {
        await db.execute(
          'ALTER TABLE media ADD COLUMN ${entry.key} ${entry.value}',
        );
      }
    }
    for (final column in [
      'duration_ms',
      'video_width',
      'video_height',
      'video_rotation',
    ]) {
      await db.execute('ALTER TABLE media ADD COLUMN $column INTEGER');
    }
    await db.execute('ALTER TABLE media ADD COLUMN video_codec TEXT');
    await db.execute(
      'CREATE INDEX idx_media_event_type ON media(trip_id, event_id, media_type, deleted_at, sort_order, id)',
    );
  }

  Future<void> close() => connection.close();

  /// 主 Agent 确认的 v7 只追加可空手动城市，旧数据与时间戳不回填
  static Future<void> _addCityMetadata(Database db) async {
    await db.execute('ALTER TABLE trip ADD COLUMN city_name TEXT');
    await db.execute('''
      CREATE INDEX idx_trip_city_history ON trip(city_name, started_at DESC, id)
      WHERE deleted_at IS NULL
    ''');
  }

  /// v6 只新增封面关联和有效历史索引，不回填或改写旧行
  static Future<void> _addHistoryMetadata(Database db) async {
    await db.execute(
      'CREATE UNIQUE INDEX idx_media_trip_identity ON media(id, trip_id)',
    );
    await db.execute('''
      CREATE TABLE trip_cover (
        trip_id TEXT PRIMARY KEY REFERENCES trip(id),
        media_id TEXT NOT NULL,
        FOREIGN KEY(media_id, trip_id) REFERENCES media(id, trip_id)
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_trip_history ON trip(started_at DESC, id)
      WHERE deleted_at IS NULL
    ''');
    await db.execute('''
      CREATE INDEX idx_event_history ON place_event(trip_id, category, id)
      WHERE deleted_at IS NULL
    ''');
    final errors = await db.rawQuery('PRAGMA foreign_key_check');
    if (errors.isNotEmpty) throw StateError('历史页迁移后外键校验失败');
  }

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
