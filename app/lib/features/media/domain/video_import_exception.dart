class VideoImportException implements Exception {
  const VideoImportException(this.message, {required this.code});
  final String message;
  final String code;
  @override
  String toString() => message;
}
