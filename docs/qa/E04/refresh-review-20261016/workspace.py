"""独立核对开发基线并保存复审入场完整文件和暂存区身份"""
from pathlib import Path
import hashlib,json,subprocess,sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app');OUT=ROOT/'docs/qa/E04/refresh-review-20261016'
BASE=ROOT/'.runtime/e04-refresh-fix-20261016/baseline'
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
records=json.loads((BASE/'workspace.json').read_text(encoding='utf-8-sig'))
changes=[r['path'] for r in records if (ROOT/r['path']).is_file()!=r['exists'] or ((ROOT/r['path']).is_file() and sha(ROOT/r['path'])!=r['sha256'])]
stage=subprocess.check_output(['git','diff','--cached','--binary'],cwd=ROOT)
result={'developerBaselineCount':len(records),'changedSinceDeveloperBaseline':changes,'stagedMatchesDeveloperBaseline':stage==(BASE/'git-staged.patch').read_bytes()}
(OUT/'workspace-baseline-audit.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
names=subprocess.check_output(['git','ls-files','--cached','--others','--exclude-standard','-z'],cwd=ROOT).decode('utf-8').split('\0')
snapshot=[]
for name in sorted(set(names)-{''}):
    if name.startswith('docs/qa/E04/refresh-review-20261016/'):continue
    p=ROOT/name;snapshot.append({'path':name,'exists':p.is_file(),'sha256':sha(p) if p.is_file() else None})
(OUT/'workspace-before.json').write_text(json.dumps(snapshot,ensure_ascii=False,indent=2),encoding='utf-8')
(OUT/'staged-before.patch').write_bytes(stage)
print(json.dumps(result,ensure_ascii=False))
