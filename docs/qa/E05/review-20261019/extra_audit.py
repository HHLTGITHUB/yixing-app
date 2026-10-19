"""独立核对隔离源码、APK 身份与本轮实际页面证据"""
from pathlib import Path
import hashlib, json, struct, subprocess

ROOT = Path('D:/yixing-app')
OUT = Path(__file__).resolve().parent
OLD = ROOT/'docs/qa/E05/20261017-043244'

def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def save(name, value):
    (OUT/name).write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding='utf-8')

isolated = []
for row in json.loads((OLD/'isolated-source-comparison.json').read_text(encoding='utf-8')):
    name = row['path']
    source = (ROOT/name).read_bytes()
    target = ROOT/'.runtime/e05-20261017-043244/androidqa'/name
    if name == 'app/android/app/build.gradle.kts':
        source = source.replace(b'applicationId = "com.yixing.app"', b'applicationId = "com.yixing.app.e05qa"')
    if name == 'app/android/app/src/main/AndroidManifest.xml':
        source = source.replace('android:label="忆行"'.encode(), 'android:label="忆行E05测试"'.encode())
    isolated.append(dict(path=name, matches=source == target.read_bytes()))

apks = []
for index, row in enumerate(json.loads((OLD/'apks.json').read_text(encoding='utf-8'))):
    args = ['D:/yixing-tools/android-sdk/build-tools/36.0.0/aapt.exe', 'dump', 'badging', row['fixedPath']]
    result = subprocess.run(args, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (OUT/f'apk-{index}.log').write_bytes(result.stdout)
    save(f'apk-{index}.command.json', dict(args=args, cwd=str(ROOT)))
    (OUT/f'apk-{index}.exit.txt').write_text(str(result.returncode), encoding='utf-8')
    package = next(line for line in result.stdout.decode('utf-8').splitlines() if line.startswith('package:'))
    apks.append(dict(path=row['fixedPath'], exit=result.returncode, package=package))

evidence = json.loads((OUT/'windows/evidence.json').read_text(encoding='utf-8'))
screenshots = []
for capture in evidence['captures']:
    path = OUT/'windows'/capture['file']
    data = path.read_bytes()
    screenshots.append(dict(file=capture['file'], sha256=digest(path), bytes=len(data), pixels=list(struct.unpack('>II', data[16:24]))))
save('screenshots.json', screenshots)
result = dict(isolated=isolated, apks=apks, captures=len(screenshots), checks=len(evidence['checks']), failedChecks=[r for r in evidence['checks'] if not r['matches']], flutterErrors=evidence['flutterErrors'])
save('extra-audit.json', result)
print(json.dumps(dict(isolatedCount=len(isolated), isolatedMismatch=[r for r in isolated if not r['matches']], apks=apks, captures=result['captures'], checks=result['checks'], failedChecks=result['failedChecks'], flutterErrors=result['flutterErrors']), ensure_ascii=False))
