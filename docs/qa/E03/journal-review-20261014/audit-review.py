"""独立只读复核修复源码、APK、历史证据及已停止的 E03 隔离包数据"""
import difflib
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess
import sys

from PIL import Image

sys.stdout.reconfigure(encoding='utf-8')
root = Path(__file__).resolve().parents[4]
out = Path(__file__).resolve().parent
delivery = root / 'docs/qa/E03/journal-fix-20261014'
fixed = root / '.runtime/e03-journal-fix-delivery-20261014'
baseline = root / '.runtime/e03-journal-fix-baseline-20261014'


def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


manifest = read(delivery / 'delivery-source-manifest.json')
source_mismatches = []
for entry in manifest:
    name = entry['path'].replace('\\', '/')
    if digest(root / name) != entry['sha256'] or digest(fixed / 'source' / name) != entry['sha256']:
        source_mismatches.append(name)
baseline_tests = []
production_changes = []
diff = []
for entry in read(baseline / 'sources.json'):
    name = entry['path'].replace('\\', '/')
    unchanged = digest(root / name) == entry['sha256']
    if name.startswith('app/test/'):
        baseline_tests.append({'path': name, 'unchanged': unchanged})
    if name.startswith('app/lib/') and not unchanged:
        production_changes.append(name)
        diff.extend(difflib.unified_diff(
            (baseline / name).read_text(encoding='utf-8').splitlines(),
            (root / name).read_text(encoding='utf-8').splitlines(),
            fromfile='修复前/' + name, tofile='当前/' + name, lineterm='',
        ))
(out / 'verified-production.diff').write_text('\n'.join(diff) + '\n', encoding='utf-8')
apks = []
for entry in read(delivery / 'delivery-apks.json'):
    apks.append({**entry, 'workingMatches': digest(root / entry['source']) == entry['sha256'],
                 'fixedMatches': digest(Path(entry['fixedPath'])) == entry['sha256']})
old_apks = [{**e, 'unchanged': digest(root / e['path']) == e['sha256']}
            for e in read(baseline / 'apks.json') if 'e03-delivery-20261012' in e['path'] or 'e03-fix-delivery-20261013' in e['path']]
images = []
image_entries = read(root / 'docs/qa/E03/logs/delivery-audit.json')['screenshots']
image_entries += read(root / 'docs/qa/E03/fix-20261013/delivery-audit.json')['newScreenshotFiles']
for entry in image_entries:
    path = root / entry['path']
    with Image.open(path) as bitmap:
        dimensions = list(bitmap.size)
        bitmap.verify()
    images.append({'path': entry['path'], 'matches': digest(path) == entry['sha256'] and
                   dimensions == entry.get('size', entry.get('dimensions'))})

adb = r'D:\yixing-tools\android-sdk\platform-tools\adb.exe'
package = 'com.yixing.app.e03qa'


def device(*args, check=True):
    return subprocess.run([adb, '-s', 'emulator-5554', *args], check=check, capture_output=True, timeout=45)


device_report = {'readOnlyStoppedExport': False}
if not device('shell', 'pidof', package, check=False).stdout.strip():
    database = out / 'installed-e03-qa-v2.sqlite'
    database.write_bytes(device('exec-out', 'run-as', package, 'cat', 'databases/e03_qa_v2.db').stdout)
    connection = sqlite3.connect(database.as_uri() + '?mode=ro', uri=True)
    connection.row_factory = sqlite3.Row
    rows = [dict(r) for r in connection.execute('SELECT * FROM media ORDER BY id')]
    files = []
    for row in rows:
        response = device('exec-out', 'run-as', package, 'cat', row['local_path'], check=False)
        files.append({'id': row['id'], 'exists': response.returncode == 0,
                      'sha256': hashlib.sha256(response.stdout).hexdigest().upper() if response.returncode == 0 else None,
                      'bytes': len(response.stdout) if response.returncode == 0 else None})
    apk_path = device('shell', 'pm', 'path', package).stdout.decode().strip().removeprefix('package:')
    device_report = {
        'readOnlyStoppedExport': True,
        'installedApkSha256': device('shell', 'sha256sum', apk_path).stdout.decode().split()[0].upper(),
        'databaseSha256': digest(database),
        'databaseVersion': connection.execute('PRAGMA user_version').fetchone()[0],
        'integrity': [list(r) for r in connection.execute('PRAGMA integrity_check')],
        'foreignKeyErrors': [list(r) for r in connection.execute('PRAGMA foreign_key_check')],
        'mediaCounts': [list(r) for r in connection.execute('SELECT media_type, COUNT(*) FROM media GROUP BY media_type')],
        'mediaRows': rows, 'mediaFiles': files,
        'accelerometerRotation': device('shell', 'settings', 'get', 'system', 'accelerometer_rotation').stdout.decode().strip(),
        'userRotation': device('shell', 'settings', 'get', 'system', 'user_rotation').stdout.decode().strip(),
    }
    before = read(root / 'docs/qa/E03/fix-review-20261014/device-audit.json')
    device_report['matchesDelivery'] = {k: device_report[k] == before[k] for k in
                                       ['mediaRows', 'mediaFiles', 'databaseVersion', 'accelerometerRotation', 'userRotation', 'installedApkSha256']}
    connection.close()
(out / 'device-audit.json').write_text(json.dumps(device_report, ensure_ascii=False, indent=2), encoding='utf-8')
report = {'fixedSourceEntries': len(manifest), 'fixedSourceMismatches': source_mismatches,
          'productionChanges': production_changes, 'originalTests': baseline_tests,
          'apks': apks, 'oldFixedApks': old_apks, 'screenshots': images,
          'deviceReadOnlyExport': device_report['readOnlyStoppedExport'],
          'deviceMatchesPreviousReview': device_report.get('matchesDelivery'),
          'newQaApkInstalled': device_report.get('installedApkSha256') == apks[1]['sha256']}
(out / 'evidence-audit.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({'fixedSourceEntries': len(manifest), 'sourceMismatches': source_mismatches,
                  'productionChanges': production_changes, 'originalTests': len(baseline_tests),
                  'originalTestChanges': [e for e in baseline_tests if not e['unchanged']],
                  'apksMatch': all(e['workingMatches'] and e['fixedMatches'] for e in apks),
                  'oldApksMatch': all(e['unchanged'] for e in old_apks),
                  'screenshots': len(images), 'screenshotMismatches': [e for e in images if not e['matches']],
                  'deviceMatchesPreviousReview': device_report.get('matchesDelivery'),
          'newQaApkInstalled': device_report.get('installedApkSha256') == apks[1]['sha256']}, ensure_ascii=False, indent=2))
