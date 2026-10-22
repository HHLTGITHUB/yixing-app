"""仅同步新增测试的诊断 API 修正，旧输入清单另存并再次原样运行独立探针"""
from pathlib import Path
import hashlib,json,shutil
root=Path('D:/yixing-app');out=Path(__file__).resolve().parent
manifest=out/'sandbox-source.json'
shutil.copy2(manifest,out/'sandbox-source-with-db-guard-before-test-diagnostic.json')
data=json.loads(manifest.read_text(encoding='utf-8'))
name='app/test/e06_restore_validation_test.dart'
shutil.copy2(root/name,root/'.runtime/e06-fix-20261019/probe-sandbox-final'/name)
data[name]=hashlib.sha256((root/name).read_bytes()).hexdigest()
manifest.write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
