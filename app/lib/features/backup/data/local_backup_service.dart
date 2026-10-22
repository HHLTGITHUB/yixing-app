import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';

import '../../../core/storage/app_database.dart';
import '../../../core/utils/uuid_v4.dart';
import '../../media/data/media_file_access.dart';
import '../../media/data/media_picker_gate.dart';
import 'backup_record_validation.dart';
import 'restore_directory_claim.dart';

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class BackupCancellation {
  bool cancelled = false;
  void check() {
    if (cancelled) throw const BackupException('已取消，未导出备份');
  }
}

class BackupSelection {
  const BackupSelection(
    this.tripIds, {
    this.photos = false,
    this.videos = false,
  });
  final Set<String> tripIds;
  final bool photos;
  final bool videos;
}

class BackupArtifact {
  const BackupArtifact(this.file, this.manifest, this.sha256Hex);
  final File file;
  final Map<String, dynamic> manifest;
  final String sha256Hex;
}

/// 顺序容器不解压任何路径，所有限额在分配内存和写入前检查
class BackupContainer {
  static const magic = 'YIXING_BACKUP_1';
  static const maxHeader = 4 * 1024 * 1024;
  static const maxLine = 128 * 1024;
  static const maxEntries = 10000;
  static const maxRecords = 1000000;
  static const maxBytes = 20 * 1024 * 1024 * 1024;

