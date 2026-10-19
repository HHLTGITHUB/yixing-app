import 'dart:io';
import 'package:flutter/services.dart';
import '../domain/video_import_exception.dart';
import '../domain/video_media.dart';

/// 原生读取器只接收本机路径，封面按指定最长边生成且不创建播放器
abstract class VideoPlatform {
  bool get supported;
  Future<VideoMetadata> inspect(String path);
  Future<Uint8List> cover(String path, int maxEdge);
}

class NativeVideoPlatform implements VideoPlatform {
  static const _channel = MethodChannel('com.yixing.app/video-media');
  @override
  bool get supported => Platform.isAndroid || Platform.isIOS;
  @override
  Future<VideoMetadata> inspect(String path) async {
    if (!supported) {
      throw const VideoImportException(
        '当前平台暂不支持视频导入，请在 Android 或 iOS 上选择视频',
        code: 'platform_unsupported',
      );
    }
    try {
      return VideoMetadata.fromMap(
        (await _channel.invokeMapMethod<Object?, Object?>('inspect', {
          'path': path,
        }))!,
      );
    } on PlatformException catch (error) {
      throw VideoImportException(
        error.code == 'dimensions_too_large'
            ? '视频尺寸过大，请选择不超过 1080p 的视频'
            : error.code == 'format_unsupported'
            ? '暂不支持这种视频，请选择 MP4 或 MOV 格式的 H.264 视频，音轨需为 AAC'
            : '视频已损坏或无法读取，请重新选择',
        code: error.code,
      );
    }
  }

  @override
  Future<Uint8List> cover(String path, int maxEdge) async {
    if (!supported) {
      throw const VideoImportException(
        '当前平台暂不支持生成视频封面',
        code: 'platform_unsupported',
      );
    }
    return (await _channel.invokeMethod<Uint8List>('cover', {
      'path': path,
      'maxEdge': maxEdge,
    }))!;
  }
}
