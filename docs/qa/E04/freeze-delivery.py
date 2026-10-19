"""固定 E04 的 APK、完整客户端源码和交接证据，并审计旧成果未被覆盖"""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
import subprocess
import sys

sys.stdout.reconfigure(encoding='utf-8')
root = Path('D:/yixing-app')
delivery = root / '.runtime/e04-delivery-20261014'
qa = root / 'docs/qa/E04'

def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def save(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding='utf-8')

def freeze_apks():
    delivery.mkdir(parents=True, exist_ok=False)
    records = []
    for source, name, kind in [
        ('app/build/app/outputs/flutter-apk/app-debug.apk', 'yixing-e04-debug.apk', '正式 Android debug'),
        ('.runtime/e04-androidqa/app/build/app/outputs/flutter-apk/app-debug.apk', 'yixing-e04-qa-debug.apk', 'E04 隔离 Android debug'),
    ]:
        target = delivery / name
        shutil.copy2(root / source, target)
        records.append(dict(kind=kind, source=source, fixedPath=str(target), bytes=target.stat().st_size, sha256=digest(target)))
    save(qa / 'delivery-apks.json', records)
    print(json.dumps(records, ensure_ascii=False, indent=2))

def freeze_sources():
    if (delivery / 'source').exists():
        raise RuntimeError('不覆盖已有固定源码')
    roots = ['app/lib', 'app/test', 'app/android', 'app/ios', 'app/assets', 'scripts']
    paths = set()
    excluded = {'build', '.gradle', '.kotlin', 'ephemeral', 'Pods', '.symlinks', 'xcuserdata'}
    for folder in roots:
        for source in (root / folder).rglob('*'):
            if not source.is_file() or excluded.intersection(source.parts):
                continue
            if source.name in {'local.properties', 'key.properties'} or source.suffix in {'.jks', '.keystore', '.p12', '.p8', '.mobileprovision', '.pem', '.key'}:
                continue
            paths.add(source.relative_to(root).as_posix())
    paths.update(['app/pubspec.yaml', 'app/pubspec.lock', 'app/analysis_options.yaml', 'AGENTS.md', 'README.md', '开发计划.md', '技术架构路线图.md', '大纲.md', 'conductor/tracks.md', 'conductor/tech-stack.md', 'docs/contracts/app-api-v1.md', 'docs/open-source.md', 'docs/agent-handoff.md', 'docs/qa/E04-checks.md'])
    paths.update(p.relative_to(root).as_posix() for p in qa.iterdir() if p.suffix in {'.py', '.ps1', '.dart', '.md'})
    # 保留正式回归引用的自制素材与来源说明，工具二进制不进入源码快照
    for folder in ['docs/qa/E01/fixtures', 'docs/qa/E03/fixtures']:
        paths.update(p.relative_to(root).as_posix() for p in (root / folder).rglob('*') if p.is_file())
    records = []
    comparison = []
    for name in sorted(paths):
        source = root / name
        destination = delivery / 'source' / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, destination)
        records.append(dict(path=name, bytes=source.stat().st_size, sha256=digest(source)))
        if name.startswith('app/') and source.suffix != '.md':
            isolated = root / '.runtime/e04-androidqa' / name
            if isolated.is_file():
                comparison.append(dict(path=name, expectedIsolationDifference=name in {'app/android/app/build.gradle.kts', 'app/android/app/src/main/AndroidManifest.xml'}, matches=digest(source) == digest(isolated)))
    save(qa / 'delivery-source-manifest.json', records)
    save(delivery / 'source-manifest.json', records)
    save(qa / 'apk-source-match.json', comparison)
    if any(not row['matches'] and not row['expectedIsolationDifference'] for row in comparison):
        raise RuntimeError('隔离源码存在未说明差异')
    print(f'已固定 {len(records)} 个源码与交接文件')

def audit():
    baseline = root / '.runtime/e04-baseline-20261014'
    changes = []
    for entry in json.loads((baseline / 'files.json').read_text(encoding='utf-8')):
        path = root / entry['path']
        if not path.is_file() or digest(path) != entry['sha256']:
            changes.append(entry['path'])
    artifacts = []
    for entry in json.loads((baseline / 'artifacts.json').read_text(encoding='utf-8')):
        path = root / entry['path']
        artifacts.append(dict(path=entry['path'], matches=path.is_file() and digest(path) == entry['sha256'], expectedWorkingApkChange=entry['path'].replace('\\', '/') == 'app/build/app/outputs/flutter-apk/app-debug.apk'))
    for artifact in artifacts:
        if not artifact['matches'] and not artifact['expectedWorkingApkChange']:
            raise RuntimeError(f"历史 APK 被改变：{artifact['path']}")
    new_apks = []
    for entry in json.loads((qa / 'delivery-apks.json').read_text(encoding='utf-8')):
        source, fixed_apk = root / entry['source'], Path(entry['fixedPath'])
        new_apks.append(dict(kind=entry['kind'], sourceMatches=digest(source) == entry['sha256'], fixedMatches=digest(fixed_apk) == entry['sha256'], sizeMatches=source.stat().st_size == fixed_apk.stat().st_size == entry['bytes']))
    if any(not all(row[key] for key in ['sourceMatches', 'fixedMatches', 'sizeMatches']) for row in new_apks):
        raise RuntimeError('E04 当前/固定 APK 核对失败')
    fixed = json.loads((delivery / 'source-manifest.json').read_text(encoding='utf-8'))
    source_errors = [entry['path'] for entry in fixed if digest(root / entry['path']) != entry['sha256'] or digest(delivery / 'source' / entry['path']) != entry['sha256']]
    screenshots = []
    for directory in ['windows-v7-evidence', 'android']:
        for path in sorted((qa / directory).glob('*.png')):
            # PNG IHDR 的原始宽高，不依赖重新编码图片
            data = path.read_bytes()
            screenshots.append(dict(path=path.relative_to(root).as_posix(), bytes=len(data), width=int.from_bytes(data[16:20], 'big'), height=int.from_bytes(data[20:24], 'big'), sha256=hashlib.sha256(data).hexdigest()))
    save(qa / 'screenshot-manifest.json', screenshots)
    baseline_names = {entry['path'] for entry in json.loads((baseline / 'files.json').read_text(encoding='utf-8'))}
    save(qa / 'scope-audit.json', dict(changedBaselineFiles=changes, newFixedFiles=[entry['path'] for entry in fixed if entry['path'] not in baseline_names], sourceErrors=source_errors, oldApks=artifacts, newApks=new_apks, branch=subprocess.check_output(['git', 'branch', '--show-current'], cwd=root).decode().strip(), head=subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root).decode().strip(), baselineManifestFiles=len(baseline_names), fixedSources=len(fixed), screenshots=len(screenshots)))
    if source_errors:
        raise RuntimeError('固定源码核对失败')
    print(f'当前/固定源码 {len(fixed)} 项一致，旧 APK 保留，截图 {len(screenshots)} 张')

parser = argparse.ArgumentParser()
parser.add_argument('action', choices=['apks', 'sources', 'audit'])
action = parser.parse_args().action
{'apks': freeze_apks, 'sources': freeze_sources, 'audit': audit}[action]()
