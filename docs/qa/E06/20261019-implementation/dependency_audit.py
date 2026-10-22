"""公开包和版本查询，不发送项目配置或私密数据"""
from pathlib import Path
import json, re, urllib.request
out = Path(__file__).resolve().parent
lock = (Path('D:/yixing-app/app/pubspec.lock')).read_text(encoding='utf-8')
results = []
for name in ['crypto','typed_data','collection']:
    section = re.search(rf'^  {name}:\n(.*?)(?=^  \w|\Z)',lock,re.M|re.S).group(1)
    version = re.search(r'version: "([^"]+)"',section).group(1)
    request = urllib.request.Request('https://api.osv.dev/v1/query',data=json.dumps({'package':{'name':name,'ecosystem':'Pub'},'version':version}).encode(),headers={'Content-Type':'application/json'})
    try:
        with urllib.request.urlopen(request,timeout=30) as response: result = json.load(response)
        results.append({'package':name,'version':version,'response':result})
    except Exception as error:
        results.append({'package':name,'version':version,'error':str(error)})
(out/'dependency-audit.json').write_text(json.dumps(results,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps(results,ensure_ascii=False))
