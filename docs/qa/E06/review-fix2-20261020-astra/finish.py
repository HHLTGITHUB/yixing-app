"""先完成证据/范围核验，机器结果暂存在本地，应用层收尾后再发布"""
from pathlib import Path
import hashlib,json,re,struct,subprocess
ROOT=Path('D:/yixing-app');OUT=Path(__file__).resolve().parent;LOCAL=ROOT/'.runtime/e06-review-fix2-20261020-astra'
def save(name,value):
    p=OUT/name;assert not p.exists();p.write_text(json.dumps(value,ensure_ascii=False,indent=2),encoding='utf-8')
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def run(name,args):
    log=OUT/f'{name}.log';assert not log.exists();save(f'{name}.command.json',{'args':args,'cwd':str(ROOT)})
    with log.open('wb') as f:r=subprocess.run(args,cwd=ROOT,stdout=f,stderr=subprocess.STDOUT)
    (OUT/f'{name}.exit.txt').write_text(str(r.returncode),encoding='utf-8');assert r.returncode==0,name
run('status-update',['python','-X','utf8',str(OUT/'update_status.py')])
run('audit-after',['python','-X','utf8',str(OUT/'audit.py'),'after'])
run('diff-check-final',['git','diff','--check'])
rows=json.loads((OUT/'sandbox-source.json').read_text(encoding='utf-8'))
assert all(sha(ROOT/r['path'])==r['sha256']==sha(LOCAL/'sandbox'/r['path']) for r in rows)
e=json.loads((OUT/'windows/evidence.json').read_text(encoding='utf-8'))
assert len(e['captures'])==18 and len(e['checks'])==20 and all(c['matches'] for c in e['checks']) and not e['flutterErrors']
viewed={'normal-390-844-1.0.png','media-success-390-844-1.0.png','normal-360-800-1.3.png','media-success-360-800-1.3.png','metadata-success-360-800-1.3.png','handoff-failed-360-800-1.3.png','missing-failed-360-800-1.3.png','empty-360-800-1.3.png'}
images=[]
for c in e['captures']:
    path=OUT/'windows'/c['file'];data=path.read_bytes();size=struct.unpack('>II',data[16:24]);assert list(size)==c['viewport']
    images.append({'path':'windows/'+c['file'],'size':size,'sha256':sha(path),'manuallyViewed':c['file'] in viewed})
