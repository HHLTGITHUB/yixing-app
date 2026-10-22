"""验证收尾材料并建立证据索引，所有结论读取实际文件"""
from pathlib import Path
import hashlib, json, re, struct, subprocess

ROOT=Path('D:/yixing-app'); OUT=Path(__file__).resolve().parent
def save(name, data): (OUT/name).write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
def digest(path):
    with path.open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
def run(name, args):
    log=OUT/f'{name}.log'; assert not log.exists()
    save(f'{name}.command.json',{'args':args,'cwd':str(ROOT)})
    with log.open('wb') as output: r=subprocess.run(args,cwd=ROOT,stdout=output,stderr=subprocess.STDOUT)
    (OUT/f'{name}.exit.txt').write_text(str(r.returncode),encoding='utf-8')
    assert r.returncode==0, f'{name} 失败，保留日志'

run('status-update',['python','-X','utf8',str(OUT/'update_status.py')])
run('audit-after',['python','-X','utf8',str(OUT/'audit.py'),'after'])
run('diff-check-final',['git','diff','--check'])
e=json.loads((OUT/'windows/evidence.json').read_text(encoding='utf-8'))
assert len(e['captures'])==18 and len(e['checks'])==20 and all(c['matches'] for c in e['checks']) and not e['flutterErrors']
viewed={'normal-390-844-1.0.png','cancel-save-390-844-1.0.png','media-success-390-844-1.0.png','normal-360-800-1.3.png','media-success-360-800-1.3.png','metadata-success-360-800-1.3.png','handoff-failed-360-800-1.3.png','missing-failed-360-800-1.3.png','empty-360-800-1.3.png'}
screens=[]
for c in e['captures']:
    path=OUT/'windows'/c['file']
    data=path.read_bytes(); assert data[:8]==b'\x89PNG\r\n\x1a\n'
    size=struct.unpack('>II',data[16:24]); assert list(size)==c['viewport']
    screens.append({'path':'windows/'+c['file'],'size':size,'sha256':digest(path),'manuallyViewed':c['file'] in viewed})
save('screenshots.json',{'items':screens,'manuallyViewedCount':len(viewed),'observations':'所查看九图中文和长路径正常换行，未见横向溢出；长页滚动显示按钮和结果。实际页面、隔离目录保存，不代表 Android 系统窗口或整图验收。'})
marker=ROOT/'.runtime/e06-review-20261019-astra/post-commit-crash/marker.json'
saved_marker=json.loads(marker.read_text(encoding='utf-8')); save('post-commit-marker.json',saved_marker)
process=json.loads((OUT/'post-commit-result.json').read_text(encoding='utf-8'))
assert process['differentProcess'] and process['checkpoint']=='committed' and process['oldJournal']['state']=='preparing'
assert process['existingTargetRejected'] and process['committedTripsPreserved']==1
assert process['freshRetryTrips']==process['freshPhotos']==process['freshVideos']==1
assert saved_marker['pid']==process['crashedPid'] and saved_marker['intendedExit']==76
assert (OUT/'crash.exit.txt').read_text().strip()=='2' and (OUT/'resume.exit.txt').read_text().strip()=='2'
result=json.loads((OUT/'review-result.json').read_text(encoding='utf-8'))
assert result['status']=='changes_requested' and result['nextPromptPath'] is None and len(result['findings'])==2
assert (OUT/'independent.exit.txt').read_text().strip()=='1'
links=re.findall(r'\]\(([^)]+)\)',(OUT/'report.md').read_text(encoding='utf-8'))
missing=[l for l in links if not l.startswith(('http','/')) and l not in ['./artifact-index.json','./finish-result.json'] and not (OUT/l.split('#')[0]).exists()]
assert not missing, missing
save('finish-result.json',{'sourceScopeAudit':'audit-after.json','pageChecks':20,'screenshots':18,'manuallyViewed':9,'postCommitFieldsVerified':True,'flutterToolExitCodes':{'crash':2,'resume':2},'reviewStatus':result['status'],'reportLinksChecked':len(links),'missingLinks':missing,'indexExcludes':['artifact-index.json','finish.log','finish.exit.txt']})
index=[{'path':p.relative_to(OUT).as_posix(),'bytes':p.stat().st_size,'sha256':digest(p)} for p in sorted(OUT.rglob('*')) if p.is_file() and p.name not in {'artifact-index.json','finish.log','finish.exit.txt'}]
save('artifact-index.json',index)
print('收尾核对通过；审查结论仍为 changes_requested；证据',len(index),'项')
