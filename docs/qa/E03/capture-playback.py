"""在已加载的横屏视频页记录进度推进、暂停保持、后台与返回的动态证据"""
import importlib.util
import json
import pathlib
import time
import sys

path=pathlib.Path(__file__).with_name('android-evidence.py')
spec=importlib.util.spec_from_file_location('e03_android',path)
module=importlib.util.module_from_spec(spec)
# 使用函数定义部分，避免执行交互命令分支
namespace={"__file__":str(path)}
exec(path.read_text(encoding='utf-8').split('if sys.argv[1]')[0],namespace)
call=namespace['call']; tree=namespace['tree']; root=namespace['root']
results=[]
prefix=sys.argv[1] if len(sys.argv)>1 else ''
def snapshot(name):
    name=prefix+name
    data,doc=tree()
    (root/(name+'.xml')).write_bytes(data)
    (root/(name+'.png')).write_bytes(call('exec-out','screencap','-p'))
    labels=[n.get('content-desc') or n.get('text') for n in doc.iter('node') if n.get('content-desc') or n.get('text')]
    results.append({'scene':name,'labels':labels,'observedAtHostUnix':time.time()})
def tap_label(label):
    _,doc=tree()
    node=next(n for n in doc.iter('node') if label in (n.get('content-desc'),n.get('text')))
    import re
    x1,y1,x2,y2=map(int,re.findall(r'\d+',node.get('bounds')))
    call('shell','input','tap',str((x1+x2)//2),str((y1+y2)//2))
snapshot('20-player-before-play')
_,doc=tree()
node=next(n for n in doc.iter('node') if (n.get('content-desc') or n.get('text')) in ('播放','重播'))
import re
x1,y1,x2,y2=map(int,re.findall(r'\d+',node.get('bounds')))
def tap_control(): call('shell','input','tap',str((x1+x2)//2),str((y1+y2)//2))
def moving_snapshot(name):
    name=prefix+name
    # 动态语义树等待空闲可能超过片长，播放中直接截屏保存实际位置
    (root/(name+'.png')).write_bytes(call('exec-out','screencap','-p'))
    results.append({'scene':name,'observedAtHostUnix':time.time(),'evidence':'原生实际截图中的播放位置与画面'})
tap_control()
time.sleep(1)
moving_snapshot('21-player-position-first')
time.sleep(1)
moving_snapshot('22-player-position-second')
tap_control()
snapshot('23-player-paused')
time.sleep(2)
snapshot('24-player-pause-holds')
tap_control()
time.sleep(0.3)
call('shell','am','start','-W','-a','android.settings.SETTINGS')
time.sleep(0.5)
snapshot('25-app-background')
call('shell','am','start','-n','com.yixing.app.e03qa/com.yixing.app.MainActivity')
time.sleep(3)
snapshot('26-player-resumed-paused')
call('shell','input','keyevent','4')
time.sleep(0.5)
snapshot('27-detail-return')
(root/(prefix+'playback-dynamic.json')).write_text(json.dumps(results,ensure_ascii=False,indent=2),encoding='utf-8')
pid=call('shell','pidof','com.yixing.app.e03qa').decode().strip()
(root/(prefix+'playback-native.log')).write_bytes(call('logcat','-d','--pid='+pid,'-s','ExoPlayerImpl','MediaCodec','flutter'))
print(json.dumps(results,ensure_ascii=False,indent=2))
