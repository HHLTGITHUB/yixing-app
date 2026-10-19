"""固定修复后的产物并核对原源码、证据及历史 APK 的保全范围"""
from pathlib import Path
import json
import difflib
import shutil
import sys
sys.dont_write_bytecode = True
from run import ROOT, OUT, RUNTIME, digest, save

sys.stdout.reconfigure(encoding='utf-8')
DELIVERY = RUNTIME / 'delivery'


def apks():
    DELIVERY.mkdir(parents=True, exist_ok=False)
    records = []
    for source, name in [
        ('app/build/app/outputs/flutter-apk/app-debug.apk', 'yixing-e04-refresh-debug.apk'),
        ('.runtime/e04-refresh-fix-20261016/androidqa/app/build/app/outputs/flutter-apk/app-debug.apk', 'yixing-e04-refresh-qa-debug.apk'),
    ]:
        path = ROOT / source
        target = DELIVERY / name
        shutil.copy2(path, target)
        records.append(dict(source=source, fixedPath=str(target), bytes=target.stat().st_size, sha256=digest(target)))
    save(OUT / 'apks.json', records)
    print(json.dumps(records, ensure_ascii=False, indent=2))


def sources():
    destination = DELIVERY / 'source'
    destination.mkdir(parents=True, exist_ok=False)
    baseline = json.loads((RUNTIME / 'baseline/sources.json').read_text(encoding='utf-8'))
    paths = {row['path'] for row in baseline}
    paths.update(['app/test/e04_refresh_race_test.dart', 'app/test/support/e04_refresh_race_preview.dart', 'docs/qa/E04-refresh-fix-checks.md'])
    paths.update(path.relative_to(ROOT).as_posix() for path in OUT.iterdir() if path.suffix in {'.py', '.ps1', '.dart', '.md'})
    # 固定正式回归和截图依赖的自制素材，不加入字体或工具二进制
    for folder in ['docs/qa/E01/fixtures', 'docs/qa/E03/fixtures']:
        paths.update(path.relative_to(ROOT).as_posix() for path in (ROOT / folder).rglob('*') if path.is_file())
    records, isolated = [], []
    for name in sorted(paths):
        source, target = ROOT / name, destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
        records.append(dict(path=name, bytes=source.stat().st_size, sha256=digest(source)))
        if name.startswith('app/'):
            counterpart = RUNTIME / 'androidqa' / name
            if counterpart.is_file():
                isolated.append(dict(path=name, matches=digest(source) == digest(counterpart), expectedDifference=name in {'app/android/app/build.gradle.kts', 'app/android/app/src/main/AndroidManifest.xml'}))
    save(OUT / 'sources.json', records)
    save(DELIVERY / 'sources.json', records)
    save(OUT / 'isolated-source-comparison.json', isolated)
    if any(not row['matches'] and not row['expectedDifference'] for row in isolated):
        raise RuntimeError('隔离包包含未说明的源码差异')
    print(f'已固定 {len(records)} 项源码、测试及交接文件')


