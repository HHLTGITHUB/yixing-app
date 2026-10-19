"""核对本轮单文件修复、新固定产物和全部历史测试、探针、截图保护"""
import difflib
import hashlib
import json
from pathlib import Path
import sys

from PIL import Image

sys.stdout.reconfigure(encoding='utf-8')
root = Path(__file__).resolve().parents[4]
out = Path(__file__).resolve().parent
baseline = root / '.runtime/e03-journal-fix-baseline-20261014'
fixed = root / '.runtime/e03-journal-fix-delivery-20261014'


def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


before = read(baseline / 'sources.json')
changed = []
tests = []
production_diff = []
for entry in before:
    name = entry['path'].replace('\\', '/')
    matches = digest(root / name) == entry['sha256']
    if not matches:
        changed.append(name)
    if name.startswith('app/test/'):
        tests.append({'path': name, 'unchanged': matches})
    if name.startswith('app/lib/') and not matches:
        production_diff.extend(difflib.unified_diff(
            (baseline / name).read_text(encoding='utf-8').splitlines(),
            (root / name).read_text(encoding='utf-8').splitlines(),
            fromfile='本轮修复前/' + name, tofile='本轮修复后/' + name, lineterm=''))
(out / 'production-fix.diff').write_text('\n'.join(production_diff) + '\n', encoding='utf-8')
allowed = {'app/lib/features/media/data/video_import_service.dart', '开发计划.md',
           'conductor/tracks.md', 'docs/agent-handoff.md', 'docs/qa/E03-checks.md', 'docs/qa/E03-fix-checks.md'}
manifest = read(fixed / 'source-manifest.json')
source_mismatches = [e['path'] for e in manifest if digest(root / e['path']) != e['sha256'] or
                     digest(fixed / 'source' / e['path']) != e['sha256']]
apks = [{**e, 'workingMatches': digest(root / e['source']) == e['sha256'],
         'fixedMatches': digest(Path(e['fixedPath'])) == e['sha256']}
        for e in read(out / 'delivery-apks.json')]
old_apks = [{**e, 'unchanged': digest(root / e['path']) == e['sha256']}
            for e in read(baseline / 'apks.json') if '/app/build/' not in e['path'] and not e['path'].startswith('app/build/')]
image_entries = read(root / 'docs/qa/E03/logs/delivery-audit.json')['screenshots']
image_entries += read(root / 'docs/qa/E03/fix-20261013/delivery-audit.json')['newScreenshotFiles']
images = []
for entry in image_entries:
    path = root / entry['path']
    with Image.open(path) as bitmap:
        dimensions = list(bitmap.size)
        bitmap.verify()
    images.append({'path': entry['path'], 'matches': digest(path) == entry['sha256'] and
                   dimensions == entry.get('size', entry.get('dimensions'))})
device = read(out / 'device-audit.json')
report = {'baselineEntries': len(before), 'changedBaselinePaths': changed,
          'unexpectedBaselineChanges': sorted(set(changed) - allowed),
          'fixedSourceEntries': len(manifest), 'fixedSourceMismatches': source_mismatches,
          'originalTests': tests, 'oldFixedApks': old_apks, 'newApks': apks,
          'previousScreenshots': images, 'previousInstalledPackagePreserved': all(device['matchesReview'].values()),
          'newQaApkInstalled': False}
(out / 'delivery-audit.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({k: v for k, v in report.items() if k not in
                 ('originalTests', 'oldFixedApks', 'newApks', 'previousScreenshots')}, ensure_ascii=False, indent=2))
print(f'原测试及夹具 {len(tests)} 项，历史截图 {len(images)} 张，旧固定 APK {len(old_apks)} 份')
assert not report['unexpectedBaselineChanges'] and not source_mismatches
assert all(e['unchanged'] for e in tests) and all(e['unchanged'] for e in old_apks)
assert all(e['workingMatches'] and e['fixedMatches'] for e in apks)
assert all(e['matches'] for e in images) and report['previousInstalledPackagePreserved']
