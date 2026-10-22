"""收集最终原样探针与页面人工核查索引，旧目录不写入"""
from pathlib import Path
import hashlib,json,shutil
root=Path('D:/yixing-app');out=Path(__file__).resolve().parent
work=root/'.runtime/e06-fix2-20261020/probe-sandbox-confirm'
origins=[]
for group,directory,label in [('independent-confirm','review-20261019-astra','first'),('second-confirm','review-fix-20261019-astra','second')]:
 assert (out/f'{group}.exit.txt').read_text().strip()=='0'
 shutil.copytree(work/'docs/qa/E06'/directory/'probe-artifacts',out/f'{label}-independent-artifacts')
 source=root/'docs/qa/E06'/directory/'independent_test.dart'
 sha=hashlib.sha256(source.read_bytes()).hexdigest()
 assert sha==hashlib.sha256((root/'.runtime/e06-fix2-20261020/before/docs/qa/E06'/directory/'independent_test.dart').read_bytes()).hexdigest()
 origins.append({'source':str(source),'sha256':sha,'unchangedFromBaseline':True,'command':group+'.command.json','cwd':str(work/'app'),'packageConfig':str(work/'app/.dart_tool/package_config.json')})
(out/'independent-origin.json').write_text(json.dumps({'origins':origins,'sourceManifest':'sandbox-source.json','note':'绝对原测试源码与断言，当前源码逐项相同沙盒；相对输出隔离，不覆盖两轮旧证据'},ensure_ascii=False,indent=2),encoding='utf-8')
for name,args in [('targeted-before',['test/e06_export_cursor_test.dart']),('targeted-first',['test/e06_export_cursor_test.dart']),('targeted-second',['test/e06_export_cursor_test.dart']),('long-path-diagnostic',[str(out/'long_path_diagnostic_test.dart')])]:
 (out/f'{name}.command.json').write_text(json.dumps({'args':['D:/yixing-tools/flutter/bin/flutter.bat','--no-version-check','test','--concurrency=1','--reporter','expanded',*args],'cwd':str(root/'app')},ensure_ascii=False,indent=2),encoding='utf-8')
print('原样探针最终来源与输出收集完成')
