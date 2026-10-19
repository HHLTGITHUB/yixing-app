"""核对新增锁定包的本机来源和许可，不把依赖检查视为完整安全审计"""
import hashlib
import json
import pathlib
import re
import urllib.parse

root=pathlib.Path(__file__).resolve().parents[3]
def packages(path):
    result={}
    name=None
    for line in path.read_text(encoding='utf-8-sig').splitlines():
        found=re.match(r'^  ([a-z0-9_]+):$',line)
        if found:
            name=found.group(1);result[name]={}
        elif name:
            found=re.match(r'^    (version|source): (.+)$',line)
            if found:result[name][found.group(1)]=found.group(2).strip('"')
    return result
before=packages(root/'.runtime/e03-baseline-20261012/app/pubspec.lock')
after=packages(root/'app/pubspec.lock')
config=json.loads((root/'app/.dart_tool/package_config.json').read_text(encoding='utf-8'))
entries={p['name']:p for p in config['packages']}
records=[]
for name,value in after.items():
    if name in before and value==before[name]:continue
    uri=urllib.parse.urlparse(entries[name]['rootUri'])
    cache=pathlib.Path(urllib.parse.unquote(uri.path).lstrip('/'))
    license=cache/'LICENSE'
    content=license.read_bytes()
    records.append({'name':name,**value,'previous':before.get(name),'sourceUri':entries[name]['rootUri'],'licenseFile':str(license),'licenseSha256':hashlib.sha256(content).hexdigest(),'licenseHeader':content.decode('utf-8',errors='replace').splitlines()[:5]})
output=root/'docs/qa/E03/logs/dependency-licenses.json'
output.write_text(json.dumps(records,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps([{'name':r['name'],'version':r['version'],'previous':r['previous']} for r in records],ensure_ascii=True,indent=2))
