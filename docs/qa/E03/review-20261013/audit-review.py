"""主 agent 只读核对交付截图、原正式测试、隔离安装包及测试数据库"""
import difflib
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess

from PIL import Image

root = Path(__file__).resolve().parents[4]
out = Path(__file__).resolve().parent
qa = root / 'docs/qa/E03'


def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


delivery = read(qa / 'logs/delivery-audit.json')
images = []
for entry in delivery['screenshots']:
    path = root / entry['path']
    with Image.open(path) as bitmap:
        dimensions = list(bitmap.size)
        bitmap.verify()
    images.append({
        'path': entry['path'],
        'dimensions': dimensions,
        'hashMatches': digest(path) == entry['sha256'],
        'dimensionsMatch': dimensions == entry['size'],
    })

tests = []
baseline = root / '.runtime/e03-baseline-20261012'
for entry in read(baseline / 'sources.json'):
    path = entry['path'].replace('\\', '/')
    if path.startswith('app/test/') and not path.startswith('app/test/support/'):
        tests.append({'path': path, 'unchanged': digest(root / path) == entry['sha256']})
database_path = Path('app/test/database_test.dart')
old = (baseline / database_path).read_text(encoding='utf-8').splitlines()
new = (root / database_path).read_text(encoding='utf-8').splitlines()
(out / 'database-test-baseline.diff').write_text(
    '\n'.join(difflib.unified_diff(old, new, fromfile='E03 开工基线', tofile='当前正式测试')) + '\n',
    encoding='utf-8',
)

adb = r'D:\yixing-tools\android-sdk\platform-tools\adb.exe'


def device(*args, check=True):
    return subprocess.run([adb, '-s', 'emulator-5554', *args], check=check, capture_output=True, timeout=45)


pid = device('shell', 'pidof', 'com.yixing.app.e03qa', check=False)
device_db = {'appProcessRunning': bool(pid.stdout.strip()), 'readOnlyExport': False}
if not pid.stdout.strip():
    database = out / 'installed-e03-qa-v2.db'
    # 仅从已停止的隔离测试包读取，不停止/清理其他应用
    content = device('exec-out', 'run-as', 'com.yixing.app.e03qa', 'cat', 'databases/e03_qa_v2.db').stdout
    database.write_bytes(content)
    connection = sqlite3.connect(database.as_uri() + '?mode=ro', uri=True)
    device_db = {
        'appProcessRunning': False,
        'readOnlyExport': True,
        'databaseSha256': digest(database),
        'version': connection.execute('PRAGMA user_version').fetchone()[0],
        'integrity': connection.execute('PRAGMA integrity_check').fetchall(),
        'foreignKeyErrors': connection.execute('PRAGMA foreign_key_check').fetchall(),
        'mediaCounts': connection.execute('SELECT media_type, COUNT(*) FROM media GROUP BY media_type').fetchall(),
        'mediaRows': connection.execute('SELECT id, trip_id, event_id, media_type, local_path, byte_size, sort_order, duration_ms, video_width, video_height, video_rotation, video_codec FROM media ORDER BY id').fetchall(),
    }
    connection.close()

report = {'images': images, 'originalTests': tests, 'deviceDatabase': device_db}
(out / 'evidence-audit.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({
    'screenshots': len(images),
    'windowsScreenshots': sum(e['path'].startswith('docs/qa/E03/windows-final/') for e in images),
    'screenshotMismatches': [e for e in images if not e['hashMatches'] or not e['dimensionsMatch']],
    'originalTests': len(tests),
    'changedOriginalTests': [e['path'] for e in tests if not e['unchanged']],
    'deviceDatabase': {k: v for k, v in device_db.items() if k != 'mediaRows'},
}, ensure_ascii=False, indent=2))
