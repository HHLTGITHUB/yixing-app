"""只操作 com.yixing.app.e03qa 隔离包，保存实际屏幕和可复核语义树"""
import json
import pathlib
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

sys.stdout.reconfigure(encoding='utf-8')
adb = r'D:\yixing-tools\android-sdk\platform-tools\adb.exe'
root = pathlib.Path(__file__).resolve().parent / 'android'
root.mkdir(exist_ok=True)
def call(*args):
    return subprocess.check_output([adb, *args])
def tree():
    call('shell','uiautomator','dump','/sdcard/e03-window.xml')
    data=call('exec-out','cat','/sdcard/e03-window.xml')
    return data, ET.fromstring(data)
if sys.argv[1] == 'snapshot':
    name=sys.argv[2]
    data,doc=tree()
    (root / (name+'.xml')).write_bytes(data)
    (root / (name+'.png')).write_bytes(call('exec-out','screencap','-p'))
    print(json.dumps([{'text':n.get('text'),'description':n.get('content-desc'),'bounds':n.get('bounds')} for n in doc.iter('node') if n.get('text') or n.get('content-desc')],ensure_ascii=False,indent=2))
elif sys.argv[1]=='tap':
    _,doc=tree()
    label=sys.argv[2]
    candidates=[n for n in doc.iter('node') if label in [n.get('text'),n.get('content-desc')]]
    if not candidates: raise RuntimeError('当前页面未找到 '+label)
    node=candidates[int(sys.argv[3]) if len(sys.argv)>3 else 0]
    x1,y1,x2,y2=map(int,re.findall(r'\d+',node.get('bounds')))
    call('shell','input','tap',str((x1+x2)//2),str((y1+y2)//2))
elif sys.argv[1]=='swipe':
    call('shell','input','swipe',*sys.argv[2:])
elif sys.argv[1]=='back': call('shell','input','keyevent','4')
