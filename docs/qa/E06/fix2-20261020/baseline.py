from pathlib import Path
import hashlib,json,shutil,subprocess
root=Path('D:/yixing-app');out=root/'.runtime/e06-fix2-20261020';out.mkdir(exist_ok=False)
paths=subprocess.check_output(['git','ls-files','-z','--cached','--others','--exclude-standard'],cwd=root).decode().split('\0')
paths+=['开发计划.md','技术架构路线图.md','大纲.md','技术方案与上线准备.md','注意事项.md']
manifest={}
for rel in sorted(set(paths)):
 p=root/rel
 if not p.is_file() or rel.startswith('docs/qa/E06/fix2-20261020/'):continue
 dst=out/'before'/rel;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,dst)
 with p.open('rb') as f:manifest[rel]=hashlib.file_digest(f,'sha256').hexdigest()
for p in (root/'app/build').rglob('*.apk'):
 dst=out/'working-apks'/p.relative_to(root);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,dst)
for name,args in {'status':['status','--porcelain=v1','-uall'],'head':['rev-parse','HEAD'],'branch':['branch','--show-current'],'staged':['diff','--cached','--binary'],'unstaged':['diff','--binary']}.items():
 (out/(name+'.txt')).write_bytes(subprocess.check_output(['git',*args],cwd=root))
(out/'baseline.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8')
print('恢复基线',len(manifest))
