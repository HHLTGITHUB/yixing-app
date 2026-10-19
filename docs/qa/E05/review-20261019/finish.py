"""保存复审最终证据索引，并核对报告链接与收尾工作区"""
from pathlib import Path
import difflib, hashlib, json, re, subprocess

ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
STATUS = ['开发计划.md', 'conductor/tracks.md', 'docs/agent-handoff.md']

def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def save(name, value):
    (OUT/name).write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding='utf-8')

changes = []
for name in STATUS:
    before = (OUT/'status-before'/name).read_bytes().decode('utf-8')
    after = (ROOT/name).read_bytes().decode('utf-8')
    changes.extend(difflib.unified_diff(before.splitlines(True), after.splitlines(True), fromfile='复审前/'+name, tofile='复审后/'+name))
(OUT/'status-update.diff').write_bytes(''.join(changes).encode('utf-8'))

missing = []
for target in re.findall(r'\]\(([^)]+)\)', (OUT/'report.md').read_text(encoding='utf-8')):
    # 索引由本脚本在最后生成，其他报告链接必须事先存在
    if target == './artifact-index.json':
        continue
    if not target.startswith(('http:', 'https:', '#')) and not (OUT/target.split('#')[0]).exists():
        missing.append(target)
assert not missing, missing

before = json.loads((OUT/'workspace-before.json').read_text(encoding='utf-8'))
current = [dict(path=row['path'], sha256=digest(ROOT/row['path'])) for row in before]
changed = [a['path'] for a, b in zip(before, current) if a['sha256'] != b['sha256']]
assert set(changed) == set(STATUS), changed
assert subprocess.check_output(['git', 'diff', '--cached', '--binary'], cwd=ROOT) == (OUT/'staged-before.patch').read_bytes()
save('workspace-after.json', current)
save('validation-summary.json', dict(
    date='2026-10-19', status='E05 Windows 本地功能范围独立复审通过',
    exits={p.name: int(p.read_text()) for p in sorted(OUT.glob('*.exit.txt'))},
    changed=changed, missingReportLinks=missing, stagedUnchanged=True,
))
artifacts = [dict(path=p.relative_to(ROOT).as_posix(), bytes=p.stat().st_size, sha256=digest(p)) for p in sorted(OUT.rglob('*')) if p.is_file() and p.name != 'artifact-index.json']
save('artifact-index.json', dict(date='2026-10-19', status='E05 Windows 本地功能范围独立复审通过', artifacts=artifacts))
assert (OUT/'artifact-index.json').is_file()
print(json.dumps(dict(artifacts=len(artifacts), workspace=len(current), changed=changed, missingReportLinks=missing, stagedUnchanged=True), ensure_ascii=False))