def audit():
    baseline_sources = json.loads((RUNTIME / 'baseline/sources.json').read_text(encoding='utf-8'))
    changed = []
    for row in baseline_sources:
        path = ROOT / row['path']
        if not path.is_file() or digest(path) != row['sha256']:
            changed.append(row['path'])
    old_errors = []
    for row in json.loads((RUNTIME / 'baseline/prior-evidence.json').read_text(encoding='utf-8')):
        path = ROOT / row['path']
        if not path.is_file() or digest(path) != row['sha256']:
            old_errors.append(row['path'])
    prior_fixed_errors, prior_fixed_count = [], 0
    prior_delivery = ROOT / '.runtime/e04-delivery-20261014'
    for manifest, folder in [('source-manifest.json', 'source'), ('source-manifest-initial-229.json', 'source-initial-229')]:
        for row in json.loads((prior_delivery / manifest).read_text(encoding='utf-8')):
            prior_fixed_count += 1
            path = prior_delivery / folder / row['path']
            if not path.is_file() or digest(path) != row['sha256']:
                prior_fixed_errors.append(str(path))
    for row in json.loads((ROOT / '.runtime/e04-fix-20261015/delivery/sources.json').read_text(encoding='utf-8')):
        prior_fixed_count += 1
        path = ROOT / '.runtime/e04-fix-20261015/delivery/source' / row['path']
        if not path.is_file() or digest(path) != row['sha256']:
            prior_fixed_errors.append(str(path))
    old_apks = []
    prior_apks = json.loads((RUNTIME / 'baseline/prior-apks.json').read_text(encoding='utf-8'))
    before_apk = next(row for row in prior_apks if row['path'] == 'app/build/app/outputs/flutter-apk/app-debug.apk')
    backup_matches = digest(RUNTIME / 'baseline/working-app-debug.before.apk') == before_apk['sha256']
    for row in prior_apks:
        path = ROOT / row['path']
        old_apks.append(dict(path=row['path'], matches=path.is_file() and digest(path) == row['sha256'], expectedWorkingChange=row['path'] == 'app/build/app/outputs/flutter-apk/app-debug.apk'))
    errors = []
    for row in json.loads((OUT / 'sources.json').read_text(encoding='utf-8')):
        if digest(ROOT / row['path']) != row['sha256'] or digest(DELIVERY / 'source' / row['path']) != row['sha256']:
            errors.append(row['path'])
    new_apks = []
    for row in json.loads((OUT / 'apks.json').read_text(encoding='utf-8')):
        new_apks.append(dict(path=row['fixedPath'], matches=digest(ROOT / row['source']) == digest(Path(row['fixedPath'])) == row['sha256'], bytes=row['bytes']))
    shots = []
    for path in sorted((OUT / 'windows').glob('*.png')):
        data = path.read_bytes()
        shots.append(dict(path=path.relative_to(ROOT).as_posix(), width=int.from_bytes(data[16:20], 'big'), height=int.from_bytes(data[20:24], 'big'), bytes=len(data), sha256=digest(path)))
    save(OUT / 'screenshots.json', shots)
    existing = {row['path'] for row in baseline_sources}
    new_dart = sorted(path.relative_to(ROOT).as_posix() for folder in ['app/lib', 'app/test'] for path in (ROOT / folder).rglob('*.dart') if path.relative_to(ROOT).as_posix() not in existing)
    save(OUT / 'audit.json', dict(changedBaselineFiles=changed, newDartFiles=new_dart, workingApkBackupMatches=backup_matches, priorEvidenceErrors=old_errors, priorFixedSourceRecords=prior_fixed_count, priorFixedSourceErrors=prior_fixed_errors, priorApks=old_apks, sourceErrors=errors, newApks=new_apks, screenshots=len(shots)))
    if old_errors or prior_fixed_errors or errors or not backup_matches or any(not row['matches'] and not row['expectedWorkingChange'] for row in old_apks) or any(not row['matches'] for row in new_apks):
        raise RuntimeError('保全或当前固定产物核对失败')
    if new_dart != ['app/test/e04_refresh_race_test.dart', 'app/test/support/e04_refresh_race_preview.dart']:
        raise RuntimeError(f'新增 Dart 文件范围与声明不符：{new_dart}')
    expected = {'app/lib/features/journeys/presentation/journey_cover.dart', 'app/lib/features/media/data/thumbnail_cache.dart', 'app/lib/features/media/presentation/photo_thumbnail.dart', '开发计划.md', 'conductor/tracks.md', 'docs/agent-handoff.md'}
    if set(changed) != expected:
        raise RuntimeError(f'基线变化范围与声明不符：{changed}')
    changes = []
    for source_name in ['app/lib/features/journeys/presentation/journey_cover.dart', 'app/lib/features/media/presentation/photo_thumbnail.dart', 'app/lib/features/media/data/thumbnail_cache.dart']:
        changes.extend(difflib.unified_diff(
            (RUNTIME / 'baseline/source' / source_name).read_text(encoding='utf-8').splitlines(keepends=True),
            (ROOT / source_name).read_text(encoding='utf-8').splitlines(keepends=True),
            fromfile='修复前/' + source_name, tofile='修复后/' + source_name,
        ))
    (OUT / 'production-change.diff').write_text(''.join(changes), encoding='utf-8')
    print(f'基线仅 {len(changed)} 项声明变化，原证据与历史 APK 保全，固定源码与双 APK 一致，截图 {len(shots)} 张')
    index = [dict(path=p.relative_to(ROOT).as_posix(), bytes=p.stat().st_size, sha256=digest(p)) for p in sorted(OUT.rglob('*')) if p.is_file() and p.name != 'artifact-index.json' and '__pycache__' not in p.parts]
    save(OUT / 'artifact-index.json', index)


{'apks': apks, 'sources': sources, 'audit': audit}[sys.argv[1]]()
