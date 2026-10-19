"""保存 E04 开工前的完整相关工作区，不依赖旧 HEAD"""
from pathlib import Path
import hashlib
import json
import shutil
import subprocess
import sys

sys.stdout.reconfigure(encoding='utf-8')

root = Path('D:/yixing-app')
target = root / '.runtime/e04-baseline-20261014'
target.mkdir(parents=True, exist_ok=False)
paths = subprocess.check_output(['git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard'], cwd=root).decode().split('\0')
paths += ['开发计划.md', '技术架构路线图.md', '大纲.md']
manifest = []
for name in sorted(set(paths)):
    source = root / name
    if not source.is_file() or name.startswith('docs/qa/E04/'):
        continue
    data = source.read_bytes()
    copied = name.startswith(('app/', 'docs/', 'conductor/', 'scripts/', 'UI设计图/')) or name in ['AGENTS.md', 'README.md', '开发计划.md', '技术架构路线图.md', '大纲.md']
    if copied:
        destination = target / 'files' / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, destination)
    manifest.append(dict(path=name, size=len(data), sha256=hashlib.sha256(data).hexdigest(), copied=copied))
for args, name in [(['status', '--porcelain=v1', '-uall'], 'git-status.txt'), (['diff', '--binary'], 'workspace.diff'), (['rev-parse', 'HEAD'], 'head.txt')]:
    (target / name).write_bytes(subprocess.check_output(['git', *args], cwd=root))
artifacts = []
for source in (root / '.runtime').rglob('*.apk'):
    artifacts.append(dict(path=str(source.relative_to(root)), size=source.stat().st_size, sha256=hashlib.file_digest(source.open('rb'), 'sha256').hexdigest()))
source = root / 'app/build/app/outputs/flutter-apk/app-debug.apk'
if source.exists():
    shutil.copy2(source, target / 'baseline-app-debug.apk')
    artifacts.append(dict(path=str(source.relative_to(root)), size=source.stat().st_size, sha256=hashlib.file_digest(source.open('rb'), 'sha256').hexdigest()))
(target / 'files.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
(target / 'artifacts.json').write_text(json.dumps(artifacts, ensure_ascii=False, indent=2), encoding='utf-8')
print(f'已保存 {len(manifest)} 个文件基线，{len(artifacts)} 个 APK 哈希')
