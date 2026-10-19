import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/uuid_v4.dart';
import '../domain/image_import_exception.dart';
import '../domain/image_media.dart';
import 'image_picker_adapter.dart';
import 'local_image_store.dart';
import 'media_repository.dart';
import 'media_picker_gate.dart';

export '../domain/image_import_exception.dart';
export 'image_picker_adapter.dart';
export 'local_image_store.dart';

/// A06 尚未完整确认，本批采用可配置的保守图片上限
class ImageImportLimits {
  const ImageImportLimits({
    this.maxBytes = 20 * 1024 * 1024,
    this.maxEdge = 8192,
    this.maxPixels = 24000000,
    this.validationDecodeEdge = 256,
  }) : assert(maxBytes > 0),
       assert(maxEdge > 0),
       assert(maxPixels > 0),
       assert(validationDecodeEdge > 0);

  final int maxBytes;
  final int maxEdge;
  final int maxPixels;
  final int validationDecodeEdge;
}

/// 应用共享单一导入协调器，页面退出不会改变已开始操作的原目标
class ImageImportService extends ChangeNotifier {
  ImageImportService({
    required this._repository,
    required this._picker,
    required this._store,
    this._recoverLostDataEnabled = false,
    this._pickerGate,
    this._otherImportPending,
    String Function()? idGenerator,
    this._limits = const ImageImportLimits(),
  }) : _idGenerator = idGenerator ?? newUuidV4;

  factory ImageImportService.production({
    required MediaRepository repository,
    required String databasePath,
    MediaPickerGate? pickerGate,
  }) => ImageImportService(
    repository: repository,
    picker: SystemImagePickerAdapter(),
    store: LocalImageStore(
      directoryProvider: () async => Directory(
        paths.join(
          (await getApplicationSupportDirectory()).path,
          'media',
          'images',
        ),
      ),
      journalPath: '$databasePath.image-import',
    ),
    recoverLostDataEnabled: Platform.isAndroid,
    pickerGate: pickerGate,
    otherImportPending: () => File('$databasePath.video-import').exists(),
  );

  final MediaRepository _repository;
  final ImagePickerAdapter _picker;
  final LocalImageStore _store;
  final bool _recoverLostDataEnabled;
  final String Function() _idGenerator;
  final ImageImportLimits _limits;
  final MediaPickerGate? _pickerGate;
  final Future<bool> Function()? _otherImportPending;

  /// 视频选择前仅结算已提交或明确失效的照片日志，不读取共享选择器结果
  Future<bool> hasPendingImport() async {
    final journal = await _store.readJournal();
    if (journal == null) return false;
    try {
      if (await _findCommitted(journal) != null) return false;
      await _repository.validateTarget(journal.tripId, journal.eventId);
      return true;
    } on ImageImportException catch (error) {
      if (error.code != 'target_invalid' &&
          error.code != 'operation_conflict') {
        rethrow;
      }
      await _clearJournalQuietly();
      return false;
    }
  }

  // 同一持久日志跨服务实例也不能并发选图或恢复
  static final Set<String> _activeJournals = {};
  bool get busy => _activeJournals.contains(_store.journalKey);

  Future<ImageMedia?> importImage(String tripId, String eventId) =>
      _exclusive(() async {
        var pending = await _store.readJournal();
        // 先结算旧操作，失效目标或已提交日志不能挡住另一个有效地点
        if (pending != null) {
          ImageMedia? existing;
          try {
            existing = await _findCommitted(pending);
            if (existing == null) {
              await _repository.validateTarget(pending.tripId, pending.eventId);
            }
          } on ImageImportException catch (error) {
            if (error.code != 'target_invalid' &&
                error.code != 'operation_conflict') {
              rethrow;
            }
            await _clearJournalQuietly();
            pending = null;
          }
          if (existing != null) {
            if (existing.tripId == tripId && existing.eventId == eventId) {
              return existing;
            }
            pending = null;
          }
        }
        if (pending != null) {
          if (pending.tripId != tripId || pending.eventId != eventId) {
            throw const ImageImportException(
              '还有一张照片待保存，请先回到原地点重试',
              code: 'pending_import',
            );
          }
          if (pending.sourcePath != null) return _saveSelection(pending);
          // 无源路径表示上次未完成选择，先取回原结果再允许用户重新选择
          if (_recoverLostDataEnabled) {
            final lost = await _picker.recoverLostImage();
            if (lost != null) {
              final recovered = pending.withFile(lost.path);
              await _store.writeJournal(recovered);
              return _saveSelection(recovered);
            }
          }
          try {
            await _store.clearJournal();
          } catch (_) {
            throw const ImageImportException(
              '上次照片保存记录暂时无法清理，请重试',
              code: 'journal_failed',
            );
          }
        }
        await _repository.validateTarget(tripId, eventId);
        var journal = ImageImportJournal(
          operationId: _idGenerator(),
          tripId: tripId,
          eventId: eventId,
        );
        await _store.writeJournal(journal);
        XFile? selected;
        try {
          selected = await _picker.pickImage();
        } catch (_) {
          await _clearJournalQuietly();
          rethrow;
        }
        if (selected == null) {
          await _clearJournalQuietly();
          return null;
        }
        journal = journal.withFile(selected.path);
        await _store.writeJournal(journal);
        return _saveSelection(journal);
      });

