"""核对旧固定源码与本轮隔离构建源码，不信任实现方布尔结果"""
from pathlib import Path
import hashlib,json,sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/refresh-review-20261016'
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def read(p):return json.loads(p.read_text(encoding='utf-8-sig'))
old=ROOT/'.runtime/e04-delivery-20261014'
fixed=[]
for manifest,folder in [('source-manifest.json','source'),('source-manifest-initial-229.json','source-initial-229')]:
    for r in read(old/manifest):fixed.append({'path':str(old/folder/r['path']),'matches':sha(old/folder/r['path'])==r['sha256']})
isolated=[]
previous=ROOT/'.runtime/e04-fix-20261015/delivery'
for r in read(previous/'sources.json'):
    fixed.append({'path':str(previous/'source'/r['path']),'matches':sha(previous/'source'/r['path'])==r['sha256']})
for row in read(ROOT/'docs/qa/E04/fix-20261016/isolated-source-comparison.json'):
    name=row['path']
    source=ROOT/name
    target=ROOT/'.runtime/e04-refresh-fix-20261016/androidqa'/name
    expected=False
    a=source.read_bytes();b=target.read_bytes()
    if name=='app/android/app/build.gradle.kts':
        a=a.decode('utf-8-sig').replace('applicationId = "com.yixing.app"','applicationId = "com.yixing.app.e04qa"').encode('utf-8');expected=True
    elif name=='app/android/app/src/main/AndroidManifest.xml':
        a=a.decode('utf-8-sig').replace('android:label="忆行"','android:label="忆行E04测试"').encode('utf-8');expected=True
    isolated.append({'path':name,'matchesExpected':a==b,'expectedPackageLabelDifference':expected})
baseline=read(ROOT/'.runtime/e04-refresh-fix-20261016/baseline/sources.json')
oldnames={r['path'] for r in baseline}
new=sorted(p.relative_to(ROOT).as_posix() for folder in ['app/lib','app/test'] for p in (ROOT/folder).rglob('*.dart') if p.relative_to(ROOT).as_posix() not in oldnames)
result={'oldFixedSourceCount':len(fixed),'oldFixedSourceErrors':[r for r in fixed if not r['matches']],'isolatedCount':len(isolated),'isolatedErrors':[r for r in isolated if not r['matchesExpected']],'isolated':isolated,'newDartFiles':new}
(OUT/'extra-audit.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps({k:v for k,v in result.items() if k!='isolated'},ensure_ascii=False))
