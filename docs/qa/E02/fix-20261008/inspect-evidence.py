"""核对修复运行截图，保持原交付与原复审文件不动"""
import hashlib
import json
import sys
import sqlite3
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path
from PIL import Image

sys.stdout.reconfigure(encoding='utf-8')
root = Path(__file__).resolve().parent
metadata = json.loads((root / 'logs/visual-render.json').read_text(encoding='utf-8'))
records = []
for item in metadata['screenshots']:
    path = Path(item['file'])
    with Image.open(path) as image:
        assert list(image.size) == item['size'] == item['viewport']
        image.verify()
    records.append({**item, 'bytes': path.stat().st_size, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()})
assert len(records) == 34 and not metadata['flutterErrors']
(root / 'logs/screenshots.json').write_text(json.dumps(records, ensure_ascii=False, indent=2), encoding='utf-8')
print('修复后真实 Flutter 34 张截图尺寸/哈希与异常清单核对通过')

workspace = root.parents[3]
db_root = workspace / '.runtime/e02-fix-delivery-20261008'
before_path = workspace / '.runtime/e02-fix-baseline-20261008/emulator-before.db'
def order(path):
    with sqlite3.connect(f'file:{path.as_posix()}?mode=ro', uri=True) as db:
        return db.execute("SELECT rowid, id, sort_order FROM media WHERE media_type='IMAGE' AND deleted_at IS NULL ORDER BY sort_order, id").fetchall()
before = order(before_path)
saved = order(db_root / 'emulator-after-sort.db')
restarted = order(db_root / 'emulator-after-restart-confirmed.db')
assert [row[0] for row in before] == [2, 1, 3, 4]
assert [row[0] for row in saved] == [1, 2, 3, 4] and saved == restarted
accepted = ['journal', 'preview-1', 'preview-2', 'journal-return', 'detail', 'sort-before', 'sort-draft', 'sort-saved', 'restart-home-confirmed', 'restart-list-confirmed', 'restart-journal-confirmed', 'detail-after-restart-confirmed']
android = []
for name in accepted:
    xml_path = root / 'logs/android' / f'{name}.xml'
    tree = ET.fromstring(xml_path.read_bytes())
    descriptions = [node.get('content-desc', '') for node in tree.findall('.//node')]
    packages = {node.get('package') for node in tree.findall('.//node') if node.get('text') or node.get('content-desc')}
    assert packages == {'com.yixing.app.e02qa'}, (name, packages)
    if name.startswith('preview-'):
        assert f'{name[-1]} / 4' in descriptions
    if name in ['detail', 'sort-saved', 'detail-after-restart-confirmed']:
        assert '地点事件' in descriptions and '共 4 张' in descriptions
    png = root / 'logs/android' / f'{name}.png'
    with Image.open(png) as image:
        assert image.size == (1080, 2400)
    android.append({'file': str(png), 'size': [1080, 2400], 'bytes': png.stat().st_size, 'sha256': hashlib.sha256(png.read_bytes()).hexdigest()})
evidence = {'device': 'Android 15 / API 35 / sdk_gphone64_x86_64 / emulator-5554', 'font': 'Android 系统默认字体', 'dpr': 2.625, 'fontScale': 1.0, 'package': 'com.yixing.app.e02qa', 'updateInstall': True, 'before': before, 'saved': saved, 'afterForceStopRestart': restarted, 'screenshots': android, 'notVerified': ['真实手机', '双指缩放手势', '系统相册/权限', '选择中 Activity/系统进程回收', '低内存', 'iOS', '两项竞态在模拟器的复现']}
(root / 'logs/emulator-evidence.json').write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding='utf-8')
print('独立包 12 张模拟器有效截图核对通过，排序 [2,1,3,4] → [1,2,3,4]，停止重开后保持')

artifacts = json.loads((root.parent / 'logs/fix-20261008/artifacts.json').read_text(encoding='utf-8-sig'))
kernel_records = []
for artifact in artifacts['artifacts']:
    path = Path(artifact['fixedPath'])
    assert hashlib.sha256(path.read_bytes()).hexdigest().upper() == artifact['sha256']
    with zipfile.ZipFile(path) as apk:
        kernel = apk.read('assets/flutter_assets/kernel_blob.bin')
        checks = {name: name.encode() in kernel for name in ['ThumbnailRequest', 'PreviewRequest', 'request_cancelled', '_selectDate']}
        assert all(checks.values()), checks
        kernel_records.append({'file': str(path), 'kernelSha256': hashlib.sha256(kernel).hexdigest(), 'markers': checks})
(root / 'logs/apk-content-checks.json').write_text(json.dumps(kernel_records, ensure_ascii=False, indent=2), encoding='utf-8')
print('两份新固定 APK 中均存在请求句柄、取消状态和日期选择修复标记')
