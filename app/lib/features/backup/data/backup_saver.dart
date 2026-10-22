import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/uuid_v4.dart';
import 'local_backup_service.dart';

abstract class BackupSaver {
  Future<String> destination();
  Future<String?> save(BackupArtifact artifact);
}

/// Android 交给系统创建文档；桌面独占写入可取得的下载目录
class PlatformBackupSaver implements BackupSaver {
  static const channel = MethodChannel('com.yixing.app/backup');

  @override
  Future<String> destination() async {
    if (Platform.isAndroid) return '生成后由系统选择保存位置，可取消';
    if (Platform.isIOS) return '此平台暂未接入备份保存';
    final downloads = await getDownloadsDirectory();
    if (downloads == null) throw const BackupException('无法取得下载目录');
    return downloads.path;
  }

  @override
  Future<String?> save(BackupArtifact artifact) async {
    if (Platform.isAndroid) {
      return channel.invokeMethod<String>('save', {
        'path': artifact.file.path,
        'sha256': artifact.sha256Hex,
        'name': '忆行备份-${newUuidV4()}.yxb',
      });
    }
    if (Platform.isIOS) throw const BackupException('此平台暂未接入备份保存，未导出');
    return saveBackupToDirectory(artifact, Directory(await destination()));
  }
}

/// 保存成功须重新核对用户可取得的文件，独占新文件避免覆盖已有备份
Future<String> saveBackupToDirectory(
  BackupArtifact artifact,
  Directory directory,
) async {
  if (!await directory.exists()) throw const BackupException('保存目录不存在，未导出');
  final file = File(paths.join(directory.path, 'yixing-${newUuidV4()}.yxb'));
  await file.create(exclusive: true);
  try {
    final output = await file.open(mode: FileMode.writeOnly);
    try {
      await for (final chunk in artifact.file.openRead()) {
        await output.writeFrom(chunk);
      }
      await output.flush();
    } finally {
      await output.close();
    }
    if (await file.length() != await artifact.file.length() ||
        await BackupContainer.hash(file) != artifact.sha256Hex) {
      throw const BackupException('保存后的文件校验失败，未导出');
    }
    return file.path;
  } catch (_) {
    try {
      await file.delete();
    } catch (_) {
      /* 仅本次新文件，失败时提示用户检查保存目录 */
    }
    throw const BackupException('保存失败，请检查空间和保存目录，可能留有不完整文件');
  }
}
