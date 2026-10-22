"""独立审查入场/收尾核对，只写本轮目录，不改实现和旧证据"""
from pathlib import Path
import hashlib, json, subprocess, sys, shutil

ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
IMPL = ROOT/'docs/qa/E06/fix2-20261020'
BASE = ROOT/'.runtime/e06-fix2-20261020'
LOCAL = ROOT/'.runtime/e06-review-fix2-20261020-astra'

def digest(p):
    with p.open('rb') as stream: return hashlib.file_digest(stream, 'sha256').hexdigest()

def save(p, data):
    p.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding='utf-8')

def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT)

phase = sys.argv[1]
names = set(git('ls-files','--cached','--others','--exclude-standard','-z').decode().split('\0'))-{''}
names.update(['开发计划.md','技术架构路线图.md','大纲.md','技术方案与上线准备.md','注意事项.md'])
current = {n:digest(ROOT/n) for n in sorted(names) if (ROOT/n).is_file() and not n.startswith('docs/qa/E06/review-fix2-20261020-astra/')}
if phase == 'before':
    LOCAL.mkdir(exist_ok=False)
    save(LOCAL/'baseline.json', current)
    (LOCAL/'staged.patch').write_bytes(git('diff','--cached','--binary'))
    for n in ['开发计划.md','conductor/tracks.md','docs/agent-handoff.md']:
        target=LOCAL/'status-before'/n; target.parent.mkdir(parents=True,exist_ok=True); shutil.copy2(ROOT/n,target)
    save(OUT/'workspace-before.json', {'head':git('rev-parse','HEAD').decode().strip(),'branch':git('branch','--show-current').decode().strip(),'status':git('status','--porcelain=v1','-uall').decode(),'count':len(current)})

errors=[]; current_changes=[]
sources=json.loads((IMPL/'sources.json').read_text(encoding='utf-8'))
for row in sources:
    n=row['path']
    if digest(BASE/'delivery/source'/n)!=row['sha256']: errors.append('fixed/'+n)
    if digest(ROOT/n)!=row['sha256']: current_changes.append(n)
apks=json.loads((IMPL/'apks.json').read_text(encoding='utf-8'))
for row in apks:
    for p in [ROOT/row['source'],Path(row['fixedPath'])]:
        if digest(p)!=row['sha256']: errors.append(str(p))
old_index=json.loads((IMPL/'artifact-index.json').read_text(encoding='utf-8'))
for row in old_index:
    if digest(IMPL/row['path'])!=row['sha256']: errors.append('implementation-evidence/'+row['path'])
start=json.loads((BASE/'baseline.json').read_text(encoding='utf-8'))
start_changed=[n for n,h in start.items() if not (ROOT/n).is_file() or digest(ROOT/n)!=h]
start_copy_errors=[n for n,h in start.items() if digest(BASE/'before'/n)!=h]
prior_count=0
old_base=ROOT/'.runtime/e05-20261017-043244'
for filename in ['prior-evidence.json','prior-apks.json','prior-fixed.json']:
    for row in json.loads((old_base/filename).read_text(encoding='utf-8')):
        prior_count+=1
        if digest(ROOT/row['path'])!=row['sha256']: errors.append('old/'+row['path'])
for row in json.loads((ROOT/'docs/qa/E05/20261017-043244/sources.json').read_text(encoding='utf-8')):
    prior_count+=1
    if digest(old_base/'delivery/source'/row['path'])!=row['sha256']: errors.append('E05-fixed/'+row['path'])
for row in json.loads((ROOT/'docs/qa/E05/20261017-043244/apks.json').read_text(encoding='utf-8')):
    prior_count+=1
    if digest(Path(row['fixedPath']))!=row['sha256']: errors.append('E05-fixed-apk/'+row['fixedPath'])
baseline=json.loads((LOCAL/'baseline.json').read_text(encoding='utf-8'))
original=ROOT/'docs/qa/E06/20261019-implementation'
for row in json.loads((original/'sources.json').read_text(encoding='utf-8')):
    prior_count+=1
    if digest(ROOT/'.runtime/e06-20261019/delivery/source'/row['path'])!=row['sha256']: errors.append('E06-fixed/'+row['path'])
for row in json.loads((original/'apks.json').read_text(encoding='utf-8')):
    prior_count+=1
    if digest(Path(row['fixedPath']))!=row['sha256']: errors.append('E06-fixed-apk/'+row['fixedPath'])

for row in json.loads((ROOT/'docs/qa/E06/fix-20261019/sources.json').read_text(encoding='utf-8')):
    prior_count+=1
    if digest(ROOT/'.runtime/e06-fix-20261019/delivery/source'/row['path'])!=row['sha256']: errors.append('E06-fix-fixed/'+row['path'])
for row in json.loads((ROOT/'docs/qa/E06/fix-20261019/apks.json').read_text(encoding='utf-8')):
    prior_count+=1
    if digest(Path(row['fixedPath']))!=row['sha256']: errors.append('E06-fix-fixed-apk/'+row['fixedPath'])
parallel=json.loads((IMPL/'concurrent-observation.json').read_text(encoding='utf-8'))
assert digest(ROOT/parallel['path'])==parallel['observedSha256']==digest(Path(parallel['privatePreservedPath']))

review_changes=[n for n,h in baseline.items() if current.get(n)!=h]
result={'phase':phase,'sourceCount':len(sources),'currentDeliveryChanges':current_changes,'errors':errors,'implementationEvidenceCount':len(old_index),'priorCount':prior_count,'implementationBaselineCount':len(start),'implementationChanged':start_changed,'implementationBaselineCopyErrors':start_copy_errors,'reviewChanged':review_changes,'reviewAddedOutsideEvidence':sorted(set(current)-set(baseline)),'stagedUnchanged':git('diff','--cached','--binary')==(LOCAL/'staged.patch').read_bytes(),'apks':apks}
save(OUT/f'audit-{phase}.json',result)
print(json.dumps({k:v for k,v in result.items() if k not in ['apks','implementationChanged']},ensure_ascii=False,indent=2))
assert not errors and not start_copy_errors and result['stagedUnchanged']
if phase=='before': assert not current_changes and not review_changes
else:
    expected={'开发计划.md','conductor/tracks.md','docs/agent-handoff.md'}
    assert set(review_changes)==expected and set(current_changes)==expected
    assert not result['reviewAddedOutsideEvidence']
