"""按本轮开工基线核对范围和旧固定产物，另行固定修复交付"""
from pathlib import Path
import hashlib,json,shutil,subprocess,sys
ROOT=Path('D:/yixing-app');OUT=Path(__file__).resolve().parent
BASE=ROOT/'.runtime/e06-fix2-20261020';DELIVERY=BASE/'delivery'
def digest(path):
 with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def save(path,value):path.write_text(json.dumps(value,ensure_ascii=False,indent=2),encoding='utf-8')
baseline=json.loads((BASE/'baseline.json').read_text(encoding='utf-8'))
changed=[n for n,h in baseline.items() if not (ROOT/n).is_file() or digest(ROOT/n)!=h]
copies=[n for n,h in baseline.items() if digest(BASE/'before'/n)!=h]
allowed={'app/lib/features/backup/data/local_backup_service.dart','app/lib/features/backup/data/restore_directory_claim.dart','app/pubspec.yaml','app/pubspec.lock','开发计划.md','conductor/tracks.md','docs/agent-handoff.md','conductor/tech-stack.md','docs/open-source.md','docs/qa/E06-checks.md'}
names=set(subprocess.check_output(['git','ls-files','--cached','--others','--exclude-standard','-z'],cwd=ROOT).decode().split('\0'))-{''}
added=sorted(names-set(baseline))
allowed_added={'app/test/e06_export_cursor_test.dart','docs/qa/E06-fix2-checks.md'}
parallel=json.loads((OUT/'concurrent-observation.json').read_text(encoding='utf-8'))
assert baseline[parallel['path']]==parallel['baselineSha256']
assert digest(ROOT/parallel['path'])==parallel['observedSha256']==digest(Path(parallel['privatePreservedPath']))
unexpected=sorted(set(changed)-allowed-{parallel['path']})+[n for n in added if n not in allowed_added and not n.startswith('docs/qa/E06/fix2-20261020/')]
staged=subprocess.check_output(['git','diff','--cached','--binary'],cwd=ROOT)==(BASE/'staged.txt').read_bytes()
old_errors=[];count=0
# 旧源码只核对固定副本，当前合法修改按本轮基线审计
old_base=ROOT/'.runtime/e05-20261017-043244'
for name in ['prior-evidence.json','prior-apks.json','prior-fixed.json']:
 for row in json.loads((old_base/name).read_text(encoding='utf-8')):
  count+=1
  if digest(ROOT/row['path'])!=row['sha256']:old_errors.append(row['path'])
for directory,base in [('E05/20261017-043244',old_base),('E06/20261019-implementation',ROOT/'.runtime/e06-20261019'),('E06/fix-20261019',ROOT/'.runtime/e06-fix-20261019')]:
 for row in json.loads((ROOT/'docs/qa'/directory/'sources.json').read_text(encoding='utf-8')):
  count+=1
  if digest(base/'delivery/source'/row['path'])!=row['sha256']:old_errors.append('fixed/'+row['path'])
 for row in json.loads((ROOT/'docs/qa'/directory/'apks.json').read_text(encoding='utf-8')):
  count+=1
  if digest(Path(row['fixedPath']))!=row['sha256']:old_errors.append(row['fixedPath'])
