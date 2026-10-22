"""从当前工作区生成本轮验证工具，拒绝覆盖旧证据和沙盒"""
from pathlib import Path
import hashlib,json,shutil
root=Path('D:/yixing-app');out=Path(__file__).resolve().parent
prev=root/'docs/qa/E06/fix-20261019'
for name in ['run.py','prepare.py','audit.py','source_diff.py','apk_identity.py']:
 text=(prev/name).read_text(encoding='utf-8').replace('e06-fix-20261019','e06-fix2-20261020').replace('fix-20261019','fix2-20261020')
 if name=='run.py':
  text=text.replace("'test/e06_restore_validation_test.dart','test/e06_backup_test.dart'","'test/e06_restore_validation_test.dart','test/e06_backup_test.dart','test/e06_export_cursor_test.dart'")
  text=text.replace(" 'failed-prior':", " 'second-independent': [str(ROOT/'docs/qa/E06/review-fix-20261019-astra/independent_test.dart')],\n 'failed-prior':")
  text=text.replace("if name.startswith('independent'): cwd=SANDBOX", "if name.startswith('independent') or name == 'second-independent': cwd=SANDBOX")
 if name=='audit.py':
  text=text.replace("'app/lib/features/backup/data/local_backup_service.dart',", "'app/lib/features/backup/data/local_backup_service.dart','app/lib/features/backup/data/restore_directory_claim.dart',")
  start=text.index('allowed_added=');end=text.index('\nunexpected=',start)
  text=text[:start]+"allowed_added={'app/test/e06_export_cursor_test.dart','docs/qa/E06-fix2-checks.md'}"+text[end:]
  text=text.replace("ROOT/'.runtime/e06-20261019')]:", "ROOT/'.runtime/e06-20261019'),('E06/fix-20261019',ROOT/'.runtime/e06-fix-20261019')]:")
  text=text.replace("'docs/qa/E06-fix-checks.md'])", "'docs/qa/E06-fix-checks.md','docs/qa/E06-fix2-checks.md'])")
 if name=='source_diff.py':
  start=text.index('paths=');end=text.index('\nlines=',start)
  text=text[:start]+"paths=['app/lib/features/backup/data/local_backup_service.dart','app/lib/features/backup/data/restore_directory_claim.dart','app/test/e06_export_cursor_test.dart']"+text[end:]
  text=text.replace('e06-fix2-20261020/androidqa','e06-fix-20261019/androidqa').replace(".replace('e06-20261019/androidqa','e06-fix-20261019/androidqa')", ".replace('e06-20261019/androidqa','e06-fix2-20261020/androidqa')")
 (out/name).write_text(text,encoding='utf-8')
print('本轮验证工具已生成')
