"""独立复核开工基线与历史 APK，并保存实际差异"""
from pathlib import Path
import json,hashlib,sys,difflib
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/review-20261015'
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def read(p):return json.loads((ROOT/p).read_text(encoding='utf-8-sig'))
baseline=read('.runtime/e04-baseline-20261014/files.json')
changes=[]
for r in baseline:
    p=ROOT/r['path']
    if not p.exists() or sha(p)!=r['sha256'].lower():
        changes.append(r['path'].replace('\\','/'))
declared=read('docs/qa/E04/scope-audit.json')['changedBaselineFiles']
old=[]
for r in read('.runtime/e04-baseline-20261014/artifacts.json'):
    name=r['path'].replace('\\','/')
    if name=='app/build/app/outputs/flutter-apk/app-debug.apk':continue
    p=ROOT/name
    old.append({'path':name,'matches':p.exists() and sha(p)==r['sha256'].lower()})
initial=ROOT/'.runtime/e04-delivery-20261014/source-initial-229/app/lib/core/storage/app_database.dart'
current=ROOT/'app/lib/core/storage/app_database.dart'
def migration(text):
    start=text.index('static Future<void> _addHistoryMetadata')
    return text[start:text.index('static Future<void> _installOpenTripGuards',start)].split('  ///')[0]
result={'baselineCount':len(baseline),'changed':changes,'unexpectedChanges':sorted(set(changes)-set(declared)),'declaredButUnchanged':sorted(set(declared)-set(changes)),'historicalApks':old,'v6MethodInitialEqualsCurrent':migration(initial.read_text(encoding='utf-8-sig'))==migration(current.read_text(encoding='utf-8-sig'))}
(OUT/'scope-check.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
before=(ROOT/'docs/qa/E02/probes/a02-u1-compatible-probes.dart').read_text(encoding='utf-8-sig')
after=(ROOT/'docs/qa/E04/adapted-u1-probes.dart').read_text(encoding='utf-8-sig')
(OUT/'u1-adaptation.diff').write_text(''.join(difflib.unified_diff(before.splitlines(True),after.splitlines(True))),encoding='utf-8')
print(json.dumps({'baselineCount':len(baseline),'changedCount':len(changes),'unexpectedChanges':result['unexpectedChanges'],'declaredButUnchanged':result['declaredButUnchanged'],'oldApkCount':len(old),'oldApkErrors':[r for r in old if not r['matches']],'v6MethodInitialEqualsCurrent':result['v6MethodInitialEqualsCurrent']},ensure_ascii=False))
