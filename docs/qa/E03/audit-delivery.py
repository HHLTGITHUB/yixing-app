"""交付只读核对：源码范围、旧测试保护、固定 APK、实际 PNG 与动态证据"""
import hashlib
import json
import pathlib
from PIL import Image

root=pathlib.Path(__file__).resolve().parents[3]
qa=root/'docs/qa/E03'
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest().upper()
def read(path): return json.loads(path.read_text(encoding='utf-8-sig'))
baseline=read(root/'.runtime/e03-baseline-20261012/sources.json')
changed=[];missing=[];oldTests=[]
for entry in baseline:
    path=root/entry['path']
    if not path.exists():missing.append(entry['path']);continue
    matches=digest(path)==entry['sha256']
    if not matches:changed.append(entry['path'])
    normal=entry['path'].replace('\\','/')
    if normal.startswith('app/test/') and not normal.startswith('app/test/support/'):
        oldTests.append({'path':normal,'unchanged':matches,'expectedVersionAssertionsOnly':normal=='app/test/database_test.dart'})
fixed=read(qa/'logs/delivery-source-manifest.json')
fixedMismatch=[entry['path'] for entry in fixed if digest(root/entry['path'])!=entry['sha256']]
apks=read(qa/'logs/delivery-apks.json')
for entry in apks:
    entry['fixedMatches']=digest(pathlib.Path(entry['fixedPath']))==entry['sha256']
    entry['workingMatches']=digest(root/entry['source'])==entry['sha256']
images=[];invalid=[]
for directory in ['windows-final','android']:
    for path in sorted((qa/directory).glob('*.png')):
        try:
            with Image.open(path) as bitmap:
                size=bitmap.size;bitmap.verify()
            images.append({'path':str(path.relative_to(root)).replace('\\','/'),'size':size,'bytes':path.stat().st_size,'sha256':digest(path)})
        except Exception as error:invalid.append({'path':str(path.relative_to(root)).replace('\\','/'),'bytes':path.stat().st_size,'reason':str(error)})
installed=(qa/'logs/installed-apk-sha256.txt').read_text(encoding='utf-8-sig').split()[0].upper()
report={'changedBaselineFiles':changed,'missingBaselineFiles':missing,'originalTests':oldTests,'fixedSourceMismatch':fixedMismatch,'apks':apks,'installedQaApkMatchesFixed':installed==apks[1]['sha256'],'screenshots':images,'invalidAttemptedScreenshotsExcluded':invalid}
(qa/'logs/delivery-audit.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps({'changedCount':len(changed),'missingCount':len(missing),'oldTests':len(oldTests),'unexpectedOldTestChanges':[r['path'] for r in oldTests if not r['unchanged'] and not r['expectedVersionAssertionsOnly']],'fixedSourceMismatch':fixedMismatch,'apkPathsMatch':all(r['fixedMatches'] and r['workingMatches'] for r in apks),'installedMatches':report['installedQaApkMatchesFixed'],'validWindows':sum(r['path'].startswith('docs/qa/E03/windows-final/') for r in images),'validAndroid':sum(r['path'].startswith('docs/qa/E03/android/') for r in images),'invalidAttempts':len(invalid)},ensure_ascii=True,indent=2))
