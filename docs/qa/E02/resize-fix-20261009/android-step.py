"""只操作 emulator-5554 的 E02 独立包，保存新的 UI 层级和未编辑截图"""
import json,re,subprocess,sys,time,uuid,xml.etree.ElementTree as ET
from pathlib import Path
sys.stdout.reconfigure(encoding='utf-8')
root=Path(__file__).resolve().parent
output=root/'logs/android'
adb=['D:/yixing-tools/android-sdk/platform-tools/adb.exe','-s','emulator-5554']
package='com.yixing.app.e02qa'
def run(*args):
    return subprocess.run(adb+list(args),capture_output=True,check=True,timeout=40).stdout
def require_qa():
    state=run('shell','dumpsys','activity','activities').decode(errors='replace')
    resumed=[line for line in state.splitlines() if 'topResumedActivity=' in line]
    if not resumed or not all(package+'/' in line for line in resumed):
        raise RuntimeError('前台不是独立测试包：'+str(resumed))
action,*args=sys.argv[1:]
if action=='start':
    print(run('shell','am','start','-W','-n',package+'/com.yixing.app.MainActivity').decode())
elif action=='tap':
    require_qa();run('shell','input','tap',args[0],args[1])
elif action=='swipe':
    require_qa();run('shell','input','swipe',*args)
elif action=='back':
    require_qa();run('shell','input','keyevent','4')
elif action=='rotate':
    require_qa()
    run('shell','settings','put','system','accelerometer_rotation','0')
    run('shell','settings','put','system','user_rotation',args[0])
elif action=='capture':
    require_qa();name=args[0]
    assert re.fullmatch(r'[a-z0-9-]+',name)
    for attempt in range(4):
        remote=f'/sdcard/e02-resize-{uuid.uuid4().hex}.xml'
        dump=run('shell','uiautomator','dump',remote)
        if b'null root' in dump or b'ERROR' in dump:
            time.sleep(.5);continue
        try:
            data=run('exec-out','cat',remote);tree=ET.fromstring(data)
        except (ET.ParseError,subprocess.CalledProcessError):
            time.sleep(.5);continue
        if tree.findall('.//node'):break
    else:raise RuntimeError('未读取到有效的新 UI 层级')
    nodes=[n for n in tree.findall('.//node') if n.get('content-desc') or n.get('text')]
    if {n.get('package') for n in nodes}!={package}:raise RuntimeError('层级包名不匹配')
    (output/(name+'.xml')).write_bytes(data)
    (output/(name+'.png')).write_bytes(run('exec-out','screencap','-p'))
    print(json.dumps([{'text':n.get('text'),'desc':n.get('content-desc'),'bounds':n.get('bounds'),'clickable':n.get('clickable')} for n in nodes],ensure_ascii=False,indent=2))
elif action=='database':
    name=args[0];assert re.fullmatch(r'[a-z0-9-]+',name)
    run('shell','am','force-stop',package)
    destination=root.parents[3]/'.runtime/e02-resize-delivery-20261009'/(name+'.db')
    destination.write_bytes(run('exec-out','run-as',package,'cat','databases/e02_qa.db'))
    print(str(destination))
elif action=='restore':
    before=json.loads((root.parent/'logs/resize-fix-20261009/android-before.json').read_text(encoding='utf8'))
    for key in ['user_rotation','accelerometer_rotation']:
        run('shell','settings','put','system',key,before[key])
    run('shell','am','force-stop',package)
else:raise ValueError(action)
