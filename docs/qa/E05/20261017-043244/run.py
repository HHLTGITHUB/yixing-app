"""独立运行默认与旧探针，原字节读取，结果只写本轮目录"""
from pathlib import Path
import subprocess,json,sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=Path(__file__).resolve().parent
OLD=ROOT/'docs/qa/E04/review-20261015'
FLUTTER='D:/yixing-tools/flutter/bin/flutter.bat'
groups=json.loads((OLD/'probe-groups.json').read_text(encoding='utf-8'))
groups.update({'cover':[str(OLD/'cover_return_test.dart')],'boundary':[str(OLD/'independent_test.dart')]})
groups['race']=[str(ROOT/'docs/qa/E04/fix-review-20261016/page_both_test.dart')]
groups['new']=[str(ROOT/'docs/qa/E04/refresh-review-20261016/shared_refresh_test.dart')]
groups['e05']=['test/e05_cleanup_test.dart','test/e05_playback_cleanup_test.dart','test/e05_page_test.dart']
groups['page']=['test/e05_page_test.dart']
groups['page-second']=['test/e05_page_test.dart']
groups['e01-retry']=['test/e01_page_test.dart']
groups.update({key+'-final':value for key,value in list(groups.items())})
for group in sys.argv[1:]:
    if group in ['default','default-final']:args=['pwsh','-NoProfile','-File',str(ROOT/'scripts/app.ps1'),'-Action','check']
    elif group=='analyze':args=[FLUTTER,'--no-version-check','analyze']
    else:args=[FLUTTER,'--no-version-check','test','--concurrency=1','--reporter','expanded',*groups[group]]
    log=OUT/f'{group}.log'
    if log.exists():raise RuntimeError(f'不覆盖 {log}')
    (OUT/f'{group}.command.json').write_text(json.dumps({'args':args,'cwd':str(ROOT/'app')},ensure_ascii=False,indent=2),encoding='utf-8')
    with log.open('wb') as f:result=subprocess.run(args,cwd=ROOT/'app',stdout=f,stderr=subprocess.STDOUT)
    (OUT/f'{group}.exit.txt').write_text(str(result.returncode),encoding='utf-8')
    print(group,result.returncode,flush=True)
    print('\n'.join(log.read_text(encoding='utf-8',errors='replace').splitlines()[-5:]),flush=True)
