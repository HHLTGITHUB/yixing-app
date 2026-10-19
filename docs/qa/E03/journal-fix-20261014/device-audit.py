"""仅只读核对已停止的旧隔离包，明确区分本轮新构建与设备上旧安装包"""
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess
import sys

sys.stdout.reconfigure(encoding='utf-8')
root = Path(__file__).resolve().parents[4]
out = Path(__file__).resolve().parent
adb = r'D:\yixing-tools\android-sdk\platform-tools\adb.exe'
package = 'com.yixing.app.e03qa'


def device(*args, check=True):
    return subprocess.run([adb, '-s', 'emulator-5554', *args], capture_output=True,
                          check=check, timeout=45)


if device('shell', 'pidof', package, check=False).stdout.strip():
    raise RuntimeError('只读取已停止的隔离包，不操作正在运行的应用')
backup = root / '.runtime/e03-journal-fix-baseline-20261014/device-before.sqlite'
if backup.exists():
    raise RuntimeError('不覆盖设备只读导出')
content = device('exec-out', 'run-as', package, 'cat', 'databases/e03_qa_v2.db').stdout
backup.write_bytes(content)
connection = sqlite3.connect(backup.as_uri() + '?mode=ro', uri=True)
connection.row_factory = sqlite3.Row
rows = [dict(r) for r in connection.execute('SELECT * FROM media ORDER BY id')]
files = []
for row in rows:
    result = device('exec-out', 'run-as', package, 'cat', row['local_path'], check=False)
    files.append({'id': row['id'], 'exists': result.returncode == 0,
                  'sha256': hashlib.sha256(result.stdout).hexdigest().upper() if result.returncode == 0 else None,
                  'bytes': len(result.stdout) if result.returncode == 0 else None})
apk_path = device('shell', 'pm', 'path', package).stdout.decode().strip().removeprefix('package:')
report = {
    'readOnlyStoppedExport': True,
    'installedApkSha256': device('shell', 'sha256sum', apk_path).stdout.decode().split()[0].upper(),
    'databaseSha256': hashlib.sha256(content).hexdigest().upper(),
    'databaseVersion': connection.execute('PRAGMA user_version').fetchone()[0],
    'integrity': [list(r) for r in connection.execute('PRAGMA integrity_check')],
    'foreignKeyErrors': [list(r) for r in connection.execute('PRAGMA foreign_key_check')],
    'mediaCounts': [list(r) for r in connection.execute('SELECT media_type, COUNT(*) FROM media GROUP BY media_type')],
    'mediaRows': rows, 'mediaFiles': files,
    'accelerometerRotation': device('shell', 'settings', 'get', 'system', 'accelerometer_rotation').stdout.decode().strip(),
    'userRotation': device('shell', 'settings', 'get', 'system', 'user_rotation').stdout.decode().strip(),
}
connection.close()
previous = json.loads((root / 'docs/qa/E03/fix-review-20261014/device-audit.json').read_text(encoding='utf-8'))
report['matchesReview'] = {key: report[key] == previous[key] for key in
                           ('mediaRows', 'mediaFiles', 'databaseVersion', 'accelerometerRotation', 'userRotation', 'installedApkSha256')}
(out / 'device-audit.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({k: v for k, v in report.items() if k not in ('mediaRows', 'mediaFiles')}, ensure_ascii=False, indent=2))
assert all(report['matchesReview'].values())
assert report['integrity'] == [['ok']] and not report['foreignKeyErrors']
