"""核对修复范围、原探针/测试/截图保护，以及固定源码和 APK 对应关系"""
import hashlib
import difflib
import json
from pathlib import Path
import sys

from PIL import Image

sys.stdout.reconfigure(encoding='utf-8')
root = Path(__file__).resolve().parents[4]
out = Path(__file__).resolve().parent
baseline = root / '.runtime/e03-fix-baseline-20261013'
fixed = root / '.runtime/e03-fix-delivery-20261013'


def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


changed = []
original_tests = []
for entry in read(baseline / 'sources.json'):
    path = entry['path'].replace('\\', '/')
    matches = digest(root / path) == entry['sha256']
    if not matches:
        changed.append(path)
    if path.startswith('app/test/'):
        original_tests.append({'path': path, 'unchanged': matches})
allowed = {
    'app/lib/features/media/data/video_playback_lease.dart',
    'app/lib/features/media/data/video_import_service.dart',
    '开发计划.md', 'conductor/tracks.md', 'docs/agent-handoff.md', 'docs/qa/E03-checks.md',
}
source_mismatches = []
manifest = read(fixed / 'source-manifest.json')
for entry in manifest:
    path = entry['path'].replace('\\', '/')
    if digest(root / path) != entry['sha256'] or digest(fixed / 'source' / path) != entry['sha256']:
        source_mismatches.append(path)
apks = []
after = read(out / 'device-after.json')
for entry in read(out / 'delivery-apks.json'):
    apks.append({**entry, 'workingMatches': digest(root / entry['source']) == entry['sha256'],
                 'fixedMatches': digest(Path(entry['fixedPath'])) == entry['sha256']})
images = []
for entry in read(root / 'docs/qa/E03/logs/delivery-audit.json')['screenshots']:
    path = root / entry['path']
    with Image.open(path) as bitmap:
        dimensions = list(bitmap.size)
        bitmap.verify()
    images.append({'path': entry['path'], 'matches': digest(path) == entry['sha256'] and dimensions == entry['size']})
old_apks = [{**entry, 'unchanged': digest(root / entry['path']) == entry['sha256']}
            for entry in read(baseline / 'apks.json') if 'e03-delivery-20261012' in entry['path']]
new_images = []
for path in sorted((out / 'android').glob('*.png')):
    with Image.open(path) as bitmap:
        dimensions = list(bitmap.size)
        bitmap.verify()
    new_images.append({'path': path.relative_to(root).as_posix(),
                       'dimensions': dimensions, 'sha256': digest(path)})
baseline_paths = {e['path'].replace('\\', '/') for e in read(baseline / 'sources.json')}
new_tests = [e['path'].replace('\\', '/') for e in manifest
             if e['path'].replace('\\', '/').startswith('app/test/') and e['path'].replace('\\', '/') not in baseline_paths]
production_diff = []
for path in changed:
    if path.startswith('app/lib/'):
        production_diff.extend(difflib.unified_diff(
            (baseline / path).read_text(encoding='utf-8').splitlines(),
            (root / path).read_text(encoding='utf-8').splitlines(),
            fromfile='修复前/' + path, tofile='修复后/' + path))
(out / 'production-fix.diff').write_text('\n'.join(production_diff) + '\n', encoding='utf-8')
report = {
    'baselineEntries': len(read(baseline / 'sources.json')), 'changedBaselinePaths': changed,
    'unexpectedBaselineChanges': sorted(set(changed) - allowed),
    'addedFormalTests': new_tests, 'originalTests': original_tests,
    'fixedSourceEntries': len(manifest), 'fixedSourceMismatches': source_mismatches,
    'apks': apks, 'installedQaMatchesFixed': after['installedApkSha256'] == apks[1]['sha256'],
    'oldFixedApks': old_apks, 'originalScreenshots': images,
    'newScreenshotFiles': new_images,
    'devicePreservation': after['matchesBefore'],
}
(out / 'delivery-audit.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({k: v for k, v in report.items() if k not in ('originalTests', 'originalScreenshots', 'apks', 'oldFixedApks', 'newScreenshotFiles')}, ensure_ascii=False, indent=2))
print(f'原测试及夹具 {len(original_tests)} 项，原截图 {len(images)} 张')
assert not report['unexpectedBaselineChanges']
assert not source_mismatches
assert all(e['unchanged'] for e in original_tests)
assert all(e['matches'] for e in images)
assert all(e['unchanged'] for e in old_apks)
assert all(e['workingMatches'] and e['fixedMatches'] for e in apks)
assert report['installedQaMatchesFixed']
assert all(after['matchesBefore'].values())
