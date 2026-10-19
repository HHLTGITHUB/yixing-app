"""停止状态下只读导出 E03 隔离测试库，安装前保留可恢复的沙箱副本"""
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess
import sys

sys.stdout.reconfigure(encoding='utf-8')
root = Path(__file__).resolve().parents[4]
out = Path(__file__).resolve().parent
backup = root / '.runtime/e03-fix-device-backup-20261013'
backup.mkdir(exist_ok=True)
stage = sys.argv[1]
if stage not in ('before', 'after'):
    raise ValueError('阶段必须为 before 或 after')
adb = r'D:\yixing-tools\android-sdk\platform-tools\adb.exe'
package = 'com.yixing.app.e03qa'


def device(*args, check=True):
    return subprocess.run([adb, '-s', 'emulator-5554', *args],
                          capture_output=True, check=check, timeout=45)


def digest(data):
    return hashlib.sha256(data).hexdigest().upper()


if device('shell', 'pidof', package, check=False).stdout.strip():
    raise RuntimeError('只读取已停止的隔离包，不在运行时复制 SQLite')
report_path = out / f'device-{stage}.json'
if report_path.exists():
    raise RuntimeError('不覆盖已有设备审计')
if stage == 'before':
    archive = backup / 'sandbox-before.tar'
    if archive.exists():
        raise RuntimeError('不覆盖安装前沙箱备份')
    # app_flutter/flutter_assets 是 APK 解包缓存，持久库、素材和配置单独保留
    archive.write_bytes(device('exec-out', 'run-as', package, 'tar', 'cf', '-',
                              'databases', 'files', 'shared_prefs').stdout)
database = backup / f'{stage}.sqlite'
content = device('exec-out', 'run-as', package, 'cat', 'databases/e03_qa_v2.db').stdout
database.write_bytes(content)
connection = sqlite3.connect(database.as_uri() + '?mode=ro', uri=True)
connection.row_factory = sqlite3.Row
rows = [dict(r) for r in connection.execute('SELECT * FROM media ORDER BY id')]
media_files = []
for row in rows:
    result = device('exec-out', 'run-as', package, 'cat', row['local_path'], check=False)
    media_files.append({'id': row['id'], 'exists': result.returncode == 0,
                        'sha256': digest(result.stdout) if result.returncode == 0 else None,
                        'bytes': len(result.stdout) if result.returncode == 0 else None})
apk = device('shell', 'pm', 'path', package).stdout.decode().strip().removeprefix('package:')
report = {
    'package': package, 'stage': stage, 'readOnlyStoppedExport': True,
    'androidVersion': device('shell', 'getprop', 'ro.build.version.release').stdout.decode().strip(),
    'api': device('shell', 'getprop', 'ro.build.version.sdk').stdout.decode().strip(),
    'accelerometerRotation': device('shell', 'settings', 'get', 'system', 'accelerometer_rotation').stdout.decode().strip(),
    'userRotation': device('shell', 'settings', 'get', 'system', 'user_rotation').stdout.decode().strip(),
    'installedApkSha256': device('shell', 'sha256sum', apk).stdout.decode().split()[0].upper(),
    'databaseSha256': digest(content),
    'databaseVersion': connection.execute('PRAGMA user_version').fetchone()[0],
    'integrity': [list(r) for r in connection.execute('PRAGMA integrity_check')],
    'foreignKeyErrors': [list(r) for r in connection.execute('PRAGMA foreign_key_check')],
    'mediaCounts': [list(r) for r in connection.execute('SELECT media_type, COUNT(*) FROM media GROUP BY media_type')],
    'mediaRows': rows, 'mediaFiles': media_files,
}
connection.close()
if stage == 'after':
    native = json.loads(device('exec-out', 'run-as', package, 'cat', 'files/e03-native-evidence.json').stdout)
    (out / 'native-evidence.json').write_text(json.dumps(native, ensure_ascii=False, indent=2), encoding='utf-8')
    report['nativeInvalidSamplesRejected'] = all(e.get('matches') is True for e in native if 'error' in e)
    before = json.loads((out / 'device-before.json').read_text(encoding='utf-8'))
    report['matchesBefore'] = {key: report[key] == before[key] for key in
                              ('mediaRows', 'mediaFiles', 'databaseVersion', 'accelerometerRotation', 'userRotation')}
report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({k: v for k, v in report.items() if k not in ('mediaRows', 'mediaFiles')}, ensure_ascii=False, indent=2))