  /// 主动重试只读取日志中的原目标，不能由当前页面覆盖它
  Future<ImageMedia?> retryPendingImport() => _exclusive(() async {
    final journal = await _store.readJournal();
    if (journal == null) return null;
    final committed = await _findCommitted(journal);
    if (committed != null) return committed;
    if (journal.sourcePath == null) {
      throw const ImageImportException(
        '上次照片选择尚待恢复，请重新打开应用后重试',
        code: 'pending_import',
      );
    }
    return _saveSelection(journal);
  });

  /// Android 启动只取回已选结果，不打开选择器或发起权限请求
  Future<ImageMedia?> recoverLostImport() async {
    if (!_recoverLostDataEnabled) return null;
    // 视频日志优先恢复，照片不能消费系统选择器的共享丢失结果
    if (await _otherImportPending?.call() == true) return null;
    return _exclusive(() async {
      var journal = await _store.readJournal();
      if (journal != null) {
        final committed = await _findCommitted(journal);
        if (committed != null) {
          try {
            await _picker.recoverLostImage();
          } catch (_) {
            // 已提交操作仍成功，选择器的旧错误不能把成功照片误报失败
          }
          return committed;
        }
      }
      XFile? lost;
      try {
        lost = await _picker.recoverLostImage();
      } catch (_) {
        if (journal?.sourcePath == null) {
          await _clearJournalQuietly();
          rethrow;
        }
      }
      // 缺少持久原目标时丢弃结果，不能猜测当前打开的事件
      if (journal == null) return null;
      if (journal.sourcePath == null && lost == null) {
        await _clearJournalQuietly();
        return null;
      }
      if (lost != null) {
        journal = journal.withFile(lost.path);
        await _store.writeJournal(journal);
      }
      return _saveSelection(journal);
    });
  }

  Future<ImageMedia?> _findCommitted(ImageImportJournal journal) async {
    try {
      final result = await _repository.findOperation(
        journal.operationId,
        journal.tripId,
        journal.eventId,
      );
      if (result != null) await _clearJournalQuietly();
      return result;
    } on ImageImportException catch (error) {
      if (error.code == 'target_invalid' ||
          error.code == 'operation_conflict') {
        await _clearJournalQuietly();
      }
      rethrow;
    }
  }

