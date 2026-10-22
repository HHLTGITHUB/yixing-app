"""复制本轮原探针沙盒的输出，记录输入来源与逐项哈希"""
from pathlib import Path
import hashlib,json,shutil
ROOT=Path('D:/yixing-app');OUT=Path(__file__).resolve().parent
WORK=ROOT/'.runtime/e06-review-fix-20261019-astra/sandbox'
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
rows=json.loads((OUT/'sandbox-source.json').read_text(encoding='utf-8'))
assert all(sha(ROOT/x['path'])==x['sha256']==sha(WORK/x['path']) for x in rows)
source=WORK/'docs/qa/E06/review-20261019-astra/probe-artifacts'
dest=OUT/'old-independent-artifacts';assert not dest.exists();shutil.copytree(source,dest)
origin=ROOT/'docs/qa/E06/review-20261019-astra/independent_test.dart'
config=json.loads((WORK/'app/.dart_tool/package_config.json').read_text(encoding='utf-8'))
package=next(x for x in config['packages'] if x['name']=='yixing_app')
evidence={'testPath':str(origin),'testSha256':sha(origin),'cwd':str(WORK/'app'),'package':package,'sourceCount':len(rows),'inputHashesUnchanged':True,'relativeOutputOriginal':str(source),'copiedOutput':str(dest),'artifacts':[{'path':p.relative_to(dest).as_posix(),'sha256':sha(p)} for p in sorted(dest.rglob('*')) if p.is_file()]}
(OUT/'old-independent-origin.json').write_text(json.dumps(evidence,ensure_ascii=False,indent=2),encoding='utf-8')
print('原十项探针输出复制完成，源码/夹具',len(rows),'项仍一致')
