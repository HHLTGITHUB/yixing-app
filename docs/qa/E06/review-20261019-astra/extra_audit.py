"""只读核对固定 APK 身份、隔离构建输入及本轮源码与开工差异"""
from pathlib import Path
import hashlib, json, subprocess, zipfile, difflib

ROOT=Path('D:/yixing-app'); OUT=Path(__file__).resolve().parent
BASE=ROOT/'.runtime/e06-20261019'
IMPL=ROOT/'docs/qa/E06/20261019-implementation'
rows=[]
for item,package in zip(json.loads((IMPL/'apks.json').read_text(encoding='utf-8')),['com.yixing.app','com.yixing.app.e06qa']):
    args=['D:/yixing-tools/android-sdk/build-tools/36.0.0/aapt.exe','dump','badging',item['fixedPath']]
    r=subprocess.run(args,capture_output=True)
    text=r.stdout.decode('utf-8',errors='replace')
    label='formal' if package=='com.yixing.app' else 'isolated'
    (OUT/f'{label}-aapt.log').write_bytes(r.stdout+r.stderr)
    (OUT/f'{label}-aapt.command.json').write_text(json.dumps({'args':args,'cwd':str(ROOT)},ensure_ascii=False,indent=2),encoding='utf-8')
    (OUT/f'{label}-aapt.exit.txt').write_text(str(r.returncode),encoding='utf-8')
    with zipfile.ZipFile(item['fixedPath']) as z:
        kernel=z.read('assets/flutter_assets/kernel_blob.bin')
        symbols={s.decode():s in kernel for s in [b'LocalBackupService',b'IsolatedBackupRestore',b'BackupPage']}
        native=any(b'BackupDocumentBridge' in z.read(n) for n in z.namelist() if n.endswith('.dex'))
    rows.append({'package':package,'expectedIdentityFound':f"package: name='{package}'" in text,'aaptExit':r.returncode,'symbols':symbols,'nativeBridge':native,'identity':[s for s in text.splitlines() if s.startswith(('package:','sdkVersion:','targetSdkVersion:','application-label:'))]})

names=set(subprocess.check_output(['git','ls-files','--cached','--others','--exclude-standard','-z'],cwd=ROOT).decode().split('\0'))-{''}
checked=[]; errors=[]
for n in sorted(names):
    if not n.startswith(('app/lib/','app/android/','app/assets/')) or not (ROOT/n).is_file(): continue
    expected=(ROOT/n).read_bytes()
    if n.endswith('app/build.gradle.kts'): expected=expected.replace(b'applicationId = "com.yixing.app"',b'applicationId = "com.yixing.app.e06qa"')
    if n.endswith('app/src/main/AndroidManifest.xml'): expected=expected.replace('android:label="忆行"'.encode(),'android:label="忆行E06测试"'.encode())
    target=BASE/'androidqa/app'/n[4:]
    checked.append(n)
    if not target.is_file() or target.read_bytes()!=expected: errors.append(n)
result={'apkIdentity':rows,'isolatedInputsChecked':len(checked),'isolatedInputErrors':errors,'isolatedInputPaths':checked}
(OUT/'extra-audit.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
diff=[]
for n in sorted(names):
    if not n.startswith(('app/lib/','app/android/','app/test/')) or not (ROOT/n).is_file(): continue
    old=BASE/'before'/n
    a=old.read_bytes() if old.exists() else b''; b=(ROOT/n).read_bytes()
    if a!=b:
        diff.extend(difflib.unified_diff(a.decode('utf-8').splitlines(True),b.decode('utf-8').splitlines(True),fromfile='开工/'+n,tofile='交付/'+n))
(OUT/'production.diff').write_text(''.join(diff),encoding='utf-8')
assert not errors and all(r['aaptExit']==0 and r['expectedIdentityFound'] and all(r['symbols'].values()) and r['nativeBridge'] for r in rows)
print('固定双包身份通过，隔离构建输入',len(checked),'项一致')
