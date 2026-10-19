/// 图片和视频共享系统选择器，日志仍各自保存原目标
class MediaPickerGate {
  bool busy = false;
  bool acquire() {
    if (busy) return false;
    busy = true;
    return true;
  }

  void release() => busy = false;
}
