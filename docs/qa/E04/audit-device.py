"""核对新隔离 APK 与前后数据包，不解压软链接或写入设备"""
from pathlib import Path
import hashlib
import json
import subprocess
import tarfile
import sys

sys.stdout.reconfigure(encoding='utf-8')
root = Path('D:/yixing-app')
before = root / '.runtime/e04-device-installed-20261014'
after = root / '.runtime/e04-device-after-20261014'
expected = json.loads((root / 'docs/qa/E04/delivery-apks.json').read_text(encoding='utf-8'))[1]['sha256']
with (before / 'installed.apk').open('rb') as stream:
    actual = hashlib.file_digest(stream, 'sha256').hexdigest()
data_before = (before / 'app-data.tar').read_bytes()
data_after = (after / 'app-data.tar').read_bytes()
with tarfile.open(after / 'app-data.tar') as archive:
    names = archive.getnames()
exit_info = (root / 'docs/qa/E04/android/final-exit-info.log').read_text(encoding='utf-8')
record = {
    'package': 'com.yixing.app.e04qa',
    'installedSha256': actual,
    'fixedQaSha256': expected,
    'apkMatches': actual == expected,
    'initialDataTar': str(before / 'app-data.tar'),
    'afterDataTar': str(after / 'app-data.tar'),
    'dataBytes': len(data_after),
    'dataMatches': data_before == data_after,
    'dataSha256': hashlib.sha256(data_after).hexdigest(),
    'dataMembers': names,
    'databasePresent': any(name.endswith('yixing.db') for name in names),
    'initializationTimeouts': exit_info.count('reason=7 (INITIALIZATION FAILURE)'),
    'validAndroidScreenshots': len(list((root / 'docs/qa/E04/android').glob('*.png'))),
    'functionalResult': '未取得有效 Flutter 页面，设备交互与原生数据库运行不计通过',
}
adb = 'D:/yixing-tools/android-sdk/platform-tools/adb.exe'
settings = {}
for key in ['font_scale', 'user_rotation', 'accelerometer_rotation']:
    try:
        settings[key] = subprocess.check_output([adb, '-s', 'emulator-5554', 'shell', 'settings', 'get', 'system', key], timeout=25).decode().strip()
    except Exception as error:
        settings[key] = f'读取未完成：{type(error).__name__}'
record['settingsAfter'] = settings
(root / 'docs/qa/E04/android/device-audit.json').write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding='utf-8')
assert actual == expected and data_before == data_after
assert record['initializationTimeouts'] == 3
print(json.dumps(record, ensure_ascii=False, indent=2))
