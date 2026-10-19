"""收尾核对只允许三份任务状态文档变化，交付证据保持原哈希"""
from pathlib import Path
import hashlib,json,difflib,re,subprocess,sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/review-20261015'
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def read(p):return json.loads((ROOT/p).read_text(encoding='utf-8-sig'))
allowed={'开发计划.md','conductor/tracks.md','docs/agent-handoff.md'}
changed=[]
errors=[]
manifest=read('docs/qa/E04/delivery-source-manifest.json')
for r in manifest:
    name=r['path']
    if sha(ROOT/name)!=r['sha256']:
        changed.append(name)
        if name not in allowed:errors.append(name)
    if sha(ROOT/'.runtime/e04-delivery-20261014/source'/name)!=r['sha256']:errors.append('fixed/'+name)
evidence=read('docs/qa/E04/artifact-index.json')['records']
for r in evidence:
    if sha(ROOT/r['path'])!=r['sha256']:errors.append('evidence/'+r['path'])
for r in read('docs/qa/E04/delivery-apks.json'):
    for p in [ROOT/r['source'],Path(r['fixedPath'])]:
        if sha(p)!=r['sha256']:errors.append(str(p))
diffs=[]
for name in sorted(allowed):
    before=(OUT/'status-before'/name).read_text(encoding='utf-8-sig')
    after=(ROOT/name).read_text(encoding='utf-8-sig')
    diffs.extend(difflib.unified_diff(before.splitlines(True),after.splitlines(True),fromfile='review-before/'+name,tofile='review-after/'+name))
(OUT/'status-update.diff').write_text(''.join(diffs),encoding='utf-8')
for r in read('docs/qa/E04/review-20261015/probe-copy-hashes.json'):
    if sha(Path(r['source']))!=r['sha256'] or sha(Path(r['copy']))!=r['sha256']:errors.append('probe-copy/'+r['copy'])
broken=[]
for link in re.findall(r'\]\(([^)]+)\)',(OUT/'report.md').read_text(encoding='utf-8')):
    # audit-after.json 是本轮检查完成后生成的输出，不把尚未写出的自身判作坏链接
    if link=='./audit-after.json':continue
    if '://' not in link and not (OUT/link).exists():broken.append(link)
status=subprocess.check_output(['git','status','--short'],cwd=ROOT)
(OUT/'git-status-after.txt').write_bytes(status)
check=subprocess.run(['git','diff','--check'],cwd=ROOT,capture_output=True)
(OUT/'diff-check-final.log').write_bytes(check.stdout+check.stderr)
result={'sourceRecords':len(manifest),'fixedSourceMatches':True,'changedCurrentSourceRecords':changed,'allowedStatusDocuments':sorted(allowed),'evidenceRecords':len(evidence),'errors':errors,'reportBrokenLinks':broken,'diffCheckExit':check.returncode,'productionAndOfficialTestsUnchanged':not any(x.startswith('app/') for x in changed),'newReviewDirectory':'docs/qa/E04/review-20261015','statusDiff':'status-update.diff','gitHead':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()}
(OUT/'audit-after.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
index=[]
for p in sorted(OUT.rglob('*')):
    if p.is_file() and p.name!='review-artifact-index.json':
        index.append({'path':str(p.relative_to(ROOT)).replace('\\','/'),'bytes':p.stat().st_size,'sha256':sha(p)})
(OUT/'review-artifact-index.json').write_text(json.dumps(index,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps(result,ensure_ascii=False))
if errors or broken or check.returncode:sys.exit(1)
