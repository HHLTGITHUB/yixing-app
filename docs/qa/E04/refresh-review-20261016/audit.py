"""主 Agent 只读复算本轮与历史交付清单，输出不覆盖旧证据"""
from pathlib import Path
import json, hashlib, subprocess, difflib, sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/refresh-review-20261016'
BASE=ROOT/'.runtime/e04-refresh-fix-20261016/baseline'
FIX=ROOT/'docs/qa/E04/fix-20261016'
def read(p):return json.loads(p.read_text(encoding='utf-8-sig'))
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def check(p, expected):return {'path':str(p),'matches':p.exists() and sha(p)==expected.lower()}
sources=read(FIX/'sources.json')
records=[]
for r in sources:
    records.extend([check(ROOT/r['path'],r['sha256']),check(ROOT/'.runtime/e04-refresh-fix-20261016/delivery/source'/r['path'],r['sha256'])])
evidence=[check(ROOT/r['path'],r['sha256']) for r in read(FIX/'artifact-index.json')]
prior=[check(ROOT/r['path'],r['sha256']) for r in read(BASE/'prior-evidence.json')]
apks=[]
for r in read(FIX/'apks.json'):
    apks.extend([check(ROOT/r['source'],r['sha256']),check(Path(r['fixedPath']),r['sha256'])])
old_apks=[]
for r in read(BASE/'prior-apks.json'):
    if r['path'].replace('\\','/')=='app/build/app/outputs/flutter-apk/app-debug.apk':
        old_apks.append(check(BASE/'working-app-debug.before.apk',r['sha256']))
    else:old_apks.append(check(ROOT/r['path'],r['sha256']))
changed=[]
diff=[]
for r in read(BASE/'sources.json'):
    p=ROOT/r['path']
    if not p.exists() or sha(p)!=r['sha256']:
        changed.append(r['path'])
        old=BASE/'source'/r['path']
        if old.exists() and p.exists():diff.extend(difflib.unified_diff(old.read_text(encoding='utf-8-sig').splitlines(True),p.read_text(encoding='utf-8-sig').splitlines(True),fromfile='baseline/'+r['path'],tofile='current/'+r['path']))
(OUT/'baseline.diff').write_text(''.join(diff),encoding='utf-8')
result={'sourceCount':len(sources),'sources':records,'evidenceCount':len(evidence),'evidence':evidence,'priorEvidenceCount':len(prior),'priorEvidence':prior,'apks':apks,'oldApks':old_apks,'changedBaselineFiles':changed,'errors':[r for r in records+evidence+prior+apks+old_apks if not r['matches']]}
(OUT/'audit-before.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
(OUT/'git-status-before.txt').write_bytes(subprocess.check_output(['git','status','--short'],cwd=ROOT))
adb=subprocess.run(['D:/yixing-tools/android-sdk/platform-tools/adb.exe','devices','-l'],capture_output=True)
(OUT/'adb-devices.log').write_bytes(adb.stdout+adb.stderr)
print(json.dumps({k:v for k,v in result.items() if k.endswith('Count') or k in ['changedBaselineFiles','errors']},ensure_ascii=False))
