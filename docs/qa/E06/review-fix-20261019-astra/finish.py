"""审查材料收尾核验；机器结果最后发布，避免协调会话提前开始修改输入"""
from pathlib import Path
import hashlib,json,re,struct,subprocess
ROOT=Path('D:/yixing-app');OUT=Path(__file__).resolve().parent;LOCAL=ROOT/'.runtime/e06-review-fix-20261019-astra'
def encode(data):return json.dumps(data,ensure_ascii=False,indent=2).encode('utf-8')
def save(name,data):
    path=OUT/name;assert not path.exists(),f'拒绝覆盖 {path}';path.write_bytes(encode(data))
def sha(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def run(name,args):
    log=OUT/f'{name}.log';assert not log.exists()
    save(f'{name}.command.json',{'args':args,'cwd':str(ROOT)})
    with log.open('wb') as f:r=subprocess.run(args,cwd=ROOT,stdout=f,stderr=subprocess.STDOUT)
    (OUT/f'{name}.exit.txt').write_text(str(r.returncode),encoding='utf-8');assert r.returncode==0,f'{name} 失败'

run('status-update',['python','-X','utf8',str(OUT/'update_status.py')])
run('audit-after',['python','-X','utf8',str(OUT/'audit.py'),'after'])
run('diff-check-final',['git','diff','--check'])
rows=json.loads((OUT/'sandbox-source.json').read_text(encoding='utf-8'))
assert all(sha(ROOT/r['path'])==r['sha256']==sha(LOCAL/'sandbox'/r['path']) for r in rows)

e=json.loads((OUT/'windows/evidence.json').read_text(encoding='utf-8'))
assert len(e['captures'])==18 and len(e['checks'])==20 and all(x['matches'] for x in e['checks']) and not e['flutterErrors']
viewed={'normal-390-844-1.0.png','handoff-failed-390-844-1.0.png','normal-360-800-1.3.png','media-success-360-800-1.3.png','metadata-success-360-800-1.3.png','handoff-failed-360-800-1.3.png','missing-failed-360-800-1.3.png','empty-360-800-1.3.png'}
images=[]
for item in e['captures']:
    file=OUT/'windows'/item['file'];data=file.read_bytes();assert data[:8]==b'\x89PNG\r\n\x1a\n'
    size=struct.unpack('>II',data[16:24]);assert list(size)==item['viewport']
    images.append({'path':'windows/'+item['file'],'size':size,'sha256':sha(file),'manuallyViewed':item['file'] in viewed})
save('screenshots.json',{'items':images,'manuallyViewedCount':len(viewed),'observations':'本轮实际查看八张；中文与长保存路径换行、窄屏滚动正常，所看视区未见横向溢出。不代表 Android 系统窗口或七图设计验收。'})

pre=json.loads((OUT/'pre-commit-result.json').read_text(encoding='utf-8'));post=json.loads((OUT/'post-commit-result.json').read_text(encoding='utf-8'))
pre_marker=json.loads((LOCAL/'pre-commit-crash/crash-marker.json').read_text(encoding='utf-8'))
post_marker=json.loads((LOCAL/'post-commit-crash/marker.json').read_text(encoding='utf-8'))
save('pre-commit-marker.json',pre_marker);save('post-commit-marker.json',post_marker)
assert pre['differentProcess'] and pre['incompleteTargetRejected'] and pre['rolledBackTripCount']==0 and pre['photos']==pre['videos']==1 and pre['oldJournal']['state']=='preparing'
assert pre_marker['pid']==pre['previousPid'] and pre_marker['stage']=='beforeCommit'
assert post['differentProcess'] and post['existingTargetRejected'] and post['committedTripsPreserved']==post['freshRetryTrips']==post['freshPhotos']==post['freshVideos']==1
assert post_marker['pid']==post['crashedPid'] and post['checkpoint']=='committed' and post['oldJournal']['state']=='preparing'
expected={'default':0,'e06':0,'e05':0,'e05-independent':0,'old-independent':0,'independent':1,'long-path-diagnostic':0,'pre-crash':0,'pre-resume':0,'crash':2,'resume':2,'original':1,'adapted':0,'windows':0,'adb':0,'latest':0,'first':0,'cover':0,'race':0,'boundary':0,'refresh':0}
for k,v in expected.items():assert int((OUT/f'{k}.exit.txt').read_text().strip())==v,k
assert '+7 -5:' in (OUT/'independent.log').read_text(encoding='utf-8')
assert '+10: All tests passed!' in (OUT/'old-independent.log').read_text(encoding='utf-8')
lp=json.loads((OUT/'long-path-diagnostic.json').read_text(encoding='utf-8'))
assert lp[0]['stage']=='complete' and lp[1]['stage']=='prepare' and lp[1]['error'] and lp[1]['targetExists'] is False

result={
 'status':'changes_requested','reportPath':str(OUT/'report.md').replace('\\','/'),'reviewDate':'2026-10-19','head':'6cb91c1de1f273931b0c9de46876d5e2c6d914fd',
 'closedFindings':[{'id':'P2-1','scope':'第一轮恢复字段原复现，Windows 本地范围关闭；不包含新 P2-3 导出分页遗漏'},{'id':'P2-2','scope':'第一轮目标认领原复现和阶段间本地竞态关闭；不包含 Android 实机或同权限恶意逐调用抢占'}],
 'findings':[
  {'id':'P2-3','priority':2,'blocking':True,'title':'源库空或 NULL ID 被游标过滤，成功备份遗漏选中内容','location':{'path':'app/lib/features/backup/data/local_backup_service.dart','startLine':315,'endLine':320},'impact':'空 ID 旅程导出 recordCount=0 且保存成功但恢复拒绝；空/NULL 事件、轨迹点和媒体被静默漏掉，恢复无错误。','reproductionEvidence':['independent_test.dart','independent.log','probe-artifacts/source-empty-trip.json','probe-artifacts/source-place_event.json','probe-artifacts/source-track_point.json','probe-artifacts/source-media.json'],'requestedFix':'在同一快照事务内使选定有效范围中的坏 ID 在分页过滤前被检查，明确拒绝，不自动修库、不漏记录、不返回伪成功；保持分批效率和删除/媒体选择语义。'},
  {'id':'P3-1','priority':3,'blocking':False,'title':'Windows 长路径在父锚点 createTempSync 阶段失败','location':{'path':'app/lib/features/backup/data/restore_directory_claim.dart','startLine':20,'endLine':22},'impact':'305 字符有效父路径下恢复在 prepare 抛 PathNotFoundException，目标尚未建立；157 字符对照完整成功。无伪成功或错误目标写入。','reproductionEvidence':['independent.log','long_path_diagnostic_test.dart','long-path-diagnostic.log','long-path-diagnostic.json'],'requestedFix':'让父锚点同样支持长路径独占创建，或入口明确检查并提示路径限制；该项单独不阻断本轮。'}
 ],
 'validation':{'default':'498/498，退出 0','e06':'60/60，退出 0','e05':'22/22 和原独立 7/7','originalIndependent':'原十项 10/10，逐字节相同源码沙盒，旧证据未覆盖','newIndependent':'7 通过/5 失败，退出 1；四项 P2-3、一项 P3-1','diagnostic':'短路径成功，长路径 prepare 失败；诊断退出 0 不代表长路径通过','windowsPages':'18 张/20 项，Flutter 错误 0，人工查看 8 张','processes':'提交前 3420→51548 回滚 0；提交后 32248→37964 保留 1；旧目标拒绝、新目录恢复成立；提交后两命令退出 2','android':'原双 debug 构建和本轮固定包/输入核对，未重建安装，无设备；系统保存与 mkdir 未实机验证','ios':'保存入口未启用，构建和设备未验','historical':'U1 原样 11/2、旧适配 13/13 分列，E02 观察与原平台边界保留'},
 'nextPromptPath':None,'nextTaskStatus':'not_generated_review_failed','artifactIndexPath':str(OUT/'artifact-index.json').replace('\\','/')
}
links=re.findall(r'\]\(([^)]+)\)',(OUT/'report.md').read_text(encoding='utf-8'))
pending={'./review-result.json','./artifact-index.json','./finish-result.json'}
missing=[x for x in links if x not in pending and not x.startswith(('http','/')) and not (OUT/x.split('#')[0]).exists()];assert not missing,missing
save('finish-result.json',{'status':'complete','reviewStatus':'changes_requested','audit':'audit-after.json','sandboxInputs':len(rows),'pageChecks':20,'screenshots':18,'manuallyViewed':8,'processMarkersVerified':True,'commandExitsVerified':expected,'reportLinksChecked':len(links),'missingLinks':missing,'artifactIndexExcludes':['artifact-index.json','finish.log','finish.exit.txt']})
payload=encode(result)
index=[{'path':p.relative_to(OUT).as_posix(),'bytes':p.stat().st_size,'sha256':sha(p)} for p in sorted(OUT.rglob('*')) if p.is_file() and p.name not in {'artifact-index.json','finish.log','finish.exit.txt'}]
index.append({'path':'review-result.json','bytes':len(payload),'sha256':hashlib.sha256(payload).hexdigest()})
save('artifact-index.json',index)
final=OUT/'review-result.json';assert not final.exists();final.write_bytes(payload)
print('第二轮收尾完成，机器结果 changes_requested；原两项 P2 限定关闭，新 P2-3 需修复，P3-1 非阻断；证据',len(index),'项')
