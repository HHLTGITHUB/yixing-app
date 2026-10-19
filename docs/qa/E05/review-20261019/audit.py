"""E05 主 Agent 独立审计，只写本轮证据目录"""
from pathlib import Path
import hashlib, json, subprocess, shutil, sys, difflib

ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
DELIVERY = ROOT / '.runtime/e05-20261017-043244/delivery'
ORIGINAL = ROOT / 'docs/qa/E05/20261017-043244'
STATUS = ['开发计划.md', 'conductor/tracks.md', 'docs/agent-handoff.md']

def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))

def save(name, value):
    (OUT / name).write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding='utf-8')

def workspace():
    names = set(subprocess.check_output(['git', 'ls-files', '--cached', '--others', '--exclude-standard', '-z'], cwd=ROOT).decode('utf-8').split('\0'))
    names.update(STATUS + ['技术架构路线图.md'])
    return [dict(path=n, sha256=digest(ROOT/n)) for n in sorted(names) if n and (ROOT/n).is_file() and not n.startswith('docs/qa/E05/review-20261019/')]

mode = sys.argv[1]
if mode == 'before':
    assert not (OUT / 'workspace-before.json').exists()
    save('workspace-before.json', workspace())
    (OUT / 'staged-before.patch').write_bytes(subprocess.check_output(['git', 'diff', '--cached', '--binary'], cwd=ROOT))
    (OUT / 'git-status-before.txt').write_bytes(subprocess.check_output(['git', 'status', '--short'], cwd=ROOT))
    for name in STATUS:
        dst = OUT / 'status-before' / name
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT/name, dst)

baseline = read(ROOT/'.runtime/e05-20261017-043244/baseline.json')
implementationChanged = []
implementationDiff = []
for row in baseline:
    name = row['path']
    path = ROOT/name
    if not path.is_file() or digest(path).lower() != row['hash'].lower():
        implementationChanged.append(name)
        if path.is_file() and path.suffix == '.dart':
            previous = ROOT/'.runtime/e05-20261017-043244/before'/name
            implementationDiff.extend(difflib.unified_diff(previous.read_text(encoding='utf-8').splitlines(True), path.read_text(encoding='utf-8').splitlines(True), fromfile='E05开工/'+name, tofile='当前/'+name))
allowed = set(read(ORIGINAL/'changed-existing.json'))
e05StagedUnchanged = subprocess.check_output(['git', 'diff', '--cached', '--binary'], cwd=ROOT) == (ROOT/'.runtime/e05-20261017-043244/staged.patch').read_bytes()
artifactChecks = [dict(path=row['path'], matches=digest(ROOT/row['path']) == row['sha256']) for row in read(ORIGINAL/'artifact-index.json')['artifacts']]
(OUT/'production.diff').write_text(''.join(implementationDiff), encoding='utf-8')

sources = []
for row in read(ORIGINAL / 'sources.json'):
    sources.append(dict(path=row['path'], fixed=digest(DELIVERY/'source'/row['path']) == row['sha256'], current=digest(ROOT/row['path']) == row['sha256']))
apks = []
for row in read(ORIGINAL / 'apks.json'):
    apks.append(dict(path=row['source'], sha256=row['sha256'], fixed=digest(Path(row['fixedPath'])) == row['sha256'], current=digest(ROOT/row['source']) == row['sha256']))
old = []
for name in ['prior-evidence.json', 'prior-apks.json', 'prior-fixed.json']:
    for row in read(ROOT/'.runtime/e05-20261017-043244'/name):
        old.append(dict(path=row['path'], matches=digest(ROOT/row['path']) == row['sha256']))
before = {r['path']: r['sha256'] for r in read(OUT/'workspace-before.json')}
current = {r['path']: r['sha256'] for r in workspace()}
changed = sorted(n for n in before if current.get(n) != before[n])
added = sorted(set(current)-set(before))
staged = subprocess.check_output(['git', 'diff', '--cached', '--binary'], cwd=ROOT) == (OUT/'staged-before.patch').read_bytes()
result = dict(sources=sources, apks=apks, old=old, changed=changed, added=added, stagedUnchanged=staged, implementationBaselineCount=len(baseline), implementationChanged=implementationChanged, implementationUnexpected=sorted(set(implementationChanged)-allowed), e05StagedUnchanged=e05StagedUnchanged, artifacts=artifactChecks)
save(f'audit-{mode}.json', result)
print(json.dumps(dict(sourceCount=len(sources), sourceMismatch=[r for r in sources if not r['current'] or not r['fixed']], apks=apks, oldCount=len(old), oldMismatch=[r for r in old if not r['matches']], changed=changed, added=added, stagedUnchanged=staged), ensure_ascii=False))
print(json.dumps(dict(baselineCount=len(baseline), implementationChanged=implementationChanged, implementationUnexpected=result['implementationUnexpected'], e05StagedUnchanged=e05StagedUnchanged, artifactCount=len(artifactChecks), artifactMismatch=[r for r in artifactChecks if not r['matches']]), ensure_ascii=False))
