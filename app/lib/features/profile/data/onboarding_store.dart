import 'dart:io';

/// 引导进度独立保存在数据库旁的标记文件，不存业务同意或系统权限
class OnboardingStore {
  OnboardingStore(String databasePath)
    : _file = File('$databasePath.onboarding');

  final File _file;

  Future<bool> hasSeen() async {
    try {
      return await _file.readAsString() == 'seen';
    } on FileSystemException {
      // 首装、标记丢失或无法读取时仍展示可跳过说明，不阻止浏览
      return false;
    } on FormatException {
      // 标记内容损坏时重新说明，不影响正常打开本机记录
      return false;
    }
  }

  Future<void> markSeen() async {
    await _file.writeAsString('seen', flush: true);
  }
}
