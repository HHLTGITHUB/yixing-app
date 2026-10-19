import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'media_file_access.dart';
import 'media_picker_gate.dart';
import 'thumbnail_cache.dart';

class MediaCleanupResult {
  const MediaCleanupResult({
    this.removed = 0,
    this.retained = 0,
    this.pending = 0,
    this.more = false,
  });
  final int removed;
  final int retained;
  final int pending;
  final bool more;
  String get message => pending > 0 || more
      ? '部分本地文件待重试，可在“本机记录”继续清理'
      : retained > 0
      ? '本批可释放文件已清理，共享或归属不明的文件已保留'
      : '本批本地文件清理完成';
}

/// 删除标记和关联行是可重建的候选来源，不改同步字段，不把文件删除当作可回滚事务
class LocalMediaCleanup {
  LocalMediaCleanup({
    required this.database,
    required this.supportDirectory,
    required this.cacheDirectory,
    required this.databasePath,
    required this.pickerGate,
    Future<void> Function(File)? deleteFile,
  }) : _deleteFile = deleteFile ?? _remove;

  factory LocalMediaCleanup.production(
    Database database,
    MediaPickerGate gate,
  ) => LocalMediaCleanup(
    database: database,
    databasePath: database.path,
    pickerGate: gate,
    supportDirectory: getApplicationSupportDirectory,
    cacheDirectory: getTemporaryDirectory,
  );

  final Database database;
  final String databasePath;
  final MediaPickerGate pickerGate;
  final Future<Directory> Function() supportDirectory;
  final Future<Directory> Function() cacheDirectory;
  final Future<void> Function(File) _deleteFile;
  Future<MediaCleanupResult>? _running;
  MediaCleanupResult? lastResult;
  static Future<void> _remove(File file) => file.delete();

  /// 每次最多处理一批，游标只用于公平轮转，丢失后仍可从删除标记安全重建
  Future<MediaCleanupResult> run({
    String? tripId,
    String? eventId,
    int limit = 100,
  }) {
    if (limit < 1 || limit > 100) throw ArgumentError.value(limit, 'limit');
    if (_running case final running?) {
      // 不同删除范围不能借用上一批的完成反馈
      return tripId == null
          ? running
          : running.then(
              (_) => run(tripId: tripId, eventId: eventId, limit: limit),
            );
    }
    final future = _run(
      tripId: tripId,
      eventId: eventId,
      limit: limit,
    ).whenComplete(() => _running = null);
    _running = future;
    return future;
  }

