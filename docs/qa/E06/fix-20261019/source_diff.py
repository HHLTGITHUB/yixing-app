"""只保存本轮实现差异，规划全文不进入 QA"""
from pathlib import Path
import difflib
root=Path('D:/yixing-app');out=Path(__file__).resolve().parent
paths=['app/lib/features/backup/data/local_backup_service.dart','app/lib/features/backup/data/backup_record_validation.dart','app/lib/features/backup/data/restore_directory_claim.dart','app/test/e06_restore_validation_test.dart','app/pubspec.yaml','app/pubspec.lock']
lines=[];base=root/'.runtime/e06-fix-20261019/before'
for name in paths:
 before=(base/name).read_text(encoding='utf-8').splitlines(True) if (base/name).exists() else []
 lines.extend(difflib.unified_diff(before,(root/name).read_text(encoding='utf-8').splitlines(True),fromfile='before/'+name,tofile='current/'+name))
(out/'implementation.diff').write_text(''.join(lines),encoding='utf-8')
text=(root/'docs/qa/E06/20261019-implementation/apk_identity.py').read_text(encoding='utf-8').replace('e06-20261019/androidqa','e06-fix-20261019/androidqa').replace("b'IsolatedBackupRestore'","b'IsolatedBackupRestore',b'BackupRecordValidation',b'RestoreDirectoryClaim'")
(out/'apk_identity.py').write_text(text,encoding='utf-8')
