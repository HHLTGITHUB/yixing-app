"""为原十项探针建立当前输入的独立副本，旧相对输出被限制在新沙盒"""
from pathlib import Path
import hashlib,json,shutil
ROOT=Path('D:/yixing-app');OUT=Path(__file__).resolve().parent
WORK=ROOT/'.runtime/e06-review-fix2-20261020-astra/sandbox'
assert not WORK.exists()
def digest(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
files=[]
for folder in ['lib','test','assets']:
    files += [p for p in (ROOT/'app'/folder).rglob('*') if p.is_file()]
files += [ROOT/'app'/n for n in ['pubspec.yaml','pubspec.lock','analysis_options.yaml']]
files += [ROOT/n for n in ['docs/qa/E01/fixtures/e01-landscape.png','docs/qa/E03/fixtures/self-made-landscape.mp4']]
rows=[]
for p in files:
    rel=p.relative_to(ROOT); dst=WORK/rel;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,dst)
    assert digest(dst)==digest(p)
    rows.append({'path':rel.as_posix(),'sha256':digest(p)})
(OUT/'sandbox-source.json').write_text(json.dumps(rows,ensure_ascii=False,indent=2),encoding='utf-8')
print('独立沙盒源码和夹具',len(rows),'项逐字节一致')
