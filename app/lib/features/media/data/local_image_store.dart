import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as paths;

import '../domain/image_import_exception.dart';

/// 持久日志保存原目标和操作 ID，选图后补入可重试的临时源路径
class ImageImportJournal {
  const ImageImportJournal({
    required this.operationId,
    required this.tripId,
    required this.eventId,
    this.sourcePath,
    this.localPath,
  });

  final String operationId;
  final String tripId;
  final String eventId;
  final String? sourcePath;
  final String? localPath;

  ImageImportJournal withFile(String path, {String? savedPath}) =>
      ImageImportJournal(
        operationId: operationId,
        tripId: tripId,
        eventId: eventId,
        sourcePath: path,
        localPath: savedPath ?? localPath,
      );

  Map<String, Object?> toJson() => {
    'operationId': operationId,
    'tripId': tripId,
    'eventId': eventId,
    'sourcePath': sourcePath,
    'localPath': localPath,
  };

  factory ImageImportJournal.fromJson(Map<String, dynamic> value) {
    final id = value['operationId'] as String;
    if (!RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(id) ||
        (value['tripId'] as String).isEmpty ||
        (value['eventId'] as String).isEmpty) {
      throw const FormatException('图片导入日志无效');
    }
    return ImageImportJournal(
      operationId: id,
      tripId: value['tripId'] as String,
      eventId: value['eventId'] as String,
      sourcePath: value['sourcePath'] as String?,
      localPath: value['localPath'] as String?,
    );
  }
}

/// 只管理本次导入文件和单操作日志，不扫描或清理已有媒体库
class LocalImageStore {
  LocalImageStore({
    required this._directoryProvider,
    required this.journalPath,
  });

  final Future<Directory> Function() _directoryProvider;
  final String journalPath;
  String get journalKey => paths.normalize(paths.absolute(journalPath));

  Future<ImageImportJournal?> readJournal() async {
    final file = File(journalPath);
    if (!await file.exists()) return null;
    try {
      final value = jsonDecode(await file.readAsString());
      return ImageImportJournal.fromJson(value as Map<String, dynamic>);
    } catch (_) {
      throw const ImageImportException(
        '上次照片导入的记录无法读取，请稍后重试',
        code: 'journal_failed',
      );
    }
  }

  Future<void> writeJournal(ImageImportJournal journal) async {
    try {
      final file = File(journalPath);
      await file.parent.create(recursive: true);
      // 先刷盘再原子替换，避免写了一半的目标日志绑定到其他事件
      final temporary = File('$journalPath.tmp');
      await temporary.writeAsString(jsonEncode(journal.toJson()), flush: true);
      await temporary.rename(journalPath);
    } catch (_) {
      throw const ImageImportException(
        '照片保存记录暂时无法写入，请重试',
        code: 'journal_failed',
      );
    }
  }

  Future<void> clearJournal() async {
    final file = File(journalPath);
    if (await file.exists()) await file.delete();
  }

  Future<String> imagePath(String operationId, String extension) async {
    final directory = await _directoryProvider();
    await directory.create(recursive: true);
    return paths.join(directory.path, '$operationId.$extension');
  }

  /// 新文件独占创建，只复制用户选择的内容，不覆盖相册原件
  Future<void> copyImage(XFile source, String localPath, int maxBytes) async {
    final file = File(localPath);
    await file.create(exclusive: true);
    try {
      final output = await file.open(mode: FileMode.writeOnly);
      try {
        var byteSize = 0;
        await for (final chunk in source.openRead()) {
          byteSize += chunk.length;
          if (byteSize > maxBytes) {
            throw ImageImportException(
              '照片文件过大，请选择不超过 ${(maxBytes / (1024 * 1024)).toStringAsFixed(0)} MiB 的图片',
              code: 'file_too_large',
            );
          }
          await output.writeFrom(chunk);
        }
        await output.flush();
      } finally {
        await output.close();
      }
    } catch (_) {
      // 只有独占创建成功的本次文件可清理，不删除先前存在的同名文件
      try {
        await file.delete();
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> deleteNewFile(String localPath) async {
    final file = File(localPath);
    if (await file.exists()) await file.delete();
  }
}
