import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'package:yixing_app/features/media/data/video_platform.dart';
import 'package:yixing_app/features/media/domain/video_media.dart';
import 'e02_fixture.dart';

/// 单元测试使用明确标记的容器头和原生边界替身，不能作为真实解码证据
class E03Fixture {
  E03Fixture(this.base, this.source);
  final E02Fixture base;
  final File source;
  final picker = E03Picker();
  final platform = E03Platform();
  late final store = LocalVideoStore(
    directoryProvider: () async => Directory('${base.root.path}/videos'),
    journalPath: '${base.root.path}/video.json',
  );
  static Future<E03Fixture> open() async {
    final base = await E02Fixture.open();
    final source = await File('${base.root.path}/unit-only.mp4').writeAsBytes([
      0,
      0,
      0,
      24,
      102,
      116,
      121,
      112,
      105,
      115,
      111,
      109,
      ...List.filled(131072, 42),
    ]);
    final f = E03Fixture(base, source);
    f.picker.next = () async => XFile(source.path);
    return f;
  }

  VideoImportService service({
    VideoImportLimits limits = const VideoImportLimits(),
    String Function()? idGenerator,
    LocalVideoStore? store,
  }) => VideoImportService(
    repository: base.media,
    picker: picker,
    store: store ?? this.store,
    platform: platform,
    limits: limits,
    idGenerator: idGenerator,
  );
}

class E03Picker implements VideoPickerAdapter {
  Future<XFile?> Function() next = () async => null;
  Future<XFile?> Function() recovered = () async => null;
  int calls = 0;
  int recoverCalls = 0;
  @override
  Future<XFile?> pickVideo() {
    calls++;
    return next();
  }

  @override
  Future<XFile?> recoverLostVideo() {
    recoverCalls++;
    return recovered();
  }
}

class E03Platform implements VideoPlatform {
  @override
  bool supported = true;
  VideoMetadata metadata = const VideoMetadata(
    durationMs: 8000,
    width: 1280,
    height: 720,
    rotation: 0,
    codec: 'h264',
  );
  Future<VideoMetadata> Function(String)? inspectAction;
  Future<Uint8List> Function(String, int)? coverAction;
  int reads = 0;
  int covers = 0;
  @override
  Future<VideoMetadata> inspect(String path) async {
    reads++;
    return inspectAction == null ? metadata : inspectAction!(path);
  }

  @override
  Future<Uint8List> cover(String path, int maxEdge) {
    covers++;
    return coverAction!(path, maxEdge);
  }
}
