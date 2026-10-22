"""应用层收尾成功后发布最终机器结论，停止旧接续状态并建立证据哈希索引"""
from pathlib import Path
import hashlib,json,re,shutil
ROOT=Path('D:/yixing-app');OUT=Path(__file__).resolve().parent;LOCAL=ROOT/'.runtime/e06-review-fix2-20261020-astra'
def encode(value):return json.dumps(value,ensure_ascii=False,indent=2).encode('utf-8')
def sha(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
result=json.loads((LOCAL/'prepared-result.json').read_text(encoding='utf-8'))
assert result['status']=='passed' and result['nextPromptPath'] is None and result['nextTaskStatus']=='stopped_by_user'
assert not (OUT/'next-task-prompt.md').exists() and not (OUT/'review-result.json').exists()
closure=json.loads((OUT/'closure.json').read_text(encoding='utf-8'))
assert closure['developmentThread']['id']=='01a154a0-d036-70d2-bdf9-3140366e66fa' and closure['developmentThread']['archived'] is True
config_path=Path('C:/Users/xuxuelin/.codex/automations/automation/automation.toml')
if config_path.exists():
    config=config_path.read_text(encoding='utf-8')
    assert re.search(r'^status\s*=\s*"PAUSED"\s*$',config,re.M)
    assert closure['automation']['status']=='PAUSED'
else:
    # 保留当前不可核验与历史已暂停的区别，不因配置不可见重新建立接续
    assert closure['automation']['status']=='UNAVAILABLE'
    assert closure['automation']['lastObservedStatus']=='PAUSED'
automation_status=closure['automation']['status']
result['closurePath']=str(OUT/'closure.json').replace('\\','/')
result['developmentThreadArchived']=True
payload=encode(result)
flow=ROOT/'.runtime/e06-20261019/continuation/flow-state.json'
backup=LOCAL/'flow-state-before-completion.json';assert not backup.exists();shutil.copy2(flow,backup)
state=json.loads(flow.read_text(encoding='utf-8'))
state['authorizationBeforeCompletion']=state.get('authorization')
state.update({'phase':'complete','task':'E06','authorization':'用户在原Astra审查聊天最新明确要求：继续，审查通过后E06任务与开发会话结束；不再生成下一提示词或创建下一任务','stopAfterCurrentTask':True,'automaticContinuation':False,'nextPromptPath':None,'nextTaskStatus':'stopped_by_user','reviewResultPath':str(OUT/'review-result.json').replace('\\','/'),'completionScope':result['acceptedScope'],'implementationThreadId':closure['developmentThread']['id'],'implementationArchived':True,'automationStatus':automation_status,'handledReviewFingerprint':hashlib.sha256(payload).hexdigest()})
state.setdefault('reviewHistory',[]).append({'resultPath':state['reviewResultPath'],'status':'passed','fingerprint':state['handledReviewFingerprint']})
state['lastReviewObservation']={'status':'complete','note':'第三轮限定Windows独立复审通过，用户要求结束E06；原开发聊天已归档、本地接续结束、无下一任务；自动化历史暂停，当前配置不可核验'}
temporary=flow.with_suffix('.completion-new');assert not temporary.exists();temporary.write_bytes(encode(state));temporary.replace(flow)
finish=json.loads((OUT/'finish-result.json').read_text(encoding='utf-8'));finish.update({'status':'complete','developmentThreadArchived':True,'automationStatus':automation_status,'nextTaskStatus':'stopped_by_user','artifactIndexExcludes':['artifact-index.json','publish-retry.log','publish-retry.exit.txt']});(OUT/'finish-result.json').write_bytes(encode(finish))
index=[{'path':p.relative_to(OUT).as_posix(),'bytes':p.stat().st_size,'sha256':sha(p)} for p in sorted(OUT.rglob('*')) if p.is_file() and p.name not in {'artifact-index.json','publish-retry.log','publish-retry.exit.txt'}]
index.append({'path':'review-result.json','bytes':len(payload),'sha256':hashlib.sha256(payload).hexdigest()})
(OUT/'artifact-index.json').write_bytes(encode(index));(OUT/'review-result.json').write_bytes(payload)
print('已发布 passed，限定Windows范围；E06开发聊天已归档、本地接续结束、无下一任务；自动化历史暂停，当前配置不可核验；证据',len(index),'项')