sandbox_errors=[n for n,h in json.loads((OUT/'sandbox-source.json').read_text(encoding='utf-8')).items() if digest(ROOT/n)!=h or digest(BASE/'probe-sandbox-confirm'/n)!=h]
save(OUT/'scope-audit.json',{'baselineCount':len(baseline),'changedExisting':sorted(changed),'concurrentObserved':parallel,'added':added,'unexpected':unexpected,'baselineCopiesUnchanged':not copies,'stagedUnchanged':staged,'oldArtifactsChecked':count,'oldErrors':old_errors,'sandboxErrors':sandbox_errors,'head':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT).decode().strip(),'branch':subprocess.check_output(['git','branch','--show-current'],cwd=ROOT).decode().strip()})
assert not unexpected and not copies and staged and not old_errors and not sandbox_errors
print('基线',len(baseline),'变化',len(changed),'旧产物',count,flush=True)
if sys.argv[1]=='scope':sys.exit(0)
if sys.argv[1]=='freeze':
 DELIVERY.mkdir(exist_ok=False)
 selected={n for n in names if n.startswith(('app/lib/','app/test/','app/android/','app/ios/','app/assets/','scripts/','docs/contracts/'))}
 selected.update(['app/pubspec.yaml','app/pubspec.lock','app/analysis_options.yaml','AGENTS.md','开发计划.md','技术架构路线图.md','conductor/tech-stack.md','conductor/tracks.md','docs/agent-handoff.md','docs/open-source.md','docs/qa/E06-checks.md','docs/qa/E06-fix-checks.md','docs/qa/E06-fix2-checks.md'])
 selected.update(p.relative_to(ROOT).as_posix() for p in OUT.rglob('*') if p.is_file() and p.name not in {'sources.json','apks.json','artifact-index.json','scope-audit.json','fixed-audit.json','freeze.log','freeze-second.log'})
 rows=[]
 for n in sorted(selected):
  source=ROOT/n
  if not source.is_file():continue
  target=DELIVERY/'source'/n;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(source,target)
  rows.append({'path':n,'sha256':digest(source),'bytes':source.stat().st_size})
 save(OUT/'sources.json',rows);save(DELIVERY/'sources.json',rows)
 apks=[]
 for rel,name in [('app/build/app/outputs/flutter-apk/app-debug.apk','yixing-e06-fix-debug.apk'),('.runtime/e06-fix2-20261020/androidqa/app/build/app/outputs/flutter-apk/app-debug.apk','yixing-e06-fix-qa-debug.apk')]:
  source=ROOT/rel;target=DELIVERY/name;shutil.copy2(source,target)
  apks.append({'source':rel,'fixedPath':str(target),'sha256':digest(source),'bytes':source.stat().st_size})
 save(OUT/'apks.json',apks);save(DELIVERY/'apks.json',apks)
 print('固定',len(rows),'APK',len(apks),flush=True)
else:
 rows=json.loads((OUT/'sources.json').read_text(encoding='utf-8'))
 errors=[r['path'] for r in rows if digest(ROOT/r['path'])!=r['sha256'] or digest(DELIVERY/'source'/r['path'])!=r['sha256']]
 apks=json.loads((OUT/'apks.json').read_text(encoding='utf-8'))
 errors += [r['source'] for r in apks if digest(ROOT/r['source'])!=r['sha256'] or digest(Path(r['fixedPath']))!=r['sha256']]
 isolated_errors=[]
 for n in sorted(x for x in names if x.startswith(('app/lib/','app/android/','app/assets/'))):
  source=ROOT/n;target=BASE/'androidqa/app'/n[4:]
  if not source.is_file():continue
  expected=source.read_bytes()
  if n.endswith('app/build.gradle.kts'):expected=expected.replace(b'applicationId = "com.yixing.app"',b'applicationId = "com.yixing.app.e06qa"')
  elif n.endswith('app/src/main/AndroidManifest.xml'):expected=expected.replace('android:label="忆行"'.encode(),'android:label="忆行E06测试"'.encode())
  if not target.is_file() or target.read_bytes()!=expected:isolated_errors.append(n)
 save(OUT/'fixed-audit.json',{'sourceCount':len(rows),'errors':errors,'isolatedErrors':isolated_errors,'apks':apks})
 assert not errors and not isolated_errors
 save(OUT/'artifact-index.json',[{'path':p.relative_to(OUT).as_posix(),'sha256':digest(p),'bytes':p.stat().st_size} for p in OUT.rglob('*') if p.is_file() and p.name not in {'artifact-index.json','audit-final.log'}])
 print('固定源码、双包、隔离差异和旧产物一致',flush=True)
