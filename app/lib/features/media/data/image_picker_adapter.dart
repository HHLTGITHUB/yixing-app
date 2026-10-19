import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/image_import_exception.dart';

/// 系统选择器适配，测试只替换选择结果，不替换文件和数据库行为
abstract class ImagePickerAdapter {
  Future<XFile?> pickImage();
  Future<XFile?> recoverLostImage();
}

class SystemImagePickerAdapter implements ImagePickerAdapter {
  SystemImagePickerAdapter({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<XFile?> pickImage() => _run(
    () => _picker.pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    ),
  );

  @override
  Future<XFile?> recoverLostImage() => _run(() async {
    final response = await _picker.retrieveLostData();
    if (response.exception != null) throw response.exception!;
    if (response.isEmpty) return null;
    final files = response.files;
    if (files == null || files.isEmpty) return null;
    // 本批只选择单张图片，异常多文件不能猜测其中一张的原目标
    if (files.length != 1 || response.type != RetrieveType.image) {
      throw const ImageImportException(
        '上次选择的内容无法恢复，请重新选择照片',
        code: 'recovery_invalid',
      );
    }
    return files.single;
  });

  Future<XFile?> _run(Future<XFile?> Function() action) async {
    try {
      return await action();
    } on ImageImportException {
      rethrow;
    } on PlatformException catch (error) {
      if (const {
        'photo_access_denied',
        'photo_access_restricted',
        'camera_access_denied',
        'camera_access_restricted',
        'permission_denied',
      }.contains(error.code)) {
        throw const ImageImportException(
          '未获得所选照片的访问许可，请在系统设置中检查后重试',
          code: 'permission_denied',
        );
      }
      throw const ImageImportException(
        '系统照片选择器暂时无法打开，请重试',
        code: 'picker_failed',
      );
    } on MissingPluginException {
      throw const ImageImportException(
        '当前平台暂不支持选择照片',
        code: 'platform_unsupported',
      );
    } on UnimplementedError {
      throw const ImageImportException(
        '当前平台暂不支持选择照片',
        code: 'platform_unsupported',
      );
    }
  }
}
