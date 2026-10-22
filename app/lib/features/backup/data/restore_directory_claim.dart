import 'dart:ffi';
import 'dart:convert';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as paths;

import '../../../core/utils/uuid_v4.dart';

/// 原子 mkdir 认领新目录，随机锚点和所有权标记用于识别异步阶段间的目录替换
class RestoreDirectoryClaim {
  RestoreDirectoryClaim._(this.target, this.anchor, this._token);
  final Directory target;
  final Directory anchor;
  final String _token;
  final Set<String> _owned = {};
  bool _journalCreated = false;
  static const _marker = '.restore-owner';

  static Future<RestoreDirectoryClaim> prepare(Directory target) async {
    checkTree(target.parent);
    // 父锚点也使用兼容长路径的独占 mkdir，不能退回幂等创建
    final anchor = Directory(
      paths.join(target.parent.path, '.yixing-restore-claim-${newUuidV4()}'),
    );
    _createExclusive(anchor);
    final claim = RestoreDirectoryClaim._(target, anchor, newUuidV4());
    claim._mark(anchor);
    claim._verifyParent();
    return claim;
  }

  void _mark(Directory directory) {
    final file = File(paths.join(directory.path, _marker));
    file.createSync(exclusive: true);
    file.writeAsStringSync(_token, flush: true);
  }

  bool _hasMarker(Directory directory) {
    final file = File(paths.join(directory.path, _marker));
    return FileSystemEntity.typeSync(file.path, followLinks: false) ==
            FileSystemEntityType.file &&
        file.lengthSync() == _token.length &&
        file.readAsStringSync() == _token;
  }

  void _verifyParent() {
    checkTree(target.parent);
    checkTree(anchor);
    if (!_hasMarker(anchor)) throw const FileSystemException('恢复父目录身份已改变');
  }

  /// 不能用 Directory.create 的幂等结果认领已有目录，同步阶段不让出 isolate
  void acquire() {
    _verifyParent();
    _createExclusive(target);
    _mark(target);
    _owned.add(target.path);
    verify();
  }

  void verify() {
    _verifyParent();
    if (_owned.isEmpty) throw const FileSystemException('恢复目录尚未独占认领');
    for (final path in _owned) {
      final directory = Directory(path);
      checkTree(directory);
      if (!_hasMarker(directory)) throw const FileSystemException('恢复目录归属已改变');
    }
    if (_journalCreated) {
      final file = File(paths.join(target.path, 'restore-operation.json'));
      if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          file.lengthSync() > 1024 ||
          (jsonDecode(file.readAsStringSync()) as Map)['operationId'] !=
              _token) {
        throw const FileSystemException('恢复日志归属已改变');
      }
    }
  }

  bool get owned {
    try {
      verify();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 首次日志必须独占创建，后续只更新仍带本次标记的日志，不能覆盖未知标记
  void writeJournal(String state) {
    verify();
    final file = File(paths.join(target.path, 'restore-operation.json'));
    if (!_journalCreated) {
      if (state != 'preparing') throw const FileSystemException('恢复日志尚未认领');
      file.createSync(exclusive: true);
      _journalCreated = true;
    }
    file.writeAsStringSync(
      jsonEncode({
        'kind': 'isolated-restore-v1',
        'operationId': _token,
        'state': state,
        if (state == 'failed') 'retry': 'use-new-directory',
      }),
      flush: true,
    );
  }

  /// 媒体子目录也只使用本次独占创建的对象，不能复用并发出现的未知子树
  Directory mediaDirectory(bool video) {
    verify();
    var directory = target;
    for (final part in ['media', video ? 'videos' : 'images']) {
      directory = Directory(paths.join(directory.path, part));
      if (!_owned.contains(directory.path)) {
        _createExclusive(directory);
        _mark(directory);
        _owned.add(directory.path);
      }
      verify();
    }
    return directory;
  }

  /// 只删随机锚点的自有标记和空目录，未知内容、失去身份的父目录和恢复现场保留
  void release() {
    try {
      _verifyParent();
      final children = anchor.listSync(followLinks: false);
      if (children.length != 1 ||
          children.single.path != paths.join(anchor.path, _marker)) {
        return;
      }
      File(children.single.path).deleteSync();
      anchor.deleteSync();
    } catch (_) {
      /* 目录被移动或占用时保留可识别的锚点，不扫描清理 */
    }
  }

  static void checkTree(Directory directory) {
    var current = directory.path;
    while (true) {
      if (current.contains('\u0000') ||
          FileSystemEntity.typeSync(current, followLinks: false) !=
              FileSystemEntityType.directory ||
          !paths.equals(
            Directory(current).resolveSymbolicLinksSync(),
            current,
          )) {
        throw const FileSystemException('恢复目录不能含链接、联接或异常祖先');
      }
      final parent = paths.dirname(current);
      if (parent == current) return;
      current = parent;
    }
  }

  static void _createExclusive(Directory directory) {
    if (Platform.isWindows) {
      final kernel = DynamicLibrary.open('kernel32.dll');
      final create = kernel
          .lookupFunction<
            Int32 Function(Pointer<Utf16>, Pointer<Void>),
            int Function(Pointer<Utf16>, Pointer<Void>)
          >('CreateDirectoryW');
      final lastError = kernel
          .lookupFunction<Uint32 Function(), int Function()>('GetLastError');
      // 使用扩展长度路径，不将合法长应用目录截断成另一个目标
      final pointer = nativePath(directory.path).toNativeUtf16();
      try {
        if (create(pointer, nullptr) == 0) {
          throw FileSystemException(
            '恢复目标已存在或无法独占创建',
            directory.path,
            OSError('CreateDirectoryW', lastError()),
          );
        }
      } finally {
        malloc.free(pointer);
      }
    } else {
      final library = Platform.isAndroid
          ? DynamicLibrary.open('libc.so')
          : DynamicLibrary.process();
      final mkdir = library
          .lookupFunction<
            Int32 Function(Pointer<Utf8>, Uint32),
            int Function(Pointer<Utf8>, int)
          >('mkdir');
      final pointer = directory.path.toNativeUtf8();
      try {
        if (mkdir(pointer, 448) != 0) {
          throw FileSystemException('恢复目标已存在或无法独占创建', directory.path);
        }
      } finally {
        malloc.free(pointer);
      }
    }
  }

  /// Windows 系统 mkdir 和隔离 SQLite 打开共用扩展路径，业务媒体路径仍保持原规范路径
  static String nativePath(String path) {
    if (!Platform.isWindows || path.startsWith('\\\\?\\')) return path;
    return path.startsWith(r'\\')
        ? '\\\\?\\UNC\\${path.substring(2)}'
        : '\\\\?\\$path';
  }
}
