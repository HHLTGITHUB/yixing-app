"""执行本轮命令，保存参数、日志、退出码，拒绝覆盖先前证据"""
from pathlib import Path
import json, os, subprocess, sys

ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
FLUTTER = 'D:/yixing-tools/flutter/bin/flutter.bat'
OLD = ROOT/'docs/qa/E04/review-20261015'
groups = json.loads((OLD/'probe-groups.json').read_text(encoding='utf-8'))
groups.update({
    'cover': [str(OLD/'cover_return_test.dart')],
    'boundary': [str(OLD/'independent_test.dart')],
    'race': [str(ROOT/'docs/qa/E04/fix-review-20261016/page_both_test.dart')],
    'refresh': [str(ROOT/'docs/qa/E04/refresh-review-20261016/shared_refresh_test.dart')],
    'e05': ['test/e05_cleanup_test.dart', 'test/e05_playback_cleanup_test.dart', 'test/e05_page_test.dart'],
    'e05-independent': [str(ROOT/'docs/qa/E05/review-20261019/independent_test.dart')],
    'e06-final': ['test/e06_backup_test.dart'],
})
for name in sys.argv[1:]:
    cwd = ROOT/'app'
    if name.startswith('default'):
        args = ['pwsh','-NoProfile','-File',str(ROOT/'scripts/app.ps1'),'-Action','check']
    elif name.startswith('apk'):
        args = ['pwsh','-NoProfile','-File',str(ROOT/'scripts/app.ps1'),'-Action','apk']
    elif name == 'isolated-apk':
        args = ['pwsh','-NoProfile','-File',str(OUT/'build-android-qa.ps1')]
    elif name == 'adb':
        args = ['D:/yixing-tools/android-sdk/platform-tools/adb.exe','devices','-l']
    elif name == 'diff-check':
        args = ['git','diff','--check']
    elif name.startswith(('crash','resume')):
        args = [FLUTTER,'--no-version-check','run','-d','flutter-tester','-t',str(OUT/'crash_probe.dart'),f'--dart-define=E06_CRASH_PHASE={name.split("-")[0]}']
    elif name.startswith('windows'):
        args = [FLUTTER,'--no-version-check','run','-d','flutter-tester','-t',str(OUT/'page_preview.dart'),f'--dart-define=E06_CAPTURE_DIR={(OUT/name).as_posix()}']
    else:
        args = [FLUTTER,'--no-version-check','test','--concurrency=1','--reporter','expanded',*groups[name]]
    log = OUT/f'{name}.log'
    assert not log.exists(), f'拒绝覆盖 {log}'
    (OUT/f'{name}.command.json').write_text(json.dumps({'args':args,'cwd':str(cwd)},ensure_ascii=False,indent=2),encoding='utf-8')
    env = dict(os.environ)
    if name == 'e06-final': env['E06_ARTIFACT_DIR'] = str(OUT/'final-artifacts')
    with log.open('wb') as output:
        result = subprocess.run(args,cwd=cwd,env=env,stdout=output,stderr=subprocess.STDOUT)
    (OUT/f'{name}.exit.txt').write_text(str(result.returncode),encoding='utf-8')
    print(name,result.returncode,flush=True)
    print('\n'.join(log.read_text(encoding='utf-8',errors='replace').splitlines()[-7:]),flush=True)
