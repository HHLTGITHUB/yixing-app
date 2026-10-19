"""本轮基线、源码和 APK 核对；只写 E05 新目录"""
from pathlib import Path
import hashlib,json,shutil,subprocess,sys,difflib
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app'); OUT=Path(__file__).resolve().parent
BASE=ROOT/'.runtime/e05-20261017-043244'; DELIVERY=BASE/'delivery'
def digest(path):
    with path.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
def save(path,value):path.write_text(json.dumps(value,ensure_ascii=False,indent=2),encoding='utf-8')
def source_paths():
    paths=set()
    for folder in ['app/lib','app/test','app/android','app/ios','app/assets','scripts']:
        for p in (ROOT/folder).rglob('*'):
            if not p.is_file() or {'build','.gradle','.kotlin','ephemeral','Pods','.symlinks','xcuserdata'}.intersection(p.parts):continue
            if p.name in {'local.properties','key.properties'} or p.suffix in {'.jks','.keystore','.pem','.key','.p12','.p8','.mobileprovision'}:continue
            paths.add(p.relative_to(ROOT).as_posix())
    paths.update(['app/pubspec.yaml','app/pubspec.lock','app/analysis_options.yaml','AGENTS.md','开发计划.md','技术架构路线图.md','conductor/tracks.md','docs/agent-handoff.md','docs/contracts/app-api-v1.md','docs/open-source.md','docs/qa/E05-checks.md'])
    for p in OUT.rglob('*'):
        if p.is_file() and p.name not in {'sources.json','artifact-index.json','audit-final.json','workspace-audit.json'}:paths.add(p.relative_to(ROOT).as_posix())
    for p in (ROOT/'docs/qa/E01/fixtures').rglob('*'):
        if p.is_file():paths.add(p.relative_to(ROOT).as_posix())
    return sorted(paths)
if sys.argv[1]=='freeze':
    DELIVERY.mkdir(exist_ok=False)
    records=[]
    for name in source_paths():
        src=ROOT/name;dst=DELIVERY/'source'/name;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(src,dst)
        records.append(dict(path=name,sha256=digest(src),bytes=src.stat().st_size))
    save(OUT/'sources.json',records);save(DELIVERY/'sources.json',records)
    apks=[]
    for source,name in [('app/build/app/outputs/flutter-apk/app-debug.apk','yixing-e05-debug.apk'),('.runtime/e05-20261017-043244/androidqa/app/build/app/outputs/flutter-apk/app-debug.apk','yixing-e05-qa-debug.apk')]:
        src=ROOT/source;dst=DELIVERY/name;shutil.copy2(src,dst);apks.append(dict(source=source,fixedPath=str(dst),sha256=digest(src),bytes=src.stat().st_size))
    save(OUT/'apks.json',apks);save(DELIVERY/'apks.json',apks)
    print('固定',len(records),'项源码/证据与双 APK')
else:
    changed=[];diff=[]
    for row in json.loads((BASE/'baseline.json').read_text(encoding='utf-8-sig')):
        p=ROOT/row['path']
        if not p.is_file() or digest(p).lower()!=row['hash'].lower():
            changed.append(row['path'])
            if p.is_file() and p.suffix in {'.dart','.md'}:
                diff.extend(difflib.unified_diff((BASE/'before'/row['path']).read_text(encoding='utf-8').splitlines(True),p.read_text(encoding='utf-8').splitlines(True),fromfile='开工/'+row['path'],tofile='当前/'+row['path']))
    allowed=json.loads((OUT/'changed-existing.json').read_text(encoding='utf-8'))
    unexpected=sorted(set(changed)-set(allowed))
    old_names={r['path'].replace('\\','/') for r in json.loads((BASE/'baseline.json').read_text(encoding='utf-8-sig'))}
    names=subprocess.check_output(['git','ls-files','--cached','--others','--exclude-standard','-z'],cwd=ROOT).decode('utf-8').split('\0')
    added=sorted(n for n in set(names)-old_names-{''} if (ROOT/n).is_file())
    permitted={'app/lib/features/media/data/local_media_cleanup.dart','app/lib/features/media/data/media_file_access.dart','app/test/e05_cleanup_test.dart','app/test/e05_playback_cleanup_test.dart','app/test/e05_page_test.dart','app/test/support/e05_cleanup_preview.dart','docs/qa/E05-checks.md'}
    unexpected_added=[n for n in added if n not in permitted and not n.startswith('docs/qa/E05/')]
    unexpected.extend(unexpected_added)
    staged=subprocess.check_output(['git','diff','--cached','--binary'],cwd=ROOT)==(BASE/'staged.patch').read_bytes()
    old_errors=[];old_count=0
    for filename in ['prior-evidence.json','prior-apks.json','prior-fixed.json']:
        for row in json.loads((BASE/filename).read_text(encoding='utf-8')):
            old_count+=1;p=ROOT/row['path']
            if not p.is_file() or digest(p)!=row['sha256']:old_errors.append(row['path'])
    sources=[]
    if (OUT/'sources.json').exists():
        for row in json.loads((OUT/'sources.json').read_text(encoding='utf-8')):
            sources.append(dict(path=row['path'],matches=digest(ROOT/row['path'])==digest(DELIVERY/'source'/row['path'])==row['sha256']))
    apks=[]
    if (OUT/'apks.json').exists():
        for row in json.loads((OUT/'apks.json').read_text(encoding='utf-8')):apks.append(dict(path=row['source'],matches=digest(ROOT/row['source'])==digest(Path(row['fixedPath']))==row['sha256']))
    isolated=[]
    for p in (ROOT/'app/lib').rglob('*.dart'):
        q=BASE/'androidqa/app/lib'/p.relative_to(ROOT/'app/lib')
        if q.is_file():isolated.append(dict(path=p.relative_to(ROOT).as_posix(),matches=digest(p)==digest(q)))
    (OUT/'implementation.diff').write_text(''.join(diff),encoding='utf-8') if not sources else None
    result=dict(changed=changed,added=added,unexpected=unexpected,stagedUnchanged=staged,oldArtifactCount=old_count,oldErrors=old_errors,sources=sources,apks=apks,isolatedProduction=isolated)
    save(OUT/'audit-final.json',result)
    assert not unexpected and staged and not old_errors and all(r['matches'] for r in sources+apks+isolated)
    print('范围内变化',len(changed),'原证据/APK',old_count,'固定源码/证据',len(sources),'暂存区保持')
