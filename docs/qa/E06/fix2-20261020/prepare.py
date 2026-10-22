"""从当前源码建立原样探针沙盒，不覆盖旧 Astra 证据"""
from pathlib import Path
import hashlib,json,shutil
root=Path('D:/yixing-app');out=Path(__file__).resolve().parent
work=root/'.runtime/e06-fix2-20261020/probe-sandbox-final'
assert not work.exists()
def sha(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
manifest={}
for name in ['lib','test','assets']:
 for src in (root/'app'/name).rglob('*'):
  if not src.is_file():continue
  rel=src.relative_to(root);dst=work/rel;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(src,dst)
  manifest[str(rel).replace('\\','/')]=sha(src)
for name in ['pubspec.yaml','pubspec.lock','analysis_options.yaml']:
 src=root/'app'/name;dst=work/'app'/name;shutil.copy2(src,dst);manifest['app/'+name]=sha(src)
for rel in ['docs/qa/E01/fixtures/e01-landscape.png','docs/qa/E03/fixtures/self-made-landscape.mp4']:
 dst=work/rel;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(root/rel,dst)
assert all(sha(root/rel)==h==sha(work/rel) for rel,h in manifest.items())
(out/'sandbox-source.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8')
prev=root/'docs/qa/E06/20261019-implementation'
text=(prev/'build-android-qa.ps1').read_text(encoding='utf-8').replace('e06-20261019','e06-fix2-20261020')
(out/'build-android-qa.ps1').write_text(text,encoding='utf-8')
text=(prev/'crash_probe.dart').read_text(encoding='utf-8').replace('.runtime/e06-20261019/crash-probe-v2','.runtime/e06-fix2-20261020/crash-probe').replace('20261019-implementation/final-artifacts','fix2-20261020/final-artifacts').replace('20261019-implementation/crash-resume-second.json','fix2-20261020/crash-resume.json')
(out/'crash_probe.dart').write_text(text,encoding='utf-8')
text=(root/'docs/qa/E06/review-20261019-astra/post_commit_crash.dart').read_text(encoding='utf-8')
text=text.replace('e06-20261019-astra-postcommit','e06-fix2-20261020-postcommit').replace('review-20261019-astra/post-commit-result.json','fix2-20261020/post-commit-result.json')
# 保留原探针逻辑，仅把固定目录和结果输出移至本轮隔离位置
text=text.replace('review-20261019-astra','fix2-20261020')
text=text.replace('e06-artifacts/','final-artifacts/')
(out/'post_commit_crash.dart').write_text(text,encoding='utf-8')
print('沙盒源码',len(manifest))
