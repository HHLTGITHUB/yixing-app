import 'package:path/path.dart' as paths;

/// 媒体读写与清理共享路径占用，登记同步完成，未知释放不得提前解锁
class MediaFileAccess {
  static final Map<String, int> _users = {};
  static final Set<String> _cleaning = {};

  static String _key(String path) =>
      paths.normalize(paths.absolute(path)).toLowerCase();

  static void Function() use(String path) {
    final key = _key(path);
    if (_cleaning.contains(key)) throw StateError('文件正在清理，请重新读取');
    _users[key] = (_users[key] ?? 0) + 1;
    var released = false;
    return () {
      if (released) return;
      released = true;
      final count = _users[key]! - 1;
      if (count == 0) {
        _users.remove(key);
      } else {
        _users[key] = count;
      }
    };
  }

  static Future<T> reading<T>(String path, Future<T> Function() action) async {
    final release = use(path);
    try {
      return await action();
    } finally {
      release();
    }
  }

  static void Function()? reserve(Iterable<String> paths) {
    final keys = paths.map(_key).toSet();
    if (keys.any((key) => _users.containsKey(key) || _cleaning.contains(key))) {
      return null;
    }
    _cleaning.addAll(keys);
    return () => _cleaning.removeAll(keys);
  }
}
