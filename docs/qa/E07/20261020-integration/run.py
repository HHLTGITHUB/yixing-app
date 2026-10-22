"""执行 E07 页面取证，保留命令、日志和退出码，不覆盖旧证据"""
from pathlib import Path
import json, os, subprocess, sys

ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
FLUTTER = 'D:/yixing-tools/flutter/bin/flutter.bat'

for name in sys.argv[1:]:
    if name != 'windows':
        raise SystemExit(f'未知场景：{name}')
    target = OUT/'windows'
    args = [
        FLUTTER,
        '--no-version-check',
        'run',
        '-d',
        'flutter-tester',
        '-t',
        str(OUT/'page_preview.dart'),
        f'--dart-define=E07_CAPTURE_DIR={target.as_posix()}',
    ]
    log = OUT/'windows.log'
    if log.exists():
        raise SystemExit(f'拒绝覆盖 {log}')
    (OUT/'windows.command.json').write_text(
        json.dumps({'args': args, 'cwd': str(ROOT/'app')}, ensure_ascii=False, indent=2),
        encoding='utf-8',
    )
    env = dict(os.environ)
    with log.open('wb') as output:
        result = subprocess.run(
            args,
            cwd=ROOT/'app',
            env=env,
            stdout=output,
            stderr=subprocess.STDOUT,
        )
    (OUT/'windows.exit.txt').write_text(str(result.returncode), encoding='utf-8')
    print(name, result.returncode, flush=True)
    print('\n'.join(log.read_text(encoding='utf-8', errors='replace').splitlines()[-12:]), flush=True)
