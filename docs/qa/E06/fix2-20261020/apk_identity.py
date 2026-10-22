"""只核对包身份和 E06 编译符号，不输出资源中的本机配置"""
from pathlib import Path
import json, subprocess, zipfile

root=Path('D:/yixing-app');out=Path(__file__).resolve().parent
rows=[]
for rel,expected in [('app/build/app/outputs/flutter-apk/app-debug.apk','com.yixing.app'),('.runtime/e06-fix2-20261020/androidqa/app/build/app/outputs/flutter-apk/app-debug.apk','com.yixing.app.e06qa')]:
    apk=root/rel
    result=subprocess.run(['D:/yixing-tools/android-sdk/build-tools/36.0.0/aapt.exe','dump','badging',str(apk)],capture_output=True)
    text=result.stdout.decode('utf-8',errors='replace')
    identity=[line for line in text.splitlines() if line.startswith(('package:','sdkVersion:','targetSdkVersion:','application-label:'))]
    with zipfile.ZipFile(apk) as archive:
        kernel=archive.read('assets/flutter_assets/kernel_blob.bin')
        dart=all(name in kernel for name in [b'LocalBackupService',b'BackupPage',b'BackupContainer',b'IsolatedBackupRestore',b'BackupRecordValidation',b'RestoreDirectoryClaim'])
        native=any(b'BackupDocumentBridge' in archive.read(name) for name in archive.namelist() if name.endswith('.dex'))
    row={'path':rel,'aaptExit':result.returncode,'identity':identity,'expectedPackage':expected,
        'packageMatches':f"package: name='{expected}'" in text,'e06DartSymbols':dart,'e06NativeBridge':native}
    rows.append(row)
(out/'apk-identity.json').write_text(json.dumps(rows,ensure_ascii=False,indent=2),encoding='utf-8')
assert all(r['aaptExit']==0 and r['packageMatches'] and r['e06DartSymbols'] and r['e06NativeBridge'] for r in rows)
print(json.dumps(rows,ensure_ascii=False))
