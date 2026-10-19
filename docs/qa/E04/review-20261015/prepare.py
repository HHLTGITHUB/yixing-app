"""保留探针原字节，在独立目录补齐原相对导入依赖"""
from pathlib import Path
import re, hashlib, json, sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/review-20261015'
SUITE=OUT/'suite'
SUITE.mkdir(exist_ok=True)
records=[]
def copy(source, target):
    content=source.read_bytes()
    if target.exists():
        assert target.read_bytes()==content, target
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(content)
    records.append({'source':str(source),'copy':str(target),'sha256':hashlib.sha256(content).hexdigest()})
    for relative in re.findall(r"import '([^']+)'",content.decode('utf-8-sig')):
        if ':' not in relative:
            dependency=ROOT/'app/test'/relative
            if source.parent.name=='support': dependency=source.parent/relative
            copy(dependency,target.parent/relative)
groups={
 'latest':['docs/qa/E03/fix-review-20261014/e03-latest-journal-probes.dart'],
 'first':['docs/qa/E03/review-20261013/e03-main-recovery-probes.dart','docs/qa/E03/review-20261013/e03-main-create-failure-probe.dart'],
 'original':['docs/qa/e01-main-review-probes.dart','docs/qa/e02-review-probes.dart','docs/qa/E02/probes/a02-u1-compatible-probes.dart','docs/qa/e02-fix-review-probes.dart'],
 'adapted':['docs/qa/e01-main-review-probes.dart','docs/qa/e02-review-probes.dart','docs/qa/E04/adapted-u1-probes.dart','docs/qa/e02-fix-review-probes.dart']}
for group, files in groups.items():
    for source in files: copy(ROOT/source,SUITE/Path(source).name)
copy(ROOT/'.runtime/e04-baseline-20261014/files/app/lib/core/storage/app_database.dart',OUT/'baseline_v5_database.dart')
(OUT/'probe-copy-hashes.json').write_text(json.dumps(records,ensure_ascii=False,indent=2),encoding='utf-8')
(OUT/'probe-groups.json').write_text(json.dumps({g:[str(SUITE/Path(f).name) for f in fs] for g,fs in groups.items()},ensure_ascii=False,indent=2),encoding='utf-8')
print(f'已固定 {len(records)} 个探针与依赖副本')
