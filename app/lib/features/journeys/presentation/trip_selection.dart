import 'package:flutter/foundation.dart';

/// 仅保存本次导航明确选择的旅程，不持久化、不改变旅程或采集状态
class TripSelection extends ChangeNotifier {
  String? tripId;

  void select(String? id) {
    if (tripId == id) return;
    tripId = id;
    notifyListeners();
  }

  /// 详情返回后让仍显示的页面重新读取，删除和状态变化均从数据库确认
  void refresh() => notifyListeners();
}
