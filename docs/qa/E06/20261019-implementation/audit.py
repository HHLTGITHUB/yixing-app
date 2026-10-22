"""以本轮开工快照核对范围，固定当前完整源码及双 APK，不改旧固定材料"""
from pathlib import Path
import hashlib, json, shutil, subprocess, sys

ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
BASE = ROOT/'.runtime/e06-20261019'
DELIVERY = BASE/'delivery'

def digest(path):
    with path.open('rb') as stream: return hashlib.file_digest(stream,'sha256').hexdigest()
def save(path, value):
    path.write_text(json.dumps(value,ensure_ascii=False,indent=2),encoding='utf-8')

allowed = {
 'app/lib/main.dart','app/lib/app.dart','app/lib/features/profile/presentation/local_record_page.dart',
 'app/android/app/src/main/kotlin/com/yixing/app/MainActivity.kt','app/pubspec.yaml','app/pubspec.lock',
 'docs/open-source.md','conductor/tech-stack.md','开发计划.md','conductor/tracks.md','docs/agent-handoff.md',
}
baseline = json.loads((BASE/'baseline.json').read_text(encoding='utf-8'))
changed = [name for name,hash_value in baseline.items() if not (ROOT/name).is_file() or digest(ROOT/name)!=hash_value]
saved_errors = [name for name,hash_value in baseline.items() if digest(BASE/'before'/name)!=hash_value]
staged = subprocess.check_output(['git','diff','--cached','--binary'],cwd=ROOT)==(BASE/'staged.txt').read_bytes()
names = set(subprocess.check_output(['git','ls-files','--cached','--others','--exclude-standard','-z'],cwd=ROOT).decode().split('\0'))-{''}
added = sorted(names-set(baseline))
permitted_added = {'app/test/e06_backup_test.dart','app/android/app/src/main/kotlin/com/yixing/app/BackupDocumentBridge.kt','docs/qa/E06-checks.md'}
unexpected = sorted(set(changed)-allowed)+[n for n in added if n not in permitted_added and not n.startswith(('app/lib/features/backup/','docs/qa/E06/'))]
old_errors=[]; old_count=0
old_base=ROOT/'.runtime/e05-20261017-043244'
for filename in ['prior-evidence.json','prior-apks.json','prior-fixed.json']:
    for row in json.loads((old_base/filename).read_text(encoding='utf-8')):
        old_count+=1
        if digest(ROOT/row['path'])!=row['sha256']:old_errors.append(row['path'])
for row in json.loads((ROOT/'docs/qa/E05/20261017-043244/sources.json').read_text(encoding='utf-8')):
    old_count+=1
    if digest(old_base/'delivery/source'/row['path'])!=row['sha256']:old_errors.append('E05-fixed/'+row['path'])
for row in json.loads((ROOT/'docs/qa/E05/20261017-043244/apks.json').read_text(encoding='utf-8')):
    old_count+=1
    if digest(Path(row['fixedPath']))!=row['sha256']:old_errors.append(row['fixedPath'])
result={'baselineCount':len(baseline),'changedExisting':sorted(changed),'added':added,'unexpected':unexpected,
    'baselineCopiesUnchanged':not saved_errors,'stagedUnchanged':staged,'oldArtifactsChecked':old_count,'oldErrors':old_errors,
    'head':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT).decode().strip(),
    'branch':subprocess.check_output(['git','branch','--show-current'],cwd=ROOT).decode().strip()}
save(OUT/'scope-audit.json',result)
assert not unexpected and not saved_errors and staged and not old_errors, result
print('开工文件',len(baseline),'范围内变化',len(changed),'旧证据/固定产物',old_count,flush=True)
if sys.argv[1]=='scope': sys.exit(0)

if sys.argv[1]=='freeze':
    DELIVERY.mkdir(exist_ok=False)
    source_names = {n for n in names if n.startswith(('app/lib/','app/test/','app/android/','app/ios/','app/assets/','scripts/','docs/contracts/'))}
    source_names.update(['app/pubspec.yaml','app/pubspec.lock','app/analysis_options.yaml','AGENTS.md','开发计划.md','技术架构路线图.md','conductor/tech-stack.md','conductor/tracks.md','docs/agent-handoff.md','docs/open-source.md','docs/qa/E06-checks.md'])
    source_names.update(p.relative_to(ROOT).as_posix() for p in OUT.rglob('*') if p.is_file() and p.name not in {'sources.json','apks.json','artifact-index.json','scope-audit.json','fixed-audit.json','freeze.log'})
    rows=[]
    for name in sorted(source_names):
        source=ROOT/name
        if not source.is_file():continue
        target=DELIVERY/'source'/name;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(source,target)
        rows.append({'path':name,'sha256':digest(source),'bytes':source.stat().st_size})
    save(OUT/'sources.json',rows);save(DELIVERY/'sources.json',rows)
    apks=[]
    for rel,name in [('app/build/app/outputs/flutter-apk/app-debug.apk','yixing-e06-debug.apk'),('.runtime/e06-20261019/androidqa/app/build/app/outputs/flutter-apk/app-debug.apk','yixing-e06-qa-debug.apk')]:
        source=ROOT/rel;target=DELIVERY/name;shutil.copy2(source,target)
        apks.append({'source':rel,'fixedPath':str(target),'sha256':digest(source),'bytes':source.stat().st_size})
    save(OUT/'apks.json',apks);save(DELIVERY/'apks.json',apks)
    print('固定源码/证据',len(rows),'APK',len(apks),flush=True)
else:
    rows=json.loads((OUT/'sources.json').read_text(encoding='utf-8'))
    errors=[r['path'] for r in rows if digest(ROOT/r['path'])!=r['sha256'] or digest(DELIVERY/'source'/r['path'])!=r['sha256']]
    apks=json.loads((OUT/'apks.json').read_text(encoding='utf-8'))
    errors += [r['source'] for r in apks if digest(ROOT/r['source'])!=r['sha256'] or digest(Path(r['fixedPath']))!=r['sha256']]
    # 隔离构建只允许包名和应用标签两处差异，不复制本机密钥
    isolated_errors=[]
    for name in sorted(n for n in names if n.startswith(('app/lib/','app/android/','app/assets/'))):
        source=ROOT/name;target=BASE/'androidqa/app'/name[4:]
        if not source.is_file():continue
        if name.endswith('app/build.gradle.kts'):
            expected=source.read_bytes().replace(b'applicationId = "com.yixing.app"',b'applicationId = "com.yixing.app.e06qa"')
            matches=target.read_bytes()==expected
        elif name.endswith('app/src/main/AndroidManifest.xml'):
            expected=source.read_bytes().replace('android:label="忆行"'.encode(),'android:label="忆行E06测试"'.encode())
            matches=target.read_bytes()==expected
        else:matches=target.is_file() and digest(source)==digest(target)
        if not matches:isolated_errors.append(name)
    save(OUT/'fixed-audit.json',{'sourceCount':len(rows),'errors':errors,'isolatedErrors':isolated_errors,'apks':apks})
    assert not errors and not isolated_errors
    index=[{'path':p.relative_to(OUT).as_posix(),'sha256':digest(p),'bytes':p.stat().st_size} for p in OUT.rglob('*') if p.is_file() and p.name not in {'artifact-index.json','audit-final.log'}]
    save(OUT/'artifact-index.json',index)
    print('固定源码和 APK 一致；证据',len(index),flush=True)
