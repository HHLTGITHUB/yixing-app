"""只读核对 APK 内实际 Flutter 入口和 E02 标记，不提取配置凭据"""
import hashlib
import json
import sys
import zipfile
from pathlib import Path

sys.stdout.reconfigure(encoding='utf-8')
root = Path(__file__).resolve().parent
manifest = json.loads((root / 'logs/artifacts.json').read_text(encoding='utf-8-sig'))
records = []
for item in manifest['artifacts']:
    path = Path(item['fixedPath'])
    with zipfile.ZipFile(path) as archive:
        kernel = archive.read('assets/flutter_assets/kernel_blob.bin')
        markers = {value: value.encode() in kernel for value in ['PhotoPreviewPage', 'PhotoOrderPage', 'ThumbnailCache', 'photo-order-save', 'journal-event-list', 'v1-fit384-png']}
        assert all(markers.values()), (path, markers)
        records.append({'file': str(path), 'kernelBytes': len(kernel), 'kernelSha256': hashlib.sha256(kernel).hexdigest(), 'markers': markers})
(root / 'logs/apk-content-checks.json').write_text(json.dumps(records, ensure_ascii=False, indent=2), encoding='utf-8')
print('两份固定 APK 中 E02 预览、排序、缓存及时间轴标记均存在')
