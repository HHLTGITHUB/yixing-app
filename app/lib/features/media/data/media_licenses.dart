import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 将播放器原生 Media3 的完整许可加入现有关于页，Dart 包许可由 Flutter 收集
void registerMediaLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['AndroidX Media3 1.9.2'],
      await rootBundle.loadString(
        'assets/licenses/androidx-media3-LICENSE.txt',
      ),
    );
  });
}
