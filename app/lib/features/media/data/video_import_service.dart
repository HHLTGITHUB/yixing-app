import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';
import '../../../core/utils/uuid_v4.dart';
import '../domain/video_import_exception.dart';
import '../domain/video_media.dart';
import 'image_import_service.dart';
import 'media_picker_gate.dart';
import 'media_repository.dart';
import 'video_platform.dart';

/// A06 未确认最终规则，集中保存本批兼容性与资源控制的工程初值
class VideoImportLimits {
  const VideoImportLimits({
    this.maxBytes = 100 * 1024 * 1024,
    this.maxDurationMs = 60000,
    this.maxEdge = 1920,
    this.maxPixels = 2073600,
  });
  final int maxBytes;
  final int maxDurationMs;
  final int maxEdge;
  final int maxPixels;
}

abstract class VideoPickerAdapter {
  Future<XFile?> pickVideo();
  Future<XFile?> recoverLostVideo();
}

class SystemVideoPickerAdapter implements VideoPickerAdapter {
  SystemVideoPickerAdapter({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();
  final ImagePicker _picker;
  @override
  Future<XFile?> pickVideo() =>
      _run(() => _picker.pickVideo(source: ImageSource.gallery));
  @override
  Future<XFile?> recoverLostVideo() => _run(() async {
    final response = await _picker.retrieveLostData();
    if (response.exception != null) throw response.exception!;
    if (response.isEmpty) return null;
    if (response.type != RetrieveType.video || response.files?.length != 1) {
      throw const VideoImportException(
        '上次选择的内容无法恢复，请重新选择视频',
        code: 'recovery_invalid',
      );
    }
    return response.files!.single;
  });
  Future<XFile?> _run(Future<XFile?> Function() action) async {
    try {
      return await action();
    } on VideoImportException {
      rethrow;
    } on PlatformException catch (error) {
      final denied =
          error.code.contains('denied') || error.code.contains('restricted');
      throw VideoImportException(
        denied ? '未获得所选视频的访问许可，请在系统设置中检查后重试' : '系统视频选择器暂时无法打开，请重试',
        code: denied ? 'permission_denied' : 'picker_failed',
      );
    } on MissingPluginException {
      throw const VideoImportException(
        '当前平台暂不支持选择视频',
        code: 'platform_unsupported',
      );
    } on UnimplementedError {
      throw const VideoImportException(
        '当前平台暂不支持选择视频',
        code: 'platform_unsupported',
      );
    }
  }
}

/// 独立视频日志保留原目标、源长度与副本路径，不与照片日志混用
class VideoImportJournal {
  const VideoImportJournal({
    required this.id,
    required this.tripId,
    required this.eventId,
    this.source,
    this.localPath,
    this.byteSize,
  });
  final String id;
  final String tripId;
  final String eventId;
  final String? source;
  final String? localPath;
  final int? byteSize;
  Map<String, Object?> toJson() => {
    'id': id,
    'tripId': tripId,
    'eventId': eventId,
    'source': source,
    'localPath': localPath,
    'byteSize': byteSize,
  };
  factory VideoImportJournal.fromJson(Map<String, dynamic> row) {
    if (!RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(row['id'] as String) ||
        (row['tripId'] as String).isEmpty ||
        (row['eventId'] as String).isEmpty) {
      throw const FormatException('视频日志无效');
    }
    if (row['localPath'] != null &&
        (row['byteSize'] is! int || (row['byteSize'] as int) <= 0)) {
      throw const FormatException('视频副本缺少原始大小记录');
    }
    return VideoImportJournal(
      id: row['id'] as String,
      tripId: row['tripId'] as String,
      eventId: row['eventId'] as String,
      source: row['source'] as String?,
      localPath: row['localPath'] as String?,
      byteSize: row['byteSize'] as int?,
    );
  }
}

class LocalVideoStore {
  LocalVideoStore({required this.directoryProvider, required this.journalPath});
  final Future<Directory> Function() directoryProvider;
  final String journalPath;
  Future<VideoImportJournal?> readJournal() async {
    final file = File(journalPath);
    if (!await file.exists()) return null;
    try {
      return VideoImportJournal.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      throw const VideoImportException(
        '上次视频保存记录无法读取，请重试',
        code: 'journal_failed',
      );
    }
  }

  Future<void> writeJournal(VideoImportJournal journal) async {
    try {
      final file = File(journalPath);
      await file.parent.create(recursive: true);
      await File(
        '$journalPath.tmp',
      ).writeAsString(jsonEncode(journal.toJson()), flush: true);
      await File('$journalPath.tmp').rename(journalPath);
    } catch (_) {
      throw const VideoImportException(
        '视频保存记录暂时无法写入，请重试',
        code: 'journal_failed',
      );
    }
  }

  Future<void> clearJournal() async {
    for (final path in [journalPath, '$journalPath.tmp']) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }

  Future<String> videoPath(String id) async {
    final directory = await directoryProvider();
    await directory.create(recursive: true);
    return paths.join(directory.path, '$id.mp4');
  }

  /// 按 64 KiB 顺序读写并刷盘，独占创建后才有权补偿删除
  Future<void> copyVideo(
    String source,
    String destination,
    int maxBytes,
  ) async {
    final file = File(destination);
    await file.create(exclusive: true);
    try {
      final input = await File(source).open();
      try {
        final output = await file.open(mode: FileMode.writeOnly);
        try {
          var count = 0;
          while (true) {
            final chunk = await input.read(65536);
            if (chunk.isEmpty) break;
            count += chunk.length;
            if (count > maxBytes) {
              throw const VideoImportException(
                '视频文件过大，请重新选择',
                code: 'file_too_large',
              );
            }
            await output.writeFrom(chunk);
          }
          await output.flush();
        } finally {
          await output.close();
        }
      } finally {
        await input.close();
      }
    } catch (_) {
      try {
        await file.delete();
      } catch (_) {
        throw const VideoImportException(
          '视频暂未保存，本次副本待清理，请检查存储后重试',
          code: 'copy_failed',
        );
      }
      rethrow;
    }
  }
}

/// 同一操作在后台继续保存原事件，页面切换不改变目标且恢复按 ID 幂等
class VideoImportService extends ChangeNotifier {
  VideoImportService({
    required this.repository,
    required this.picker,
    required this.store,
    required this.platform,
    this.imageService,
    MediaPickerGate? pickerGate,
    this.recoverEnabled = false,
    this.limits = const VideoImportLimits(),
    String Function()? idGenerator,
  }) : _gate = pickerGate ?? MediaPickerGate(),
       _idGenerator = idGenerator ?? newUuidV4;
  factory VideoImportService.production({
    required MediaRepository repository,
    required String databasePath,
    required ImageImportService imageService,
    required MediaPickerGate pickerGate,
    VideoPlatform? platform,
  }) => VideoImportService(
    repository: repository,
    picker: SystemVideoPickerAdapter(),
    store: LocalVideoStore(
      directoryProvider: () async => Directory(
        paths.join(
          (await getApplicationSupportDirectory()).path,
          'media',
          'videos',
        ),
      ),
      journalPath: '$databasePath.video-import',
    ),
    platform: platform ?? NativeVideoPlatform(),
    imageService: imageService,
    pickerGate: pickerGate,
    recoverEnabled: Platform.isAndroid,
  );
  final MediaRepository repository;
  final VideoPickerAdapter picker;
  final LocalVideoStore store;
  final VideoPlatform platform;
  final ImageImportService? imageService;
  final MediaPickerGate _gate;
  final bool recoverEnabled;
  final VideoImportLimits limits;
  final String Function() _idGenerator;
  static final Set<String> _active = {};
  bool get busy => _active.contains(paths.absolute(store.journalPath));

  Future<VideoMedia?> importVideo(String tripId, String eventId) =>
      _exclusive(() async {
        if (!platform.supported) {
          throw const VideoImportException(
            '当前平台暂不支持视频导入，请在 Android 或 iOS 上选择视频',
            code: 'platform_unsupported',
          );
        }
        var journal = await store.readJournal();
        if (journal != null) {
          try {
            final existing = await repository.findVideoOperation(
              journal.id,
              journal.tripId,
              journal.eventId,
            );
            if (existing != null) {
              await _clearQuietly();
              if (existing.tripId == tripId && existing.eventId == eventId) {
                return existing;
              }
              journal = null;
            } else {
              await repository.validateTarget(journal.tripId, journal.eventId);
            }
          } catch (error) {
            if (!_invalidTarget(error)) rethrow;
            if (!await _cleanOwned(journal!)) {
              throw const VideoImportException(
                '上次视频副本暂未清理，请检查存储后重试',
                code: 'copy_failed',
              );
            }
            await store.clearJournal();
            journal = null;
          }
        }
        if (journal != null) {
          if (journal.tripId != tripId || journal.eventId != eventId) {
            throw const VideoImportException(
              '还有一段视频待保存，请先回到原地点重试',
              code: 'pending_import',
            );
          }
          if (journal.source != null) return _save(journal);
          if (recoverEnabled) {
            final recovered = await picker.recoverLostVideo();
            if (recovered != null) return _selected(journal, recovered.path);
          }
          await store.clearJournal();
        }
        await repository.validateTarget(tripId, eventId);
        journal = VideoImportJournal(
          id: _idGenerator(),
          tripId: tripId,
          eventId: eventId,
        );
        await store.writeJournal(journal);
        XFile? file;
        try {
          file = await picker.pickVideo();
        } catch (_) {
          await _clearQuietly();
          rethrow;
        }
        if (file == null) {
          await _clearQuietly();
          return null;
        }
        return _selected(journal, file.path);
      });

  Future<VideoMedia?> recoverLostImport() => _exclusive(() async {
    var journal = await store.readJournal();
    // 没有视频原目标时绝不读取共享丢失结果，留给 E01 图片恢复
    if (journal == null) return null;
    try {
      final existing = await repository.findVideoOperation(
        journal.id,
        journal.tripId,
        journal.eventId,
      );
      if (existing != null) {
        await _clearQuietly();
        return existing;
      }
      // 已失效的原目标先结算副本，不消费系统选择器结果或开始读取素材
      await repository.validateTarget(journal.tripId, journal.eventId);
      if (journal.source == null) {
        final lost = recoverEnabled ? await picker.recoverLostVideo() : null;
        if (lost == null) {
          await store.clearJournal();
          return null;
        }
        return await _selected(journal, lost.path);
      }
      return await _save(journal);
    } catch (error) {
      if (_invalidTarget(error)) {
        // 保存层可能新增副本路径，只按同一操作的最新日志确认补偿结果
        try {
          final latest = await store.readJournal();
          if (latest != null &&
              latest.id == journal.id &&
              latest.tripId == journal.tripId &&
              latest.eventId == journal.eventId &&
              await _cleanOwned(latest)) {
            await _clearQuietly();
          }
        } catch (_) {
          // 最新日志无法确认时保留现场，继续反馈原始恢复错误
        }
      }
      rethrow;
    }
  });

  Future<VideoMedia> _selected(VideoImportJournal journal, String path) async {
    final selected = VideoImportJournal(
      id: journal.id,
      tripId: journal.tripId,
      eventId: journal.eventId,
      source: path,
    );
    await store.writeJournal(selected);
    return _save(selected);
  }

  Future<VideoMetadata> _validate(String path, {int? expectedBytes}) async {
    try {
      final file = File(path);
      final length = await file.length();
      if (length > limits.maxBytes) {
        throw VideoImportException(
          '视频文件过大，请选择不超过 ${limits.maxBytes ~/ (1024 * 1024)} MiB 的视频',
          code: 'file_too_large',
        );
      }
      if (length < 12 || (expectedBytes != null && length != expectedBytes)) {
        throw const VideoImportException(
          '视频文件不完整，请重新选择',
          code: 'video_invalid',
        );
      }
      final handle = await file.open();
      var contentType = 'video/mp4';
      try {
        final header = await handle.read(12);
        if (String.fromCharCodes(header.sublist(8, 12)) == 'qt  ') {
          contentType = 'video/quicktime';
        }
        if (String.fromCharCodes(header.sublist(4, 8)) != 'ftyp') {
          throw const VideoImportException(
            '暂不支持这种视频容器，请选择 MP4 或 MOV',
            code: 'format_unsupported',
          );
        }
      } finally {
        await handle.close();
      }
      final metadata = await platform.inspect(path);
      if (metadata.durationMs <= 0 ||
          metadata.width <= 0 ||
          metadata.height <= 0 ||
          !const [0, 90, 180, 270].contains(metadata.rotation)) {
        throw const VideoImportException('视频信息无效，请重新选择', code: 'video_invalid');
      }
      if (metadata.codec != 'h264') {
        throw const VideoImportException(
          '暂不支持这种视频编码，请选择 H.264 视频',
          code: 'format_unsupported',
        );
      }
      if (metadata.durationMs > limits.maxDurationMs) {
        throw VideoImportException(
          '视频时长过长，请选择不超过 ${limits.maxDurationMs ~/ 1000} 秒的视频',
          code: 'duration_too_long',
        );
      }
      if (math.max(metadata.width, metadata.height) > limits.maxEdge ||
          metadata.width * metadata.height > limits.maxPixels) {
        throw const VideoImportException(
          '视频尺寸过大，请选择不超过 1080p 的视频',
          code: 'dimensions_too_large',
        );
      }
      return VideoMetadata(
        durationMs: metadata.durationMs,
        width: metadata.width,
        height: metadata.height,
        rotation: metadata.rotation,
        codec: metadata.codec,
        contentType: contentType,
      );
    } on VideoImportException {
      rethrow;
    } on FileSystemException {
      throw const VideoImportException('无法读取这段视频，请重新选择', code: 'read_failed');
    }
  }

  Future<VideoMedia> _save(VideoImportJournal journal) async {
    String? ownedPath;
    try {
      await repository.validateTarget(journal.tripId, journal.eventId);
      final destination = await store.videoPath(journal.id);
      if (journal.localPath != null && journal.localPath != destination) {
        throw const VideoImportException(
          '上次视频保存位置无效，请重新选择',
          code: 'operation_conflict',
        );
      }
      VideoMetadata? metadata;
      if (journal.localPath == destination &&
          await File(destination).exists()) {
        ownedPath = destination;
        try {
          metadata = await _validate(
            destination,
            expectedBytes: journal.byteSize,
          );
        } on VideoImportException {
          metadata = null;
        }
      }
      if (metadata == null) {
        await _validate(journal.source!);
        final length = await File(journal.source!).length();
        if (await File(destination).exists()) {
          if (journal.localPath != destination ||
              await repository.isPathReferenced(destination)) {
            throw const VideoImportException(
              '视频保存位置已被占用，请重新选择',
              code: 'operation_conflict',
            );
          }
          await File(destination).delete();
        }
        journal = VideoImportJournal(
          id: journal.id,
          tripId: journal.tripId,
          eventId: journal.eventId,
          source: journal.source,
          localPath: destination,
          byteSize: length,
        );
        await store.writeJournal(journal);
        try {
          await store.copyVideo(journal.source!, destination, limits.maxBytes);
          ownedPath = destination;
        } on VideoImportException {
          rethrow;
        } catch (_) {
          throw const VideoImportException(
            '视频复制失败，请检查存储空间后重试',
            code: 'copy_failed',
          );
        }
        metadata = await _validate(destination, expectedBytes: length);
        if (!await _sameFiles(journal.source!, destination)) {
          throw const VideoImportException(
            '视频在读取时发生变化，请重新选择',
            code: 'read_failed',
          );
        }
      }
      final result = await repository.commitVideo(
        operationId: journal.id,
        tripId: journal.tripId,
        eventId: journal.eventId,
        localPath: destination,
        byteSize: await File(destination).length(),
        metadata: metadata,
      );
      await _clearQuietly();
      return result;
    } catch (error) {
      var cleanupSettled = true;
      if (ownedPath != null) {
        try {
          if (!await repository.isPathReferenced(ownedPath)) {
            await File(ownedPath).delete();
          }
        } catch (_) {
          cleanupSettled = false;
        }
      } else if (_invalidTarget(error)) {
        // 父校验可能先于 ownedPath 登记失败，仍须按原日志确认副本结算
        cleanupSettled = await _cleanOwned(journal);
      }
      final code = error is VideoImportException
          ? error.code
          : error is ImageImportException
          ? error.code
          : 'database_failed';
      if (cleanupSettled &&
          !const {
            'copy_failed',
            'database_failed',
            'journal_failed',
          }.contains(code)) {
        await _clearQuietly();
      }
      rethrow;
    }
  }

  /// 比较完整副本内容但每次只保留两个 64 KiB 块，不装入整段视频
  Future<bool> _sameFiles(String source, String destination) async {
    final a = await File(source).open();
    try {
      final b = await File(destination).open();
      try {
        while (true) {
          final first = await a.read(65536);
          final second = await b.read(65536);
          if (!listEquals(first, second)) return false;
          if (first.isEmpty) return true;
        }
      } finally {
        await b.close();
      }
    } finally {
      await a.close();
    }
  }

  bool _invalidTarget(Object error) =>
      (error is ImageImportException && error.code == 'target_invalid') ||
      (error is VideoImportException && error.code == 'operation_conflict');
  Future<bool> _cleanOwned(VideoImportJournal journal) async {
    final path = journal.localPath;
    try {
      if (path != null && path == await store.videoPath(journal.id)) {
        if (!await repository.isPathReferenced(path) &&
            await File(path).exists()) {
          await File(path).delete();
        }
      }
    } catch (_) {
      return false;
    }
    return true;
  }

  Future<void> _clearQuietly() async {
    try {
      await store.clearJournal();
    } catch (_) {}
  }

  Future<T> _exclusive<T>(Future<T> Function() action) async {
    final key = paths.absolute(store.journalPath);
    if (busy || imageService?.busy == true || !_gate.acquire()) {
      throw const VideoImportException('正在保存素材，请稍候', code: 'busy');
    }
    _active.add(key);
    try {
      if (await imageService?.hasPendingImport() == true) {
        throw const VideoImportException(
          '还有一张照片待保存，请先回到原地点重试',
          code: 'pending_import',
        );
      }
      return await action();
    } on VideoImportException {
      rethrow;
    } on ImageImportException catch (error) {
      throw VideoImportException(
        error.message.replaceAll('照片', '视频'),
        code: error.code,
      );
    } catch (_) {
      throw const VideoImportException('视频导入失败，请重试', code: 'import_failed');
    } finally {
      _active.remove(key);
      _gate.release();
      notifyListeners();
    }
  }
}
