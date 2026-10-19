"""最终源码的串行检查、实际页面与双 debug 构建"""
from pathlib import Path
import subprocess, json, sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app'); OUT=Path(__file__).resolve().parent
FLUTTER='D:/yixing-tools/flutter/bin/flutter.bat'
commands={
'check-complete':(['pwsh','-NoProfile','-File',str(ROOT/'scripts/app.ps1'),'-Action','check'],ROOT),
'windows-final':([FLUTTER,'--no-version-check','run','-d','flutter-tester','-t','test/support/e05_cleanup_preview.dart',f'--dart-define=E05_CAPTURE_DIR={OUT.as_posix()}/windows-final'],ROOT/'app'),
'windows-production-flow':([FLUTTER,'--no-version-check','run','-d','flutter-tester','-t','../docs/qa/E05/20261017-043244/e05_production_flow_preview.dart',f'--dart-define=E05_CAPTURE_DIR={OUT.as_posix()}/windows-production-flow'],ROOT/'app'),
'formal-apk':(['pwsh','-NoProfile','-File',str(ROOT/'scripts/app.ps1'),'-Action','apk'],ROOT),
'isolated-apk':(['pwsh','-NoProfile','-File',str(OUT/'build-android-qa.ps1')],ROOT),
'adb-devices':(['D:/yixing-tools/android-sdk/platform-tools/adb.exe','devices','-l'],ROOT),
'diff-check':(['git','diff','--check'],ROOT),
}
for name in sys.argv[1:]:
    args,cwd=commands[name]; log=OUT/f'{name}.log'
    if log.exists():raise RuntimeError(f'不覆盖旧日志 {log}')
    (OUT/f'{name}.command.json').write_text(json.dumps(dict(args=args,cwd=str(cwd)),ensure_ascii=False,indent=2),encoding='utf-8')
    with log.open('wb') as output: result=subprocess.run(args,cwd=cwd,stdout=output,stderr=subprocess.STDOUT)
    (OUT/f'{name}.exit.txt').write_text(str(result.returncode),encoding='utf-8')
    print(name,result.returncode,flush=True)
    print('\n'.join(log.read_text(encoding='utf-8',errors='replace').splitlines()[-10:]),flush=True)
