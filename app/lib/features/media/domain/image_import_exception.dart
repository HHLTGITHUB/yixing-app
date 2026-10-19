/// 导入和查询错误使用自然中文，code 供流程判定而非直接展示
class ImageImportException implements Exception {
  const ImageImportException(this.message, {required this.code});

  final String message;
  final String code;

  @override
  String toString() => message;
}
