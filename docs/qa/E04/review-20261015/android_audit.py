"""离线独立核对启动日志、已提取 APK 与数据归档"""
from pathlib import Path
import hashlib,json,tarfile,zipfile,re,subprocess,sys
sys.stdout.reconfigure(encoding='utf-8')
ROOT=Path('D:/yixing-app')
OUT=ROOT/'docs/qa/E04/review-20261015'
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
fixed=ROOT/'.runtime/e04-delivery-20261014/yixing-e04-qa-debug.apk'
installed=ROOT/'.runtime/e04-device-installed-20261014/installed.apk'
archives=[]
for name in ['e04-device-installed-20261014','e04-device-after-20261014']:
    p=ROOT/'.runtime'/name/'app-data.tar'
    with tarfile.open(p) as f:members=[{'name':m.name,'bytes':m.size} for m in f.getmembers()]
    archives.append({'path':str(p),'sha256':sha(p),'bytes':p.stat().st_size,'members':members})
log=(ROOT/'docs/qa/E04/android/final-exit-info.log').read_text(encoding='utf-8-sig')
library=[]
with zipfile.ZipFile(fixed) as z:
    for n in z.namelist():
        if n.startswith('lib/') and n.endswith('.so'):
            library.append({'name':n,'bytes':z.getinfo(n).file_size,'sha256':hashlib.sha256(z.read(n)).hexdigest()})
    bad=z.testzip()
tools=sorted(Path('D:/yixing-tools/android-sdk/build-tools').glob('*/aapt.exe'))
if tools:
    p=subprocess.run([str(tools[-1]),'dump','badging',str(fixed)],capture_output=True)
    (OUT/'apk-badging.log').write_bytes(p.stdout+p.stderr)
    badging_exit=p.returncode
else:badging_exit=None
result={'fixedSha256':sha(fixed),'extractedInstalledSha256':sha(installed),'matches':sha(fixed)==sha(installed),'archives':archives,'sameArchive':archives[0]['sha256']==archives[1]['sha256'],'initializationFailures':log.count('reason=7 (INITIALIZATION FAILURE)'),'startTimeouts':log.count('description=start timeout'),'pids':re.findall(r'pid=(\d+)',log),'zipInvalidEntry':bad,'libraries':library,'badgingExit':badging_exit,'liveDevice':'本轮 adb devices -l 无设备，仅离线复核，不声称重新从设备提取'}
(OUT/'android-audit.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps({k:v for k,v in result.items() if k!='libraries'},ensure_ascii=False))
