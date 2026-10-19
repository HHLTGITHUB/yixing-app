"""使用本轮已核对的按钮坐标快速采样 8 秒自制视频，避开语义树导出的额外延迟"""
import hashlib
import json
from pathlib import Path
import subprocess
import time

out = Path(__file__).resolve().parent
adb = r'D:\yixing-tools\android-sdk\platform-tools\adb.exe'
started = time.monotonic()
events = []


def call(*args):
    return subprocess.check_output([adb, '-s', 'emulator-5554', *args], timeout=45)


def capture(name):
    begin = time.monotonic() - started
    data = call('exec-out', 'screencap', '-p')
    (out / 'android' / f'{name}.png').write_bytes(data)
    events.append({'name': name, 'captureStartedSeconds': begin,
                   'captureCompletedSeconds': time.monotonic() - started,
                   'sha256': hashlib.sha256(data).hexdigest().upper()})


# 当前重播按钮范围来自 11-foreground-ready.xml，设备为 1080×2400 竖屏
call('shell', 'input', 'tap', '540', '1100')
capture('12-playing-fast-a')
time.sleep(1.5)
capture('13-playing-fast-b')
call('shell', 'input', 'tap', '540', '1100')
capture('14-paused-fast-a')
time.sleep(2)
capture('15-paused-fast-b')
(out / 'play-smoke.json').write_text(json.dumps(events, indent=2), encoding='utf-8')
print(json.dumps(events, indent=2))