  Future<ImageMedia> _saveSelection(ImageImportJournal journal) async {
    String? createdPath;
    try {
      await _repository.validateTarget(journal.tripId, journal.eventId);
      // 恢复时校验持久副本，存在但不完整的文件不能盖过仍有效的源缓存
      XFile selected = XFile(journal.sourcePath!);
      Uint8List? savedBytes;
      String? savedType;
      String? unusablePath;
      if (journal.localPath != null) {
        final extension = paths.extension(journal.localPath!).substring(1);
        if (!const {'jpg', 'png', 'webp'}.contains(extension) ||
            journal.localPath !=
                await _store.imagePath(journal.operationId, extension)) {
          throw const ImageImportException(
            '上次照片保存位置无效，请重新选择',
            code: 'operation_conflict',
          );
        }
        if (await File(journal.localPath!).exists()) {
          createdPath = journal.localPath;
          try {
            savedBytes = await _readBounded(XFile(journal.localPath!));
            savedType = await _validateImage(savedBytes);
            selected = XFile(journal.localPath!);
          } on ImageImportException {
            savedBytes = null;
            savedType = null;
            unusablePath = journal.localPath;
          }
        }
      }
      final source = savedBytes ?? await _readBounded(selected);
      final sourceType = savedType ?? await _validateImage(source);
      if (unusablePath != null) {
        // 完整源已验证后，只替换本操作尚未被媒体记录引用的坏副本
        if (await _repository.isPathReferenced(unusablePath)) {
          throw const ImageImportException(
            '照片保存位置已被其他记录使用，请重新选择',
            code: 'operation_conflict',
          );
        }
        try {
          await _store.deleteNewFile(unusablePath);
        } catch (_) {
          throw const ImageImportException(
            '照片复制失败，请检查存储空间后重试',
            code: 'copy_failed',
          );
        }
      }
      final extension = switch (sourceType) {
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        _ => 'webp',
      };
      final localPath = await _store.imagePath(journal.operationId, extension);
      final existed = await File(localPath).exists();
      if (existed && journal.localPath != localPath) {
        throw const ImageImportException(
          '照片保存位置已被占用，请重新选择',
          code: 'operation_conflict',
        );
      }
      journal = journal.withFile(journal.sourcePath!, savedPath: localPath);
      await _store.writeJournal(journal);
      if (!existed) {
        try {
          await _store.copyImage(selected, localPath, _limits.maxBytes);
          createdPath = localPath;
        } on ImageImportException {
          rethrow;
        } catch (_) {
          throw const ImageImportException(
            '照片复制失败，请检查存储空间后重试',
            code: 'copy_failed',
          );
        }
      }
      // 提交依据是持久副本的真实内容，防止选择器文件在复制中发生变化
      final copied = await _readBounded(XFile(localPath));
      final contentType = await _validateImage(copied);
      if (contentType != sourceType || !_sameBytes(source, copied)) {
        throw const ImageImportException(
          '照片内容在读取时发生变化，请重新选择',
          code: 'read_failed',
        );
      }
      final result = await _repository.commitImage(
        operationId: journal.operationId,
        tripId: journal.tripId,
        eventId: journal.eventId,
        localPath: localPath,
        byteSize: copied.length,
        contentType: contentType,
      );
      // 成功提交不因清理日志失败误报，后续按同一操作 ID 幂等恢复
      await _clearJournalQuietly();
      return result;
    } catch (error) {
      if (createdPath != null) {
        try {
          if (!await _repository.isPathReferenced(createdPath)) {
            await _store.deleteNewFile(createdPath);
          }
        } catch (_) {
          // 无法确认引用或无法删除时保留文件，不能冒险伤及已有照片
        }
      }
      if (error is ImageImportException &&
          !const {
            'copy_failed',
            'database_failed',
            'journal_failed',
          }.contains(error.code)) {
        await _clearJournalQuietly();
      }
      rethrow;
    }
  }

  Future<Uint8List> _readBounded(XFile file) async {
    try {
      if (await file.length() > _limits.maxBytes) throw _tooLarge();
      final builder = BytesBuilder(copy: false);
      await for (final chunk in file.openRead()) {
        if (builder.length + chunk.length > _limits.maxBytes) throw _tooLarge();
        builder.add(chunk);
      }
      if (builder.isEmpty) {
        throw const ImageImportException('照片文件为空，请重新选择', code: 'image_invalid');
      }
      return builder.takeBytes();
    } on ImageImportException {
      rethrow;
    } catch (_) {
      throw const ImageImportException('无法读取这张照片，请重新选择', code: 'read_failed');
    }
  }

  ImageImportException _tooLarge() => ImageImportException(
    '照片文件过大，请选择不超过 ${(_limits.maxBytes / (1024 * 1024)).toStringAsFixed(0)} MiB 的图片',
    code: 'file_too_large',
  );

