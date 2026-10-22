"""保存本轮命令、退出码和原始日志，拒绝覆盖旧证据"""
from pathlib import Path
import json, os, subprocess, sys

ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
PREV = ROOT/'docs/qa/E06/20261019-implementation'
FLUTTER = 'D:/yixing-tools/flutter/bin/flutter.bat'
SANDBOX = ROOT/'.runtime/e06-fix2-20261020/probe-sandbox-final/app'
groups = json.loads((ROOT/'docs/qa/E04/review-20261015/probe-groups.json').read_text(encoding='utf-8'))
groups.update({
 'cover': [str(ROOT/'docs/qa/E04/review-20261015/cover_return_test.dart')],
 'boundary': [str(ROOT/'docs/qa/E04/review-20261015/independent_test.dart')],
 'race': [str(ROOT/'docs/qa/E04/fix-review-20261016/page_both_test.dart')],
 'refresh': [str(ROOT/'docs/qa/E04/refresh-review-20261016/shared_refresh_test.dart')],
 'e05': ['test/e05_cleanup_test.dart','test/e05_playback_cleanup_test.dart','test/e05_page_test.dart'],
 'e05-independent': [str(ROOT/'docs/qa/E05/review-20261019/independent_test.dart')],
 'e06': ['test/e06_restore_validation_test.dart','test/e06_backup_test.dart','test/e06_export_cursor_test.dart'],
 'e06-final': ['test/e06_restore_validation_test.dart','test/e06_backup_test.dart','test/e06_export_cursor_test.dart'],
 'independent': [str(ROOT/'docs/qa/E06/review-20261019-astra/independent_test.dart')],
 'independent-final': [str(ROOT/'docs/qa/E06/review-20261019-astra/independent_test.dart')],
 'independent-confirm': [str(ROOT/'docs/qa/E06/review-20261019-astra/independent_test.dart')],
 'second-independent': [str(ROOT/'docs/qa/E06/review-fix-20261019-astra/independent_test.dart')],
 'second-confirm': [str(ROOT/'docs/qa/E06/review-fix-20261019-astra/independent_test.dart')],
 'failed-prior': ['test/e01_page_test.dart','test/e02_fix_test.dart'],
 'failed-e01': ['test/e01_page_test.dart'],
})
for name in sys.argv[1:]:
 cwd=ROOT/'app';env=dict(os.environ)
 if name.startswith('default'):
  args=['pwsh','-NoProfile','-File',str(ROOT/'scripts/app.ps1'),'-Action','check']
 elif name.startswith('apk'):
  args=['pwsh','-NoProfile','-File',str(ROOT/'scripts/app.ps1'),'-Action','apk']
 elif name == 'isolated-apk':
  args=['pwsh','-NoProfile','-File',str(OUT/'build-android-qa.ps1')]
 elif name == 'adb':
  args=['D:/yixing-tools/android-sdk/platform-tools/adb.exe','devices','-l']
 elif name == 'diff-check':
  args=['git','diff','--check']
 elif name.startswith('sandbox-pubget'):
  cwd=SANDBOX if name == 'sandbox-pubget' else SANDBOX.parent.parent/'probe-sandbox-confirm/app';args=[FLUTTER,'--no-version-check','pub','get']
 elif name.startswith('windows'):
  args=[FLUTTER,'--no-version-check','run','-d','flutter-tester','-t',str(PREV/'page_preview.dart'),f'--dart-define=E06_CAPTURE_DIR={(OUT/name).as_posix()}']
 elif name in ('crash','resume','post-crash','post-resume'):
  post=name.startswith('post-')
  args=[FLUTTER,'--no-version-check','run','-d','flutter-tester','-t',str(OUT/('post_commit_crash.dart' if post else 'crash_probe.dart')),f'--dart-define={"REVIEW_PHASE" if post else "E06_CRASH_PHASE"}={name.split("-")[-1]}']
 else:
  args=[FLUTTER,'--no-version-check','test','--concurrency=1','--reporter','expanded',*groups[name]]
  if name.startswith('independent') or name == 'second-independent': cwd=SANDBOX
  if name in ['independent-confirm','second-confirm']: cwd=SANDBOX.parent.parent/'probe-sandbox-confirm/app'
  if name == 'e06': env['E06_ARTIFACT_DIR']=str(OUT/'final-artifacts')
  if name == 'e06-final': env['E06_ARTIFACT_DIR']=str(OUT/'final-current-artifacts')
 log=OUT/f'{name}.log'
 assert not log.exists(), f'拒绝覆盖 {log}'
 (OUT/f'{name}.command.json').write_text(json.dumps({'args':args,'cwd':str(cwd)},ensure_ascii=False,indent=2),encoding='utf-8')
 with log.open('wb') as output:
  result=subprocess.run(args,cwd=cwd,env=env,stdout=output,stderr=subprocess.STDOUT)
 (OUT/f'{name}.exit.txt').write_text(str(result.returncode),encoding='utf-8')
 print(name,result.returncode,flush=True)
 print('\n'.join(log.read_text(encoding='utf-8',errors='replace').splitlines()[-7:]),flush=True)
