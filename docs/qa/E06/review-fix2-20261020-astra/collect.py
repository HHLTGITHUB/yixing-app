"""复制两轮原探针的全新沙盒输出并核对来源，绝不覆盖旧审查目录"""
from pathlib import Path
import hashlib,json,shutil
ROOT=Path('D:/yixing-app');OUT=Path(__file__).resolve().parent
WORK=ROOT/'.runtime/e06-review-fix2-20261020-astra/sandbox'
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
rows=json.loads((OUT/'sandbox-source.json').read_text(encoding='utf-8'))
assert all(sha(ROOT/x['path'])==x['sha256']==sha(WORK/x['path']) for x in rows)
config=json.loads((WORK/'app/.dart_tool/package_config.json').read_text(encoding='utf-8'))
items=[]
for name,folder in [('old-independent','review-20261019-astra'),('second-independent','review-fix-20261019-astra')]:
    source=WORK/'docs/qa/E06'/folder/'probe-artifacts';dest=OUT/(name+'-artifacts')
    assert not dest.exists();shutil.copytree(source,dest)
    test=ROOT/'docs/qa/E06'/folder/'independent_test.dart'
    items.append({'group':name,'testPath':str(test),'testSha256':sha(test),'sourceOutput':str(source),'copiedOutput':str(dest),'files':[{'path':p.relative_to(dest).as_posix(),'sha256':sha(p)} for p in sorted(dest.rglob('*')) if p.is_file()]})
(OUT/'independent-origin.json').write_text(json.dumps({'cwd':str(WORK/'app'),'sourceCount':len(rows),'allSourceHashesUnchanged':True,'package':next(x for x in config['packages'] if x['name']=='yixing_app'),'runs':items},ensure_ascii=False,indent=2),encoding='utf-8')
print('两轮原探针输出已复制，本轮126项输入仍一致')
