"""E04 进行中任务刷新修复的独立日志，不覆盖原交付或复审证据"""
from pathlib import Path
import hashlib
import json
import shutil
import subprocess
import sys

sys.stdout.reconfigure(encoding='utf-8')
ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
RUNTIME = ROOT / '.runtime/e04-refresh-fix-20261016'
REVIEW = OUT.parent / 'review-20261015'


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def save(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding='utf-8')


def baseline():
    target = RUNTIME / 'baseline'
    target.mkdir(parents=True, exist_ok=False)
    paths = set()
    for folder in ['app/lib', 'app/test', 'app/android', 'app/ios', 'app/assets', 'scripts']:
        for path in (ROOT / folder).rglob('*'):
            if not path.is_file() or {'build', '.gradle', '.kotlin', 'ephemeral', 'Pods', '.symlinks', 'xcuserdata'}.intersection(path.parts):
                continue
            if path.name in {'local.properties', 'key.properties'} or path.suffix in {'.jks', '.keystore', '.p12', '.p8', '.pem', '.key', '.mobileprovision'}:
                continue
            paths.add(path.relative_to(ROOT).as_posix())
    paths.update(['app/pubspec.yaml', 'app/pubspec.lock', 'app/analysis_options.yaml', 'AGENTS.md', 'README.md', '开发计划.md', '技术架构路线图.md', '大纲.md', 'conductor/tracks.md', 'conductor/tech-stack.md', 'docs/agent-handoff.md', 'docs/contracts/app-api-v1.md', 'docs/open-source.md', 'docs/qa/E04-checks.md', 'docs/qa/E04-fix-checks.md', 'docs/qa/Android-startup-20261015-checks.md'])
    records = []
    for name in sorted(paths):
        source, dest = ROOT / name, target / 'source' / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, dest)
        records.append(dict(path=name, bytes=source.stat().st_size, sha256=digest(source)))
    save(target / 'sources.json', records)
    evidence = []
    for path in sorted((ROOT / 'docs/qa/E04').rglob('*')):
        if path.is_file() and OUT not in path.parents:
            evidence.append(dict(path=path.relative_to(ROOT).as_posix(), bytes=path.stat().st_size, sha256=digest(path)))
    save(target / 'prior-evidence.json', evidence)
    apk_paths = {ROOT / 'app/build/app/outputs/flutter-apk/app-debug.apk'}
    apk_paths.update((ROOT / '.runtime').glob('**/*.apk'))
    apks = []
    for path in sorted(apk_paths):
        if RUNTIME in path.parents or not path.is_file():
            continue
        apks.append(dict(path=path.relative_to(ROOT).as_posix(), bytes=path.stat().st_size, sha256=digest(path)))
    save(target / 'prior-apks.json', apks)
    shutil.copy2(ROOT / 'app/build/app/outputs/flutter-apk/app-debug.apk', target / 'working-app-debug.before.apk')
    for args, name in [(['git', 'status', '--porcelain=v1'], 'git-status.txt'), (['git', 'diff', '--binary'], 'git-diff.patch'), (['git', 'rev-parse', 'HEAD'], 'head.txt')]:
        (target / name).write_bytes(subprocess.check_output(args, cwd=ROOT))
    print(f'保全源码 {len(records)} 项、原 E04 证据 {len(evidence)} 项、历史及工作 APK {len(apks)} 项', flush=True)


def run(name, command, cwd):
    path = OUT / f'{name}.log'
    if path.exists():
        raise RuntimeError(f'不覆盖已有日志：{path}')
    save(OUT / f'{name}.command.json', dict(cwd=str(cwd), command=command))
    with path.open('wb') as log:
        result = subprocess.run(command, cwd=cwd, stdout=log, stderr=subprocess.STDOUT)
    (OUT / f'{name}.exit.txt').write_text(str(result.returncode), encoding='utf-8')
    print(f'{name} 退出码 {result.returncode}', flush=True)
    print('\n'.join(path.read_text(encoding='utf-8', errors='replace').splitlines()[-12:]), flush=True)


if __name__ == '__main__':
    action = sys.argv[1]
    if action == 'baseline':
        baseline()
    elif action == 'check':
        run(sys.argv[2], ['pwsh', '-NoProfile', '-File', str(ROOT / 'scripts/app.ps1'), '-Action', 'check'], ROOT)
    elif action == 'visual':
        run(sys.argv[2], ['D:/yixing-tools/flutter/bin/flutter.bat', '--no-version-check', 'run', '-d', 'flutter-tester', '-t', 'test/support/e04_refresh_race_preview.dart', f'--dart-define=E04_REFRESH_CAPTURE_DIR={OUT.as_posix()}/windows'], ROOT / 'app')
    elif action == 'apk':
        run(sys.argv[2], ['pwsh', '-NoProfile', '-File', str(ROOT / 'scripts/app.ps1'), '-Action', 'apk'], ROOT)
    elif action == 'qa-apk':
        run(sys.argv[2], ['pwsh', '-NoProfile', '-File', str(OUT / 'build-android-qa.ps1')], ROOT)
    elif action == 'devices':
        run(sys.argv[2], ['D:/yixing-tools/android-sdk/platform-tools/adb.exe', 'devices', '-l'], ROOT)
    elif action == 'diff':
        run(sys.argv[2], ['git', 'diff', '--check'], ROOT)
    elif action == 'probes':
        for group in ['cover', 'race', 'latest', 'first', 'original', 'adapted', 'independent']:
            result = subprocess.run([sys.executable, '-X', 'utf8', str(Path(__file__)), group, group], cwd=ROOT)
            if result.returncode != 0:
                raise RuntimeError(f'探针运行脚本异常：{group}')
    else:
        groups = json.loads((REVIEW / 'probe-groups.json').read_text(encoding='utf-8'))
        groups['independent'] = [str(REVIEW / 'independent_test.dart')]
        groups['cover'] = [str(REVIEW / 'cover_return_test.dart')]
        groups['new'] = ['test/e04_refresh_race_test.dart']
        groups['race'] = [str(OUT.parent / 'fix-review-20261016/page_both_test.dart')]
        groups['targeted'] = ['test/e04_refresh_race_test.dart', 'test/e04_cover_refresh_test.dart', 'test/e04_history_page_test.dart', 'test/e04_history_repository_test.dart', 'test/e02_rotation_test.dart', 'test/e02_fix_test.dart']
        run(sys.argv[2], ['D:/yixing-tools/flutter/bin/flutter.bat', '--no-version-check', 'test', '--concurrency=1', '--reporter', 'expanded', *groups[action]], ROOT / 'app')
