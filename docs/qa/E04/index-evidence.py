"""审查交付入口与相对链接，索引全部 E04 证据，不改写原日志或图片"""
from pathlib import Path
import hashlib
import json
import re
import sys

sys.stdout.reconfigure(encoding='utf-8')
root = Path('D:/yixing-app')
qa = root / 'docs/qa/E04'
report = root / 'docs/qa/E04-checks.md'
missing = []
for target in re.findall(r'\[[^\]]*\]\(([^)]+)\)', report.read_text(encoding='utf-8')):
    if '://' in target or target.startswith('#'):
        continue
    relative = target.split('#')[0]
    if not (report.parent / relative).resolve().exists():
        missing.append(target)
records = []
for source in sorted(qa.rglob('*')):
    if not source.is_file() or source.name in {'artifact-index.json', 'evidence-index.log', 'evidence-index.exit.txt'}:
        continue
    records.append(dict(path=source.relative_to(root).as_posix(), bytes=source.stat().st_size, sha256=hashlib.sha256(source.read_bytes()).hexdigest()))
evidence = json.loads((qa / 'windows-v7-evidence/evidence.json').read_text(encoding='utf-8'))
assert len(evidence['captures']) == 52 and not evidence['flutterErrors']
assert all(entry['matches'] for entry in evidence['returns'])
assert len(list((qa / 'windows-v7-evidence').glob('*.png'))) == 52
result = dict(missingReportLinks=missing, finalWindowsCaptures=52, finalWindowsReturns=evidence['returns'], androidValidScreenshots=0, records=records)
(qa / 'artifact-index.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
if missing:
    raise RuntimeError(f'交付报告链接缺失：{missing}')
print(f'已索引 {len(records)} 个证据文件，报告链接完整，最终 Windows 52 张，Android 无有效页面图')
