"""仅操作 emulator-5554 的独立 E02 测试包，每次读取新的 UI 层级"""
import json
import re
import subprocess
import sys
import time
import uuid
import xml.etree.ElementTree as ET
from pathlib import Path

sys.stdout.reconfigure(encoding='utf-8')
adb = ['D:/yixing-tools/android-sdk/platform-tools/adb.exe', '-s', 'emulator-5554']
root = Path(__file__).resolve().parent
output = root / 'logs/android'
output.mkdir(parents=True, exist_ok=True)

def run(*args):
    return subprocess.run(adb + list(args), capture_output=True, check=True).stdout

def require_qa():
    state = run('shell', 'dumpsys', 'activity', 'activities').decode(errors='replace')
    resumed = [line for line in state.splitlines() if 'topResumedActivity=' in line]
    if not resumed or not all('com.yixing.app.e02qa/' in line for line in resumed):
        raise RuntimeError('前台不是独立测试包，停止 UI 操作：' + str(resumed))

action, *args = sys.argv[1:]
if action == 'tap':
    require_qa()
    run('shell', 'input', 'tap', args[0], args[1])
elif action == 'back':
    require_qa()
    run('shell', 'input', 'keyevent', '4')
elif action == 'capture':
    require_qa()
    name = args[0]
    assert re.fullmatch(r'[a-z0-9-]+', name)
    for attempt in range(4):
        remote = f'/sdcard/e02-fix-{uuid.uuid4().hex}.xml'
        dump = run('shell', 'uiautomator', 'dump', remote)
        if b'null root' in dump or b'ERROR' in dump:
            time.sleep(.5)
            continue
        try:
            data = run('exec-out', 'cat', remote)
            tree = ET.fromstring(data)
        except (ET.ParseError, subprocess.CalledProcessError):
            time.sleep(.5)
            continue
        if tree.findall('.//node'):
            break
    else:
        raise RuntimeError('未取得新的有效 UI 层级')
    packages = {node.get('package') for node in tree.findall('.//node') if node.get('content-desc') or node.get('text')}
    if packages != {'com.yixing.app.e02qa'}:
        raise RuntimeError('UI 层级不属于独立包：' + str(packages))
    (output / f'{name}.xml').write_bytes(data)
    (output / f'{name}.png').write_bytes(run('exec-out', 'screencap', '-p'))
    nodes = [{'text': node.get('text'), 'description': node.get('content-desc'), 'clickable': node.get('clickable'), 'bounds': node.get('bounds')} for node in tree.findall('.//node') if node.get('content-desc') or node.get('text')]
    print(json.dumps(nodes, ensure_ascii=False, indent=2))
elif action == 'database':
    name = args[0]
    assert re.fullmatch(r'[a-z0-9-]+', name)
    run('shell', 'am', 'force-stop', 'com.yixing.app.e02qa')
    destination = root.parents[3] / '.runtime/e02-fix-delivery-20261008' / f'{name}.db'
    destination.write_bytes(run('exec-out', 'run-as', 'com.yixing.app.e02qa', 'cat', 'databases/e02_qa.db'))
    print(str(destination))
elif action == 'start':
    run('shell', 'am', 'start', '-W', '-n', 'com.yixing.app.e02qa/com.yixing.app.MainActivity')
else:
    raise ValueError(action)
