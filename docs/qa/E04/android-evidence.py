"""只操作 com.yixing.app.e04qa，保存原始截图、XML 与可恢复测试包数据"""
from pathlib import Path
import hashlib
import json
import subprocess
import sys
import xml.etree.ElementTree as ET

sys.stdout.reconfigure(encoding='utf-8')
root = Path('D:/yixing-app')
output = root / 'docs/qa/E04/android'
output.mkdir(parents=True, exist_ok=True)
adb = 'D:/yixing-tools/android-sdk/platform-tools/adb.exe'
package = 'com.yixing.app.e04qa'

def run(*args):
    return subprocess.check_output([adb, '-s', 'emulator-5554', *args])

def capture(name):
    activity = run('shell', 'dumpsys', 'activity', 'activities').decode(errors='replace')
    resumed = [line for line in activity.splitlines() if 'mResumedActivity' in line or 'topResumedActivity' in line]
    if not any(package in line for line in resumed):
        raise RuntimeError('前台不是 E04 隔离包，不捕获其他应用画面')
    png = output / f'{name}.png'
    xml = output / f'{name}.xml'
    if png.exists() or xml.exists():
        raise RuntimeError('不覆盖已有设备证据')
    png.write_bytes(run('exec-out', 'screencap', '-p'))
    run('shell', 'uiautomator', 'dump', '/sdcard/e04-window.xml')
    xml.write_bytes(run('exec-out', 'cat', '/sdcard/e04-window.xml'))
    nodes = ET.fromstring(xml.read_bytes()).iter('node')
    for node in nodes:
        text = node.get('text') or node.get('content-desc')
        if text:
            print(text, node.get('bounds'))

def backup(name, data_only=False):
    folder = root / '.runtime' / name
    folder.mkdir(parents=True, exist_ok=False)
    installed = run('shell', 'pm', 'path', package).decode().strip().removeprefix('package:')
    if data_only:
        apk = root / '.runtime/e04-device-installed-20261014/installed.apk'
        installed_hash = run('shell', 'sha256sum', installed).decode().split()[0]
        if installed_hash != digest_apk(apk):
            raise RuntimeError('安装包已变化，不沿用原备份')
    else:
        apk = folder / 'installed.apk'
        run('pull', installed, str(apk))
    run('shell', 'am', 'force-stop', package)
    data = run('exec-out', 'run-as', package, 'tar', '-cf', '-', '.')
    (folder / 'app-data.tar').write_bytes(data)
    record = {'package': package, 'apk': str(apk), 'apkSha256': digest_apk(apk), 'tar': str(folder / 'app-data.tar'), 'tarSha256': hashlib.sha256(data).hexdigest()}
    (folder / 'backup.json').write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(record, ensure_ascii=False))

def digest_apk(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

if __name__ == '__main__':
    if sys.argv[1] == 'capture':
        capture(sys.argv[2])
    elif sys.argv[1] == 'backup':
        backup(sys.argv[2], '--data-only' in sys.argv)