save('screenshots.json',{'items':images,'manuallyViewedCount':len(viewed),'observations':'实际查看八图；中文和长路径可换行、长页可滚动，所看视区无横向溢出。不是整图或平台手势验收。'})
pre=json.loads((OUT/'pre-commit-result.json').read_text(encoding='utf-8'));post=json.loads((OUT/'post-commit-result.json').read_text(encoding='utf-8'))
pre_marker=json.loads((LOCAL/'pre-commit-crash/crash-marker.json').read_text(encoding='utf-8'));post_marker=json.loads((LOCAL/'post-commit-crash/marker.json').read_text(encoding='utf-8'))
save('pre-commit-marker.json',pre_marker);save('post-commit-marker.json',post_marker)
assert pre['differentProcess'] and pre['incompleteTargetRejected'] and pre['rolledBackTripCount']==0 and pre['photos']==pre['videos']==1 and pre['oldJournal']['state']=='preparing'
assert pre_marker['pid']==pre['previousPid'] and pre_marker['stage']=='beforeCommit'
assert post['differentProcess'] and post['existingTargetRejected'] and post['committedTripsPreserved']==post['freshRetryTrips']==post['freshPhotos']==post['freshVideos']==1 and post['oldJournal']['state']=='preparing'
assert post_marker['pid']==post['crashedPid'] and post['checkpoint']=='committed'
expected={'default':0,'e06':0,'e05':0,'e05-independent':0,'old-independent-retry':0,'second-independent':0,'independent':1,'long-path-observation':0,'pre-crash':0,'pre-resume':0,'crash':2,'resume':2,'original':1,'adapted':0,'windows':0,'adb':0,'latest':0,'first':0,'cover':0,'race':0,'boundary':0,'refresh':0}
for k,v in expected.items():assert int((OUT/f'{k}.exit.txt').read_text().strip())==v,k
assert '+4 -1:' in (OUT/'independent.log').read_text(encoding='utf-8')
assert '+12: All tests passed!' in (OUT/'second-independent.log').read_text(encoding='utf-8')
lp=json.loads((OUT/'long-path-observation.json').read_text(encoding='utf-8'))
assert lp[0]['journalState']=='complete' and lp[1]['journalState']=='failed' and lp[1]['unknownPreserved']
assert all(x['retainedAnchorCount']==1 and x['anchorContents']==[['.restore-owner']] for x in lp)
assert not (OUT/'next-task-prompt.md').exists()
result={'status':'passed','reportPath':str(OUT/'report.md').replace('\\','/'),'reviewDate':'2026-10-19','head':'6cb91c1de1f273931b0c9de46876d5e2c6d914fd','acceptedScope':'E06 Windows 本地功能：正式页面导出、保存校验、隔离 v7 恢复和既有 repository 回读；按用户要求本次任务结束',
 'closedFindings':[{'id':'P2-1','scope':'第一轮恢复字段的原 Windows 关闭范围保留'},{'id':'P2-2','scope':'第一轮目标认领及阶段间并发原 Windows 关闭范围保留'},{'id':'P2-3','scope':'空/NULL 源 ID 不再被分页遗漏；原复现及 rowid 极值/多批/选择边界通过'},{'id':'P3-1','scope':'本轮所测 Unicode 长路径创建、完整恢复、关闭重开、再备份及 E05 清理通过；不外推任意路径或 UNC'}],
 'findings':[{'id':'P3-2','priority':3,'blocking':False,'title':'Windows 长路径正常结束后可能保留小型父锚点','location':{'path':'app/lib/features/backup/data/restore_directory_claim.dart','startLine':128,'endLine':141},'impact':'普通长路径 listSync 失败进入保全回退，成功/冲突各留一个仅含归属 token 的随机目录；不影响恢复、未知文件保全或新目标重试','reproductionEvidence':['independent.log','long_path_observation_test.dart','long-path-observation.log','long-path-observation.json'],'disposition':'本轮非阻断限制明确保留；未来单独维护时可让已确认归属的锚点枚举使用扩展路径，不扫删未知目录'}],
 'validation':{'default':'首次512/512，退出0','e06':'74/74','priorIndependent':'原两轮10/10、12/12，独立126项一致源码沙盒','newIndependent':'4通过/1观察代码普通长路径枚举失败；额外观察1/1，原失败保留且不记5/5','e05':'22/22、七项7/7','regressions':'E03 4/4、5/5；E04 1/1、2/2、6/6、3/3；U1原样11/2与旧适配13/13分列','pages':'18张、20项、Flutter错误0，人工查看8张，四份页面产物真实恢复','processes':'提交前28404→25648回滚0；提交后29512→28876保留1；旧目标拒绝、新目标恢复；提交后两工具退出2','android':'固定debug双包及构建输入核对；本轮未重建或安装，无设备，系统保存/mkdir实机未验','ios':'入口不启用，构建和设备未验'},
 'preservedBoundaries':['E02稳定性观察和旧E01默认间歇失败','Android15根因/迁移/门禁/交互','真机/iOS/macOS/release/签名','E07/整图/A02/I03/D06/A09整体/E阶段/双端','长期中断现场和小锚点空间维护'],
 'nextPromptPath':None,'nextTaskStatus':'stopped_by_user','userDirective':'继续，审查如果通过的话，E06这个任务就结束吧，开发的那个会话也结束','developmentThreadId':'01a154a0-d036-70d2-bdf9-3140366e66fa','artifactIndexPath':str(OUT/'artifact-index.json').replace('\\','/')}
links=re.findall(r'\]\(([^)]+)\)',(OUT/'report.md').read_text(encoding='utf-8'));pending={'./review-result.json','./artifact-index.json','./finish-result.json','./closure.json'}
missing=[x for x in links if x not in pending and not x.startswith(('http','/')) and not (OUT/x.split('#')[0]).exists()];assert not missing,missing
(LOCAL/'prepared-result.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
save('finish-result.json',{'status':'verified_pending_app_closure','reviewStatus':'passed','audit':'audit-after.json','sandboxCount':len(rows),'pageChecks':20,'screenshots':18,'manuallyViewed':8,'processMarkersVerified':True,'commandExitsVerified':expected,'reportLinksChecked':len(links),'missingLinks':missing,'nextTaskStatus':'stopped_by_user'})
print('全部收尾核验通过，E06限定Windows范围通过；待开发会话归档后发布机器结果，无下一任务')
