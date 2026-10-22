"""独立运行正式检查和原样探针，保存首次输出并拒绝覆盖"""
from pathlib import Path
import json, os, subprocess, sys

ROOT=Path('D:/yixing-app'); OUT=Path(__file__).resolve().parent
FLUTTER='D:/yixing-tools/flutter/bin/flutter.bat'
IMPL=ROOT/'docs/qa/E06/20261019-implementation'
groups=json.loads((ROOT/'docs/qa/E04/review-20261015/probe-groups.json').read_text(encoding='utf-8'))
groups.update({
 'cover':[str(ROOT/'docs/qa/E04/review-20261015/cover_return_test.dart')],
 'race':[str(ROOT/'docs/qa/E04/fix-review-20261016/page_both_test.dart')],
 'boundary':[str(ROOT/'docs/qa/E04/review-20261015/independent_test.dart')],
 'refresh':[str(ROOT/'docs/qa/E04/refresh-review-20261016/shared_refresh_test.dart')],
 'e05':['test/e05_cleanup_test.dart','test/e05_playback_cleanup_test.dart','test/e05_page_test.dart'],
 'e05-independent':[str(ROOT/'docs/qa/E05/review-20261019/independent_test.dart')],
 'e06':['test/e06_backup_test.dart','test/e06_restore_validation_test.dart','test/e06_export_cursor_test.dart'],
 'old-independent':[str(ROOT/'docs/qa/E06/review-20261019-astra/independent_test.dart')],
 'old-independent-retry':[str(ROOT/'docs/qa/E06/review-20261019-astra/independent_test.dart')],
 'independent':[str(OUT/'independent_test.dart')],
 'long-path-observation':[str(OUT/'long_path_observation_test.dart')],
 'second-independent':[str(ROOT/'docs/qa/E06/review-fix-20261019-astra/independent_test.dart')],
})
for name in sys.argv[1:]:
    cwd=ROOT/'app'
    if name=='default': args=['pwsh','-NoProfile','-File',str(ROOT/'scripts/app.ps1'),'-Action','check']
    elif name=='adb': args=['D:/yixing-tools/android-sdk/platform-tools/adb.exe','devices','-l']
    elif name=='diff-check': args=['git','diff','--check']
    elif name in ['crash','resume']: args=[FLUTTER,'--no-version-check','run','-d','flutter-tester','-t',str(OUT/'post_commit_crash.dart'),f'--dart-define=REVIEW_PHASE={name}']
    elif name in ['pre-crash','pre-resume']: args=[FLUTTER,'--no-version-check','run','-d','flutter-tester','-t',str(OUT/'pre_commit_crash.dart'),f'--dart-define=E06_CRASH_PHASE={name.split("-")[-1]}']
    elif name=='windows': args=[FLUTTER,'--no-version-check','run','-d','flutter-tester','-t',str(IMPL/'page_preview.dart'),f'--dart-define=E06_CAPTURE_DIR={(OUT/name).as_posix()}']
    elif name=='sandbox-pubget': args=[FLUTTER,'--no-version-check','pub','get','--offline']
    else: args=[FLUTTER,'--no-version-check','test','--concurrency=1','--reporter','expanded',*groups[name]]
    if name in ['old-independent','old-independent-retry','second-independent','sandbox-pubget']: cwd=ROOT/'.runtime/e06-review-fix2-20261020-astra/sandbox/app'
    if name in ['old-independent','old-independent-retry','second-independent','independent','long-path-observation']: args.insert(3,'--no-pub')
    log=OUT/f'{name}.log'; assert not log.exists(), f'拒绝覆盖 {log}'
    (OUT/f'{name}.command.json').write_text(json.dumps({'args':args,'cwd':str(cwd)},ensure_ascii=False,indent=2),encoding='utf-8')
    env=dict(os.environ)
    if name=='e06': env['E06_ARTIFACT_DIR']=str(OUT/'e06-artifacts')
    with log.open('wb') as output: result=subprocess.run(args,cwd=cwd,env=env,stdout=output,stderr=subprocess.STDOUT)
    (OUT/f'{name}.exit.txt').write_text(str(result.returncode),encoding='utf-8')
    print(name,result.returncode,flush=True)
    print('\n'.join(log.read_text(encoding='utf-8',errors='replace').splitlines()[-5:]),flush=True)
