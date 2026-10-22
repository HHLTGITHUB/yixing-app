"""收集最终原样探针副本和人工页面核查说明，不覆盖旧审查产物"""
from pathlib import Path
import hashlib,json,shutil
root=Path('D:/yixing-app');out=Path(__file__).resolve().parent
sandbox=root/'.runtime/e06-fix-20261019/probe-sandbox-final'
assert (out/'independent-confirm.exit.txt').read_text().strip()=='0'
shutil.copytree(sandbox/'docs/qa/E06/review-20261019-astra/probe-artifacts',out/'independent-current-artifacts')
source=root/'docs/qa/E06/review-20261019-astra/independent_test.dart'
digest=hashlib.sha256(source.read_bytes()).hexdigest()
assert digest==hashlib.sha256((root/'.runtime/e06-fix-20261019/before/docs/qa/E06/review-20261019-astra/independent_test.dart').read_bytes()).hexdigest()
data={'originalPath':str(source),'sha256':digest,'unchangedFromBaseline':True,'cwd':str(sandbox/'app'),'packageConfig':str(sandbox/'app/.dart_tool/package_config.json'),'sourceManifest':'sandbox-source.json','command':'independent-confirm.command.json','note':'绝对原测试路径、原断言；当前生产及测试源码逐项相同的沙盒运行，固定相对输出写到沙盒，原独立证据不覆盖'}
(out/'independent-current-origin.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
files=['normal-390-844-1.0.png','media-success-390-844-1.0.png','metadata-success-360-800-1.3.png','handoff-failed-360-800-1.3.png','processing-390-844-1.0.png','cancel-save-360-800-1.3.png','missing-failed-390-844-1.0.png','media-success-360-800-1.3.png']
(out/'page-inspection.json').write_text(json.dumps({'viewedFiles':files,'observation':'实际查看正常、处理中、取消、交接失败、缺失失败、元数据及含媒体成功截图；所看文字和长路径可换行，未见横向溢出，窄屏可滚动；不外推整图或系统手势验收','behaviorEvidence':'windows-final/evidence.json','synthetic':True},ensure_ascii=False,indent=2),encoding='utf-8')