  Future<String> _validateImage(Uint8List bytes) async {
    final type = _imageType(bytes);
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? decoded;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      // 先读取尺寸，再做有界解码，避免超限原图占用完整像素内存
      if (width <= 0 ||
          height <= 0 ||
          width > _limits.maxEdge ||
          height > _limits.maxEdge ||
          width * height > _limits.maxPixels) {
        throw ImageImportException(
          '照片尺寸过大，请选择边长不超过 ${_limits.maxEdge} 且总像素不超过 ${_limits.maxPixels} 的图片',
          code: 'dimensions_too_large',
        );
      }
      codec = await descriptor.instantiateCodec(
        targetWidth: width >= height
            ? width.clamp(1, _limits.validationDecodeEdge)
            : (width * _limits.validationDecodeEdge / height).round().clamp(
                1,
                width,
              ),
        targetHeight: height >= width
            ? height.clamp(1, _limits.validationDecodeEdge)
            : (height * _limits.validationDecodeEdge / width).round().clamp(
                1,
                height,
              ),
      );
      if (codec.frameCount != 1) {
        throw const ImageImportException(
          '暂不支持动态图片，请选择静态 JPEG、PNG 或 WebP 图片',
          code: 'format_unsupported',
        );
      }
      decoded = (await codec.getNextFrame()).image;
      return type;
    } on ImageImportException {
      rethrow;
    } catch (_) {
      throw const ImageImportException(
        '照片已损坏或无法解码，请重新选择',
        code: 'image_invalid',
      );
    } finally {
      decoded?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  String _imageType(Uint8List bytes) {
    bool starts(List<int> signature) =>
        bytes.length >= signature.length &&
        List.generate(
          signature.length,
          (i) => bytes[i] == signature[i],
        ).every((value) => value);
    if (starts([0xff, 0xd8, 0xff])) {
      if (bytes.length < 4 ||
          bytes[bytes.length - 2] != 0xff ||
          bytes.last != 0xd9) {
        throw const ImageImportException('照片已损坏，请重新选择', code: 'image_invalid');
      }
      return 'image/jpeg';
    }
    if (starts([137, 80, 78, 71, 13, 10, 26, 10])) {
      if (bytes.length < 20 ||
          !_sameBytes(
            bytes.sublist(bytes.length - 12),
            Uint8List.fromList([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130]),
          )) {
        throw const ImageImportException('照片已损坏，请重新选择', code: 'image_invalid');
      }
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        starts([82, 73, 70, 70]) &&
        _sameBytes(
          bytes.sublist(8, 12),
          Uint8List.fromList([87, 69, 66, 80]),
        )) {
      final data = ByteData.sublistView(bytes);
      if (data.getUint32(4, Endian.little) + 8 != bytes.length) {
        throw const ImageImportException('照片已损坏，请重新选择', code: 'image_invalid');
      }
      var offset = 12;
      while (offset + 8 <= bytes.length) {
        final chunk = String.fromCharCodes(bytes.sublist(offset, offset + 4));
        final size = data.getUint32(offset + 4, Endian.little);
        final end = offset + 8 + size;
        if (end > bytes.length) {
          throw const ImageImportException(
            '照片已损坏，请重新选择',
            code: 'image_invalid',
          );
        }
        if (chunk == 'ANIM' ||
            chunk == 'ANMF' ||
            (chunk == 'VP8X' && size > 0 && (bytes[offset + 8] & 2) != 0)) {
          throw const ImageImportException(
            '暂不支持动态 WebP，请选择静态图片',
            code: 'format_unsupported',
          );
        }
        offset = end + (size % 2);
      }
      if (offset != bytes.length) {
        throw const ImageImportException('照片已损坏，请重新选择', code: 'image_invalid');
      }
      return 'image/webp';
    }
    throw const ImageImportException(
      '暂不支持这种格式，请选择 JPEG、PNG 或静态 WebP 图片',
      code: 'format_unsupported',
    );
  }

  bool _sameBytes(List<int> first, List<int> second) {
    if (first.length != second.length) return false;
    for (var i = 0; i < first.length; i++) {
      if (first[i] != second[i]) return false;
    }
    return true;
  }

  Future<void> _clearJournalQuietly() async {
    try {
      await _store.clearJournal();
    } catch (_) {
      // 保留可幂等恢复的日志，不把已提交照片显示成失败
    }
  }

  Future<T> _exclusive<T>(Future<T> Function() action) async {
    if (_otherImportPending != null && await _otherImportPending()) {
      throw const ImageImportException(
        '还有一段视频待保存，请先回到原地点重试',
        code: 'pending_import',
      );
    }
    final gate = _pickerGate;
    if (gate != null && !gate.acquire()) {
      throw const ImageImportException('正在保存素材，请稍候', code: 'busy');
    }
    if (!_activeJournals.add(_store.journalKey)) {
      gate?.release();
      throw const ImageImportException('正在保存照片，请稍候', code: 'busy');
    }
    try {
      return await action();
    } on ImageImportException {
      rethrow;
    } catch (_) {
      throw const ImageImportException('照片导入失败，请重试', code: 'import_failed');
    } finally {
      _activeJournals.remove(_store.journalKey);
      gate?.release();
      // 退出后重新打开同一事件的页面，也能在提交完成后重读真实数量
      notifyListeners();
    }
  }
}
