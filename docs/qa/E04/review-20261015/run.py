"""各组串行运行并保留原始退出码，不改正式测试"""
from pathlib import Path
import json, subprocess, sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/review-20261015'
groups=json.loads((OUT/'probe-groups.json').read_text(encoding='utf-8'))
groups['independent']=[str(OUT/'independent_test.dart')]
groups['independent-fixed']=[str(OUT/'independent_test.dart')]
groups['cover-return-control']=[str(OUT/'cover_return_test.dart')]
for group in sys.argv[1:]:
    log=OUT/f'{group}.log'
    if log.exists(): raise RuntimeError(f'不覆盖 {log}')
    args=['D:/yixing-tools/flutter/bin/flutter.bat','--no-version-check','test','--concurrency=1','--reporter','expanded',*groups[group]]
    with log.open('wb') as f:
        result=subprocess.run(args,cwd=ROOT/'app',stdout=f,stderr=subprocess.STDOUT)
    (OUT/f'{group}.exit.txt').write_text(str(result.returncode),encoding='utf-8')
    print(group,result.returncode,flush=True)
    print('\n'.join(log.read_text(encoding='utf-8',errors='replace').splitlines()[-6:]),flush=True)
