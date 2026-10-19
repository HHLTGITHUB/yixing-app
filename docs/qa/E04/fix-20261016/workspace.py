"""保全完整 Git 工作区的文件身份，后端等范围外成果只核对不修改"""
from pathlib import Path
import hashlib
import json
import subprocess
import sys

sys.stdout.reconfigure(encoding='utf-8')
ROOT = Path('D:/yixing-app')
BASE = ROOT / '.runtime/e04-refresh-fix-20261016/baseline'

def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

if sys.argv[1] == 'save':
    names = subprocess.check_output(['git', 'ls-files', '--cached', '--others', '--exclude-standard', '-z'], cwd=ROOT).decode('utf-8').split('\0')
    records = []
    for name in sorted(set(names) - {''}):
        if name.startswith('docs/qa/E04/fix-20261016/'):
            continue
        path = ROOT / name
        records.append(dict(path=name, exists=path.is_file(), sha256=digest(path) if path.is_file() else None))
    target = BASE / 'workspace.json'
    if target.exists():
        raise RuntimeError('不覆盖已有工作区基线')
    target.write_text(json.dumps(records, ensure_ascii=False, indent=2), encoding='utf-8')
    (BASE / 'git-staged.patch').write_bytes(subprocess.check_output(['git', 'diff', '--cached', '--binary'], cwd=ROOT))
    print(f'已保存 {len(records)} 项工作区身份，包含现有后端未提交成果')
else:
    expected = {
        'app/lib/features/journeys/presentation/journey_cover.dart',
        'app/lib/features/media/presentation/photo_thumbnail.dart',
        'app/lib/features/media/data/thumbnail_cache.dart',
        'conductor/tracks.md', 'docs/agent-handoff.md',
    }
    changed = []
    for row in json.loads((BASE / 'workspace.json').read_text(encoding='utf-8')):
        path = ROOT / row['path']
        if path.is_file() != row['exists'] or (path.is_file() and digest(path) != row['sha256']):
            changed.append(row['path'])
    unexpected = sorted(set(changed) - expected)
    result = dict(changedFiles=changed, unexpectedChanges=unexpected, stagedUnchanged=subprocess.check_output(['git', 'diff', '--cached', '--binary'], cwd=ROOT) == (BASE / 'git-staged.patch').read_bytes())
    (Path(__file__).parent / 'workspace-audit.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
    if unexpected or not result['stagedUnchanged']:
        raise RuntimeError(f'范围外成果发生变化：{unexpected}')
    print('完整工作区范围外文件与暂存区保持，只有声明的生产及状态文档变化')