  static Future<String> hash(
    File file, {
    BackupCancellation? cancellation,
  }) async {
    final sink = _DigestSink();
    final hashing = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      cancellation?.check();
      hashing.add(chunk);
    }
    hashing.close();
    return sink.value.toString();
  }

  static Future<List<int>> _line(RandomAccessFile input, int limit) async {
    final bytes = <int>[];
    while (true) {
      final start = await input.position();
      final chunk = await input.read(4096);
      if (chunk.isEmpty) throw const BackupException('备份已截断');
      final end = chunk.indexOf(10);
      final used = end < 0 ? chunk.length : end;
      if (bytes.length + used > limit) throw const BackupException('备份清单超限');
      bytes.addAll(chunk.take(used));
      if (end >= 0) {
        await input.setPosition(start + end + 1);
        return bytes;
      }
    }
  }

  /// 校验源文件；可选回调只收到已批准的名字，调用方不使用归档路径落盘
  static Future<Map<String, dynamic>> read(
    File file, {
    BackupCancellation? cancellation,
    Future<File> Function(String name)? extractTo,
  }) async {
    final input = await file.open();
    try {
      if (utf8.decode(await _line(input, 64)) != magic) {
        throw const BackupException('备份格式或版本不支持');
      }
      final digest = utf8.decode(await _line(input, 64));
      final header = await _line(input, maxHeader);
      if (sha256.convert(header).toString() != digest) {
        throw const BackupException('备份清单校验失败');
      }
      final manifest = jsonDecode(utf8.decode(header)) as Map<String, dynamic>;
      if (manifest['formatVersion'] != 1 ||
          manifest['schemaVersion'] != 7 ||
          manifest['encrypted'] != false) {
        throw const BackupException('备份版本不支持');
      }
      final entries = manifest['entries'] as List<dynamic>;
      if (entries.isEmpty ||
          entries.length > maxEntries ||
          manifest['recordCount'] is! int ||
          (manifest['recordCount'] as int) < 0 ||
          (manifest['recordCount'] as int) > maxRecords) {
        throw const BackupException('备份条目或记录数量超限');
      }
      final names = <String>{};
      var total = 0;
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i] as Map<String, dynamic>;
        final name = entry['name'] as String;
        final size = entry['size'] as int;
        final hash = entry['sha256'] as String;
        if ((i == 0
                ? name != 'records.ndjson'
                : !RegExp(
                    r'^media/[0-9]{6}\.(jpg|jpeg|png|webp|gif|mp4)$',
                  ).hasMatch(name)) ||
            !names.add(name.toLowerCase()) ||
            size < 0 ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
          throw const BackupException('备份含非法或重复文件条目');
        }
        total += size;
        if (total > maxBytes) throw const BackupException('备份容量超限');
      }
      if (total != manifest['payloadBytes'] ||
          await input.length() != await input.position() + total) {
        throw const BackupException('备份大小不符或已截断');
      }
      for (final value in entries) {
        cancellation?.check();
        final entry = value as Map<String, dynamic>;
        final sink = _DigestSink();
        final hashing = sha256.startChunkedConversion(sink);
        RandomAccessFile? output;
        try {
          if (extractTo != null) {
            final target = await extractTo(entry['name'] as String);
            await target.create(exclusive: true);
            output = await target.open(mode: FileMode.writeOnly);
          }
          var remaining = entry['size'] as int;
          while (remaining > 0) {
            cancellation?.check();
            final chunk = await input.read(
              remaining > 65536 ? 65536 : remaining,
            );
            if (chunk.isEmpty) throw const BackupException('备份已截断');
            remaining -= chunk.length;
            hashing.add(chunk);
            await output?.writeFrom(chunk);
          }
          hashing.close();
          if (sink.value.toString() != entry['sha256']) {
            throw const BackupException('备份文件哈希不符');
          }
          await output?.flush();
        } finally {
          await output?.close();
        }
      }
      return manifest;
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException('备份无法读取、已损坏或结构无效');
    } finally {
      await input.close();
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// 元数据事务与媒体复制分离，共用导入门禁与 E05 路径读取占用
class LocalBackupService {
  LocalBackupService({
    required this.database,
    required this.pickerGate,
    required this.workspaceDirectory,
  });
  final Database database;
  final MediaPickerGate pickerGate;
  final Future<Directory> Function() workspaceDirectory;
  final Set<String> _prepared = {};

  /// 交接结束只释放本实例生成的两个准备文件，不扫描媒体或未知历史现场
  Future<void> discard(BackupArtifact artifact) async {
    if (!_prepared.remove(artifact.file.path)) return;
    await _releasePrepared(artifact.file.parent);
  }

  Future<void> _releasePrepared(Directory operation) async {
    try {
      for (final name in ['backup.yxb', 'records.ndjson']) {
        final file = File(paths.join(operation.path, name));
        if (await FileSystemEntity.type(file.path, followLinks: false) ==
            FileSystemEntityType.file) {
          await file.delete();
        }
      }
      await File(paths.join(operation.path, 'operation.json')).writeAsString(
        jsonEncode({'kind': 'backup-v1', 'state': 'released'}),
        flush: true,
      );
    } catch (_) {
      /* 保留已标识现场，下次重新生成，不误删未知文件 */
    }
  }

  Future<List<Map<String, Object?>>> candidates() => database.query(
    'trip',
    columns: ['id', 'title', 'status'],
    where: 'deleted_at IS NULL',
    orderBy: 'started_at DESC, id',
  );

  Future<BackupArtifact> create(
    BackupSelection selection, {
    BackupCancellation? cancellation,
    void Function(String message)? progress,
  }) async {
    if (selection.tripIds.isEmpty) throw const BackupException('请至少选择一个已结束旅程');
    if (selection.tripIds.length > 500) {
      throw const BackupException('每批最多选择 500 个旅程');
    }
    if (!pickerGate.acquire()) {
      throw const BackupException('媒体导入、清理或备份正在处理，请稍后重试');
    }
    final releases = <void Function()>[];
    RandomAccessFile? records;
    Directory? operation;
    var ready = false;
    try {
      for (final suffix in ['image-import', 'video-import']) {
        for (final ext in ['', '.tmp']) {
          final path = '${database.path}.$suffix$ext';
          if (await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.notFound) {
            throw const BackupException('尚有未结算的媒体导入，请先恢复导入后重试');
          }
        }
      }
      final root = await workspaceDirectory();
      await root.create(recursive: true);
      operation = Directory(paths.join(root.path, newUuidV4()));
      await operation.create();
      await File(paths.join(operation.path, 'operation.json')).writeAsString(
        jsonEncode({'kind': 'backup-v1', 'state': 'preparing'}),
        flush: true,
      );
      final metadata = File(paths.join(operation.path, 'records.ndjson'));
      records = await metadata.open(mode: FileMode.writeOnly);
      final files = <String, File>{'records.ndjson': metadata};
      var recordCount = 0;
      var excludedCovers = 0;
      final ids = selection.tripIds.toList()..sort();
      final marks = List.filled(ids.length, '?').join(',');
      // 事务只写小块元数据，媒体原件在这里登记占用后于事务外读取
      await database.transaction((tx) async {
        // 导出的字段也须符合恢复端相同的 v7 和领域读取边界
        final validation = await BackupRecordValidation.load(tx);
        final trips = await tx.query(
          'trip',
          where: 'id IN ($marks)',
          whereArgs: ids,
        );
        if (trips.length != ids.length ||
            trips.any(
              (r) => r['deleted_at'] != null || r['status'] != 'ENDED',
            )) {
          throw const BackupException('仅支持未删除的已结束旅程，请刷新选择');
        }
        final invalidSegments = await tx.rawQuery(
          '''SELECT p.id FROM track_point p
          LEFT JOIN tracking_segment s ON p.segment_id=s.id
          WHERE p.trip_id IN ($marks) AND p.segment_id IS NOT NULL
          AND (s.id IS NULL OR s.trip_id<>p.trip_id) LIMIT 1''',
          ids,
        );
        if (invalidSegments.isNotEmpty) {
          throw const BackupException('轨迹分段关联无效，请先修复记录再备份');
        }
        final includedImages = <String>{};
        for (final table in [
          'trip',
          'place_event',
          'tracking_segment',
          'track_point',
          'media',
          'trip_cover',
        ]) {
          int? cursor;
          while (true) {
            cancellation?.check();
            final tripKey = table == 'trip' ? 'id' : 'trip_id';
            // 事务内只用非空 rowid 推进，坏业务 ID 也必须到达校验，内部游标不入包
            final rows = await tx.rawQuery(
              '''SELECT rowid AS __backup_rowid, * FROM $table
              WHERE $tripKey IN ($marks) ${cursor == null ? '' : 'AND rowid > ?'}
              ${['place_event', 'media'].contains(table) ? 'AND deleted_at IS NULL' : ''}
              ORDER BY rowid LIMIT 256''',
              [...ids, ?cursor],
            );
            if (rows.isEmpty) break;
            for (final original in rows) {
              cursor = original['__backup_rowid'] as int;
              final row = Map<String, Object?>.from(original);
              row.remove('__backup_rowid');
              if (table == 'trip') {
                row['owner_id'] = null;
                row['sync_state'] = 'LOCAL';
              }
              if (table == 'media') {
                if ((row['media_type'] == 'IMAGE' && !selection.photos) ||
                    (row['media_type'] == 'VIDEO' && !selection.videos)) {
                  continue;
                }
                final parent = await tx.query(
                  'place_event',
                  columns: ['id', 'deleted_at'],
                  where: 'id = ? AND trip_id = ?',
                  whereArgs: [row['event_id'], row['trip_id']],
                );
                if (parent.isEmpty) {
                  throw const BackupException('媒体的地点关联无效，未导出');
                }
                if (parent.single['deleted_at'] != null) continue;
                final source = File(row['local_path'] as String);
                releases.add(MediaFileAccess.use(source.path));
                final canonical = await source.resolveSymbolicLinks();
                releases.add(MediaFileAccess.use(canonical));
                final ext = paths.extension(source.path).toLowerCase();
                if (![
                      '.jpg',
                      '.jpeg',
                      '.png',
                      '.webp',
                      '.gif',
                      '.mp4',
                    ].contains(ext) ||
                    (row['media_type'] == 'VIDEO'
                        ? ext != '.mp4'
                        : ext == '.mp4')) {
                  throw const BackupException('媒体文件类型不支持');
                }
                final name =
                    'media/${files.length.toString().padLeft(6, '0')}$ext';
                files[name] = source;
                if (files.length > BackupContainer.maxEntries) {
                  throw const BackupException('备份文件数量超限');
                }
                row['local_path'] = name;
                row['object_key'] = null;
              }
              if (table == 'trip_cover' &&
                  !includedImages.contains(row['media_id'])) {
                excludedCovers++;
                continue;
              }
              validation.validate(table, row);
              if (table == 'media' && row['media_type'] == 'IMAGE') {
                includedImages.add(row['id'] as String);
              }
              final line = utf8.encode(
                '${jsonEncode({'table': table, 'row': row})}\n',
              );
              if (line.length > BackupContainer.maxLine) {
                throw const BackupException('单条记录过大');
              }
              await records!.writeFrom(line);
              recordCount++;
              if (recordCount > BackupContainer.maxRecords ||
                  await records.position() > BackupContainer.maxBytes) {
                throw const BackupException('备份记录容量超限');
              }
            }
          }
        }
      });
      await records.flush();
      await records.close();
      records = null;
      final entries = <Map<String, Object?>>[];
      var total = 0;
      for (final entry in files.entries) {
        cancellation?.check();
        final size = await entry.value.length();
        total += size;
        if (total > BackupContainer.maxBytes) {
          throw const BackupException('备份容量超限');
        }
        progress?.call('正在校验 ${entries.length + 1}/${files.length} 个文件');
        entries.add({
          'name': entry.key,
          'size': size,
          'sha256': await BackupContainer.hash(
            entry.value,
            cancellation: cancellation,
          ),
        });
      }
      final manifest = <String, dynamic>{
        'formatVersion': 1,
        'schemaVersion': 7,
        'encrypted': false,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'tripIds': ids,
        'photos': selection.photos,
        'videos': selection.videos,
        'recordCount': recordCount,
        'payloadBytes': total,
        'excludedCovers': excludedCovers,
        'entries': entries,
      };
      final header = utf8.encode(jsonEncode(manifest));
      if (header.length > BackupContainer.maxHeader) {
        throw const BackupException('备份清单超限');
      }
      final file = File(paths.join(operation.path, 'backup.yxb'));
      final output = await file.open(mode: FileMode.writeOnly);
      try {
        await output.writeFrom(
          utf8.encode('${BackupContainer.magic}\n${sha256.convert(header)}\n'),
        );
        await output.writeFrom([...header, 10]);
        for (final entry in files.entries) {
          progress?.call('正在打包 ${entry.key}');
          final expected =
              entries.firstWhere((e) => e['name'] == entry.key)['size'] as int;
          var written = 0;
          await for (final chunk in entry.value.openRead()) {
            cancellation?.check();
            written += chunk.length;
            if (written > expected) {
              throw const BackupException('源文件在备份时改变，未导出');
            }
            await output.writeFrom(chunk);
          }
        }
        await output.flush();
      } finally {
        await output.close();
      }
      await BackupContainer.read(file, cancellation: cancellation);
      // 对照快照核对原件大小，生成部分内容不得当完整成功
      await _verifyMediaSizes(files, entries);
      await File(paths.join(operation.path, 'operation.json')).writeAsString(
        jsonEncode({'kind': 'backup-v1', 'state': 'ready'}),
        flush: true,
      );
      final artifact = BackupArtifact(
        file,
        manifest,
        await BackupContainer.hash(file, cancellation: cancellation),
      );
      _prepared.add(file.path);
      ready = true;
      return artifact;
    } on BackupException {
      rethrow;
    } on FormatException {
      throw const BackupException('备份记录无效，未导出；请检查所选旅程内容后重试');
    } catch (_) {
      throw const BackupException('备份失败：素材缺失、不可读取或存储空间不足；未导出');
    } finally {
      try {
        await records?.close();
        if (!ready && operation != null) await _releasePrepared(operation);
      } finally {
        for (final release in releases.reversed) {
          release();
        }
        pickerGate.release();
      }
    }
  }

  // 对快照中的 byte_size 做独立核对，避免将已有截断媒体打包为完整备份
  Future<void> _verifyMediaSizes(
    Map<String, File> files,
    List<Map<String, Object?>> entries,
  ) async {
    await for (final line
        in files['records.ndjson']!
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      final record = jsonDecode(line) as Map<String, dynamic>;
      if (record['table'] != 'media') continue;
      final row = record['row'] as Map<String, dynamic>;
      if (entries.firstWhere((e) => e['name'] == row['local_path'])['size'] !=
          row['byte_size']) {
        throw const BackupException('媒体大小与记录不符，未导出');
      }
    }
  }
}

/// 只在全新目录中恢复，操作日志先于文件和数据库，失败现场不会被误当完成结果
class IsolatedBackupRestore {
  IsolatedBackupRestore({this.factory});
  final DatabaseFactory? factory;
  static final Set<String> _active = {};

  Future<AppDatabase> restore(
    File archive,
    Directory target, {
    BackupCancellation? cancellation,
    Future<void> Function(String stage)? checkpoint,
  }) async {
    final key = paths.normalize(paths.absolute(target.path)).toLowerCase();
    if (!_active.add(key)) throw const BackupException('恢复目标正在使用');
    AppDatabase? database;
    RestoreDirectoryClaim? claim;
    try {
      await _checkTarget(target);
      claim = await RestoreDirectoryClaim.prepare(target);
      // 在新目录创建前完成容器校验，无效输入不能触碰已有数据
      final manifest = await BackupContainer.read(
        archive,
        cancellation: cancellation,
      );
      claim.acquire();
      claim.writeJournal('preparing');
      final mapped = <String, String>{};
      await BackupContainer.read(
        archive,
        cancellation: cancellation,
        extractTo: (name) async {
          claim!.verify();
          if (name == 'records.ndjson') {
            return File(paths.join(target.path, name));
          }
          final ext = paths.extension(name);
          final directory = claim.mediaDirectory(ext == '.mp4');
          final file = File(paths.join(directory.path, '${newUuidV4()}$ext'));
          mapped[name] = file.path;
          return file;
        },
      );
      await checkpoint?.call('files');
      claim.verify();
      final databaseFile = File(paths.join(target.path, 'yixing.db'));
      // 根目录归属不代表后来出现的数据库归属，不能打开未知库或它的 SQLite 辅助文件
      for (final suffix in ['', '-wal', '-shm', '-journal']) {
        if (FileSystemEntity.typeSync(
              '${databaseFile.path}$suffix',
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound) {
          throw const BackupException('恢复数据库目标已出现，不能覆盖未知文件；请用新目录重试');
        }
      }
      databaseFile.createSync(exclusive: true);
      database = await AppDatabase.open(
        factory: factory,
        // SQLite Windows 后端也需要扩展路径，不能只让目录认领支持长路径
        path: RestoreDirectoryClaim.nativePath(databaseFile.path),
      );
      final db = database.connection;
      // 复用导出的列类型校验，在 SQLite 转换类型之前验证原始输入
      final validation = await BackupRecordValidation.load(db);
      const tables = BackupRecordValidation.tables;
      var count = 0;
      final usedFiles = <String>{};
      var tableOrder = 0;
      await db.transaction((tx) async {
        await for (final line in _recordLines(
          File(paths.join(target.path, 'records.ndjson')),
        )) {
          cancellation?.check();
          final value = jsonDecode(line) as Map<String, dynamic>;
          final table = value['table'] as String;
          final row = Map<String, Object?>.from(value['row'] as Map);
          final order = tables.indexOf(table);
          if (order < tableOrder || row['deleted_at'] != null) {
            throw const BackupException('备份含非法业务记录或删除内容');
          }
          validation.validate(table, row);
          tableOrder = order;
          if (table == 'trip' &&
              (row['status'] != 'ENDED' ||
                  row['owner_id'] != null ||
                  row['sync_state'] != 'LOCAL')) {
            throw const BackupException('备份包含不支持的旅程状态');
          }
          if (table == 'media') {
            final name = row['local_path'] as String;
            final local = mapped[name];
            if (local == null ||
                !usedFiles.add(name) ||
                row['object_key'] != null ||
                (row['media_type'] == 'IMAGE'
                    ? manifest['photos'] != true ||
                          paths.extension(name) == '.mp4'
                    : row['media_type'] != 'VIDEO' ||
                          manifest['videos'] != true ||
                          paths.extension(name) != '.mp4') ||
                await File(local).length() != row['byte_size']) {
              throw const BackupException('媒体映射、选择范围或大小无效');
            }
            row['local_path'] = local;
          }
          await tx.insert(
            table,
            row,
            conflictAlgorithm: ConflictAlgorithm.abort,
          );
          count++;
          if (count > BackupContainer.maxRecords) {
            throw const BackupException('备份记录数量超限');
          }
        }
        if (count != manifest['recordCount'] ||
            usedFiles.length != mapped.length ||
            (await tx.rawQuery('PRAGMA foreign_key_check')).isNotEmpty ||
            (await tx.rawQuery(
              '''SELECT p.id FROM track_point p JOIN tracking_segment s ON s.id=p.segment_id
              WHERE p.trip_id<>s.trip_id LIMIT 1''',
            )).isNotEmpty ||
            (await tx.rawQuery(
              '''SELECT c.trip_id FROM trip_cover c JOIN media m ON c.media_id=m.id
              WHERE m.media_type<>'IMAGE' LIMIT 1''',
            )).isNotEmpty) {
          throw const BackupException('备份记录数量或实体关联无效');
        }
        final actualIds = (await tx.query(
          'trip',
          columns: ['id'],
        )).map((r) => r['id']).toSet();
        final declaredList = manifest['tripIds'] as List;
        final declaredIds = declaredList.toSet();
        if (actualIds.length != declaredIds.length ||
            declaredList.length != declaredIds.length ||
            !actualIds.containsAll(declaredIds)) {
          throw const BackupException('旅程范围与清单不符');
        }
        await checkpoint?.call('beforeCommit');
        claim!.verify();
        cancellation?.check();
      });
      await checkpoint?.call('committed');
      claim.writeJournal('complete');
      return database;
    } catch (error) {
      await database?.close();
      if (claim?.owned ?? false) {
        try {
          claim!.writeJournal('failed');
        } catch (_) {
          /* 日志写失败时保留 preparing 现场，不删除恢复依据 */
        }
      }
      if (error is BackupException) rethrow;
      throw const BackupException('隔离恢复失败：记录损坏、ID 冲突或写入失败；请保留现场并用新目录重试');
    } finally {
      claim?.release();
      _active.remove(key);
    }
  }

  Future<void> _checkTarget(Directory target) async {
    if (!paths.isAbsolute(target.path) ||
        paths.normalize(target.path) != target.path ||
        await FileSystemEntity.type(target.path, followLinks: false) !=
            FileSystemEntityType.notFound ||
        !await target.parent.exists()) {
      throw const BackupException('恢复只允许不存在的新目录，不能覆盖或重复恢复');
    }
    RestoreDirectoryClaim.checkTree(target.parent);
  }

  /// 字节限额先于 UTF-8 解码，超长单行不能让 LineSplitter 无限分配
  Stream<String> _recordLines(File file) async* {
    var pending = <int>[];
    await for (final chunk in file.openRead()) {
      for (final byte in chunk) {
        if (byte == 10) {
          yield utf8.decode(pending);
          pending = <int>[];
        } else {
          if (pending.length >= BackupContainer.maxLine) {
            throw const BackupException('单条记录超限');
          }
          pending.add(byte);
        }
      }
    }
    if (pending.isNotEmpty) throw const BackupException('元数据行已截断');
  }
}
