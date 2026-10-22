"""只查询公开官方 ffi 版本与漏洞库，不发送项目数据"""
from pathlib import Path
import hashlib,json,urllib.request
out=Path(__file__).resolve().parent
result={'package':'ffi','version':'2.2.0','source':'https://github.com/dart-lang/native/tree/main/pkgs/ffi','license':'BSD-3-Clause'}
for key,url,payload in [
 ('pub','https://pub.dev/api/packages/ffi/versions/2.2.0',None),
 ('osv','https://api.osv.dev/v1/query',{'package':{'name':'ffi','ecosystem':'Pub'},'version':'2.2.0'}),
]:
 try:
  request=urllib.request.Request(url,data=json.dumps(payload).encode() if payload else None,headers={'Content-Type':'application/json'})
  with urllib.request.urlopen(request,timeout=30) as r:result[key]=json.load(r)
 except Exception as e:result[key]={'error':str(e)}
local=Path('C:/Users/xuxuelin/AppData/Local/Pub/Cache/hosted/pub.dev/ffi-2.2.0')
result['licenseSha256']=hashlib.sha256((local/'LICENSE').read_bytes()).hexdigest()
result['localPubspec']=(local/'pubspec.yaml').read_text(encoding='utf-8')
(out/'dependency-audit.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps(result,ensure_ascii=False))
