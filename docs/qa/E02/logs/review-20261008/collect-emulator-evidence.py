"""只读取本轮新安装的隔离包数据与截图，保存到复审目录"""
import hashlib
import json
import sqlite3
import subprocess
import sys
from pathlib import Path
from PIL import Image

sys.stdout.reconfigure(encoding='utf-8')
root = Path(__file__).resolve().parent
project = root.parents[4]
adb = 'D:/yixing-tools/android-sdk/platform-tools/adb.exe'
database = project / '.runtime/e02-review-20261008/android-e02-qa-after-sort.db'
result = subprocess.run([adb, '-s', 'emulator-5554', 'exec-out', 'run-as', 'com.yixing.app.e02qa', 'cat', 'databases/e02_qa.db'], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
database.write_bytes(result.stdout)
connection = sqlite3.connect(f'file:{database.as_posix()}?mode=ro', uri=True)
rows = connection.execute("SELECT rowid,id,sort_order FROM media WHERE media_type='IMAGE' AND deleted_at IS NULL ORDER BY sort_order,id").fetchall()
connection.close()
assert [row[0] for row in rows] == [2, 1, 3, 4], rows
shots = []
for path in sorted(root.glob('android-*.png')):
    with Image.open(path) as image:
        shots.append({'file': path.name, 'size': list(image.size), 'bytes': path.stat().st_size, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()})
with Image.open(root / 'android-detail-before-sort.png') as before, Image.open(root / 'android-detail-after-restart.png') as after:
    before_color = before.convert('RGB').getpixel((200, 1120))
    after_color = after.convert('RGB').getpixel((200, 1120))
assert before_color != after_color
metadata = {
    'device': 'emulator-5554 / sdk_gphone64_x86_64', 'android': '15', 'api': 35,
    'size': [1080, 2400], 'densityDpi': 420, 'devicePixelRatio': 2.625, 'fontScale': 1.0,
    'font': 'Android 系统默认字体，未替换或分发', 'package': 'com.yixing.app.e02qa',
    'freshInstall': True, 'data': '隔离包首次启动生成的 62 个测试事件与 4 张自制图片',
    'orderAfterRestart': rows, 'firstPhotoSampleBeforeSort': before_color, 'firstPhotoSampleAfterRestart': after_color,
    'database': str(database), 'screenshots': shots,
    'scope': '启动、旅记缩略图、1/4 到 2/4 预览切换、返回、第二张上移并保存、force-stop 后重新进入仍保序',
    'notVerified': ['真实手机', '双指缩放手势', '系统相册选择及权限', '选择中 Activity/系统进程回收', '低内存', 'iOS'],
}
(root / 'emulator-evidence.json').write_text(json.dumps(metadata, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({'screenshots': len(shots), 'sortedRowIds': [row[0] for row in rows], 'firstPhotoColorBefore': before_color, 'firstPhotoColorAfter': after_color}, ensure_ascii=False))
