"""保留第一次原样输出，确认最终源码后建立第二个全新沙盒"""
from pathlib import Path
import hashlib,json,shutil
root=Path('D:/yixing-app');out=Path(__file__).resolve().parent
base=root/'.runtime/e06-fix2-20261020'
for name in ['independent','second-independent']:
 assert (out/f'{name}.exit.txt').read_text().strip()=='0'
for directory,label in [('review-20261019-astra','first'),('review-fix-20261019-astra','second')]:
 shutil.copytree(base/'probe-sandbox-final/docs/qa/E06'/directory/'probe-artifacts',out/f'{label}-independent-initial-artifacts')
shutil.copy2(out/'sandbox-source.json',out/'sandbox-source-before-message.json')
work=base/'probe-sandbox-confirm';assert not work.exists()
manifest={}
for group in ['lib','test','assets']:
 for src in (root/'app'/group).rglob('*'):
  if not src.is_file():continue
  rel=src.relative_to(root);dst=work/rel;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(src,dst)
  manifest[rel.as_posix()]=hashlib.sha256(src.read_bytes()).hexdigest()
for name in ['pubspec.yaml','pubspec.lock','analysis_options.yaml']:
 src=root/'app'/name;shutil.copy2(src,work/'app'/name);manifest['app/'+name]=hashlib.sha256(src.read_bytes()).hexdigest()
for rel in ['docs/qa/E01/fixtures/e01-landscape.png','docs/qa/E03/fixtures/self-made-landscape.mp4']:
 dst=work/rel;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(root/rel,dst)
(out/'sandbox-source.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8')