  Future<MediaCleanupResult> _run({
    String? tripId,
    String? eventId,
    required int limit,
  }) async {
    if (!pickerGate.acquire()) {
      return lastResult = const MediaCleanupResult(pending: 1);
    }
    var removed = 0;
    var retained = 0;
    var pending = 0;
    var more = false;
    try {
      // 日志或临时日志存在时全部延后，包括无法读取/尚未结算的恢复现场
      for (final suffix in ['image-import', 'video-import']) {
        for (final extension in ['', '.tmp']) {
          if (await _journalPresent('$databasePath.$suffix$extension')) {
            return lastResult = const MediaCleanupResult(pending: 1);
          }
        }
      }
      final support = (await supportDirectory()).path;
      final cache = (await cacheDirectory()).path;
      final cursorFile = File('$databasePath.media-cleanup-cursor');
      var cursor = '';
      if (tripId == null) {
        try {
          if (await FileSystemEntity.type(
                cursorFile.path,
                followLinks: false,
              ) ==
              FileSystemEntityType.link) {
            throw const FileSystemException('清理游标不能是链接');
          }
          final state =
              jsonDecode(await cursorFile.readAsString())
                  as Map<String, dynamic>;
          cursor = state['after'] as String;
          pending = state['pending'] as int;
          retained = state['retained'] as int;
          if (pending < 0 || retained < 0) throw const FormatException('游标无效');
        } catch (_) {
          // 游标不是清理授权，损坏后从删除标记重建
          cursor = '';
          pending = 0;
          retained = 0;
        }
      }
      final rows = await database.rawQuery(
        '''SELECT m.* FROM media m
        JOIN trip t ON t.id = m.trip_id
        JOIN place_event e ON e.id = m.event_id AND e.trip_id = m.trip_id
        WHERE (m.deleted_at IS NOT NULL OR t.deleted_at IS NOT NULL OR e.deleted_at IS NOT NULL)
        AND m.id > ? ${tripId == null ? '' : 'AND m.trip_id = ?'} ${eventId == null ? '' : 'AND m.event_id = ?'}
        ORDER BY m.id LIMIT ?''',
        [cursor, ?tripId, ?eventId, limit + 1],
      );
      more = rows.length > limit;
      for (final row in rows.take(limit)) {
        try {
          final original = row['local_path'] as String;
          final type = row['media_type'];
          final root = paths.join(
            support,
            'media',
            type == 'IMAGE' ? 'images' : 'videos',
          );
          // 原件须符合现有独占导入 UUID 命名；未知历史文件不推断归属
          if ((type != 'IMAGE' && type != 'VIDEO') ||
              !RegExp(
                r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.(jpg|jpeg|png|webp|gif|mp4)$',
              ).hasMatch(paths.basename(original)) ||
              !await _owned(original, root, support)) {
            retained++;
            continue;
          }
          final originalCanonical = await _canonical(original);
          final name = base64Url
              .encode(utf8.encode(row['id'] as String))
              .replaceAll('=', '');
          final derivedRoot = type == 'IMAGE'
              ? paths.join(
                  cache,
                  'yixing-media-thumbnails',
                  ThumbnailCache.specification,
                )
              : paths.join(cache, 'yixing-video-covers');
          final derived = paths.join(
            derivedRoot,
            type == 'IMAGE' ? '$name.png' : '$name-${row['byte_size']}-v1.png',
          );
          final files = <String, String>{
            original: root,
            derived: derivedRoot,
            if (type == 'IMAGE') ...{
              '$derived.json': derivedRoot,
              '$derived.part': derivedRoot,
              '$derived.json.part': derivedRoot,
            } else ...{
              '$derived.source': derivedRoot,
              '$derived.tmp': derivedRoot,
            },
          };
          final release = MediaFileAccess.reserve([
            ...files.keys,
            originalCanonical,
          ]);
          if (release == null) {
            pending++;
            continue;
          }
          try {
            // 在同一数据库读事务内重新确认引用，后续 E06/G 写入需遵循同一文件占用边界
            await database.transaction((tx) async {
              final references = await tx.rawQuery(
                '''SELECT m.local_path FROM media m
                JOIN trip t ON t.id = m.trip_id
                JOIN place_event e ON e.id = m.event_id AND e.trip_id = m.trip_id
                WHERE m.deleted_at IS NULL AND t.deleted_at IS NULL AND e.deleted_at IS NULL''',
              );
              final referencedPaths = <String>{};
              for (final reference in references) {
                final path = reference['local_path'] as String;
                if (!paths.isAbsolute(path)) {
                  pending++;
                  return;
                }
                // 别名和符号链接引用同样保留，无法核对的引用不视为无引用
                final canonical = await _canonical(paths.normalize(path));
                referencedPaths.add(canonical.toLowerCase());
                if (canonical.toLowerCase() ==
                    originalCanonical.toLowerCase()) {
                  retained++;
                  return;
                }
              }
              for (final entry in files.entries) {
                if (referencedPaths.contains(
                  (await _canonical(entry.key)).toLowerCase(),
                )) {
                  retained++;
                  continue;
                }
                if (!await _owned(
                  entry.key,
                  entry.value,
                  entry.key == original ? support : cache,
                )) {
                  pending++;
                  continue;
                }
                final kind = await FileSystemEntity.type(
                  entry.key,
                  followLinks: false,
                );
                if (kind == FileSystemEntityType.notFound) continue;
                try {
                  await _deleteFile(File(entry.key));
                  removed++;
                } catch (_) {
                  pending++;
                }
              }
            });
          } finally {
            release();
          }
        } catch (_) {
          pending++;
        }
      }
      if (tripId == null) {
        // 失败项随下一轮重新出现；不把游标当作完成记录，不清除媒体元数据
        if (await FileSystemEntity.type(cursorFile.path, followLinks: false) ==
            FileSystemEntityType.link) {
          throw const FileSystemException('清理游标不能是链接');
        }
        await cursorFile.writeAsString(
          jsonEncode({
            'after': more ? rows[limit - 1]['id'] as String : '',
            'pending': more ? pending : 0,
            'retained': more ? retained : 0,
          }),
          flush: true,
        );
      }
    } catch (_) {
      pending++;
    } finally {
      pickerGate.release();
    }
    return lastResult = MediaCleanupResult(
      removed: removed,
      retained: retained,
      pending: pending,
      more: more,
    );
  }

  Future<bool> _journalPresent(String path) async {
    // 打开失败会保留现场，不吞掉权限错误，也不将大日志整体读入内存
    try {
      final handle = await File(path).open();
      await handle.close();
      return true;
    } on FileSystemException catch (error) {
      if ([2, 3].contains(error.osError?.errorCode) &&
          await FileSystemEntity.type(path, followLinks: false) ==
              FileSystemEntityType.notFound) {
        return false;
      }
      rethrow;
    }
  }

  /// 缺失文件从最近存在的父路径解析，权限及其他 IO 错误不能伪装成缺失
  Future<String> _canonical(String path) async {
    try {
      return await File(path).resolveSymbolicLinks();
    } on FileSystemException catch (error) {
      if (![2, 3].contains(error.osError?.errorCode)) rethrow;
      final parent = paths.dirname(path);
      if (parent == path) rethrow;
      return paths.join(await _canonical(parent), paths.basename(path));
    }
  }

  /// 平台目录本身允许系统别名；其下媒体/缓存子树逐级拒绝链接和联接
  Future<bool> _owned(String path, String root, String anchor) async {
    if (!paths.isAbsolute(path) ||
        paths.normalize(path) != path ||
        !paths.equals(paths.dirname(path), root) ||
        !paths.isWithin(anchor, root)) {
      return false;
    }
    final expected = paths.join(
      await _canonical(anchor),
      paths.relative(path, from: anchor),
    );
    if (!paths.equals(await _canonical(path), expected)) return false;
    var current = path;
    while (!paths.equals(current, anchor)) {
      final type = await FileSystemEntity.type(current, followLinks: false);
      if (type == FileSystemEntityType.link) return false;
      if (type != FileSystemEntityType.notFound) {
        if (current == path && type != FileSystemEntityType.file) return false;
      }
      final parent = paths.dirname(current);
      if (parent == current) return false;
      current = parent;
    }
    return true;
  }
}
