"""第二轮收尾只允许三份任务状态文档改变，不覆盖入场审计"""
from pathlib import Path
import hashlib,json,subprocess,difflib,re,sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/refresh-review-20261016'
FIX=ROOT/'docs/qa/E04/fix-20261016'
def read(p):return json.loads(p.read_text(encoding='utf-8-sig'))
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
allowed={'开发计划.md','conductor/tracks.md','docs/agent-handoff.md'}
errors=[];changed=[]
for r in read(FIX/'sources.json'):
    if sha(ROOT/r['path'])!=r['sha256']:
        changed.append(r['path'])
        if r['path'] not in allowed:errors.append(r['path'])
    if sha(ROOT/'.runtime/e04-refresh-fix-20261016/delivery/source'/r['path'])!=r['sha256']:errors.append('fixed/'+r['path'])
for manifest in [FIX/'artifact-index.json',ROOT/'.runtime/e04-refresh-fix-20261016/baseline/prior-evidence.json']:
    for r in read(manifest):
        if sha(ROOT/r['path'])!=r['sha256']:errors.append('evidence/'+r['path'])
for r in read(FIX/'apks.json'):
    for p in [ROOT/r['source'],Path(r['fixedPath'])]:
        if sha(p)!=r['sha256']:errors.append(str(p))
diff=[]
for name in sorted(allowed):
    a=(OUT/'status-before'/name).read_text(encoding='utf-8-sig')
    b=(ROOT/name).read_text(encoding='utf-8-sig')
    diff.extend(difflib.unified_diff(a.splitlines(True),b.splitlines(True),fromfile='before/'+name,tofile='after/'+name))
(OUT/'status-update.diff').write_text(''.join(diff),encoding='utf-8')
broken=[]
for link in re.findall(r'\]\(([^)]+)\)',(OUT/'report.md').read_text(encoding='utf-8')):
    if link in ['./audit-after.json','./artifact-index.json','./workspace-after.json']:continue
    if '://' not in link and not (OUT/link).exists():broken.append(link)
check=subprocess.run(['git','diff','--check'],cwd=ROOT,capture_output=True)
(OUT/'diff-check-final.log').write_bytes(check.stdout+check.stderr)
(OUT/'git-status-after.txt').write_bytes(subprocess.check_output(['git','status','--short'],cwd=ROOT))
workspace_changes=[]
for r in read(OUT/'workspace-before.json'):
    p=ROOT/r['path']
    if p.is_file()!=r['exists'] or (p.is_file() and sha(p)!=r['sha256']):workspace_changes.append(r['path'])
workspace_unexpected=sorted(set(workspace_changes)-allowed)
staged_unchanged=subprocess.check_output(['git','diff','--cached','--binary'],cwd=ROOT)==(OUT/'staged-before.patch').read_bytes()
if workspace_unexpected or not staged_unchanged:errors.append('完整工作区或暂存区出现非预期变化')
result={'sourceCount':len(read(FIX/'sources.json')),'changedCurrentSourceRecords':changed,'fixedSourcesAndApksPreserved':not errors,'productionAndOfficialTestsUnchangedDuringReview':not any(x.startswith('app/') for x in changed),'errors':errors,'brokenReportLinks':broken,'diffCheckExit':check.returncode,'gitHead':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip(),'expectedStatusDocuments':sorted(allowed)}
(OUT/'audit-after.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
workspace_result={'changedDuringReview':workspace_changes,'unexpectedChanges':workspace_unexpected,'stagedUnchanged':staged_unchanged}
(OUT/'workspace-after.json').write_text(json.dumps(workspace_result,ensure_ascii=False,indent=2),encoding='utf-8')
index=[{'path':p.relative_to(ROOT).as_posix(),'bytes':p.stat().st_size,'sha256':sha(p)} for p in sorted(OUT.rglob('*')) if p.is_file() and p.name!='artifact-index.json']
(OUT/'artifact-index.json').write_text(json.dumps(index,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps(result,ensure_ascii=False))
if errors or broken or check.returncode:sys.exit(1)
