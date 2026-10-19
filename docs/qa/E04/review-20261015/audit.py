"""主 Agent 只读复核固定产物，输出单独保存"""
from pathlib import Path
import hashlib, json, subprocess, difflib

ROOT = Path('D:/yixing-app')
OUT = ROOT / 'docs/qa/E04/review-20261015'
def digest(p):
    with p.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()
def read(p):
    return json.loads((ROOT / p).read_text(encoding='utf-8-sig'))
def check(p, expected):
    return {'path': str(p), 'exists': p.exists(), 'matches': p.exists() and digest(p) == expected.lower()}

sources = read('docs/qa/E04/delivery-source-manifest.json')
records = []
for item in sources:
    for base in [ROOT, ROOT / '.runtime/e04-delivery-20261014/source']:
        records.append(check(base / item['path'], item['sha256']))
artifacts = [check(ROOT / r['path'], r['sha256']) for r in read('docs/qa/E04/artifact-index.json')['records']]
apks = []
for r in read('docs/qa/E04/delivery-apks.json'):
    apks.extend([check(ROOT/r['source'], r['sha256']), check(Path(r['fixedPath']), r['sha256'])])
baseline = read('.runtime/e04-baseline-20261014/files.json')
result = {'sourcesCount': len(sources), 'sources': records, 'evidence': artifacts, 'apks': apks}
(OUT/'audit-before.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({'sources':len(sources),'evidence':len(artifacts),'errors':[r for r in records+artifacts+apks if not r['matches']]}, ensure_ascii=False))
scope = read('docs/qa/E04/scope-audit.json')['changedBaselineFiles']
diffs=[]
for name in scope:
    old=ROOT/'.runtime/e04-baseline-20261014/files'/name
    now=ROOT/name
    if old.exists():
        diffs.extend(difflib.unified_diff(old.read_text(encoding='utf-8-sig').splitlines(True),now.read_text(encoding='utf-8-sig').splitlines(True),fromfile='baseline/'+name,tofile='current/'+name))
(OUT/'baseline-diff.txt').write_text(''.join(diffs), encoding='utf-8')
adb='D:/yixing-tools/android-sdk/platform-tools/adb.exe'
device=subprocess.run([adb,'devices','-l'],capture_output=True)
(OUT/'adb-devices.log').write_bytes(device.stdout+device.stderr)
(OUT/'git-status-before.txt').write_bytes(subprocess.check_output(['git','status','--short'],cwd=ROOT))
