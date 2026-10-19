import json, sqlite3, hashlib, xml.etree.ElementTree as ET
from pathlib import Path
from PIL import Image, ImageOps, ImageDraw
root=Path('D:/yixing-app')
logs=root/'docs/qa/E02/logs/fix-review-20261008'
names=['android-detail','android-preview','android-detail-return','android-rotated-error','android-retry-one']
records=[]
for name in names:
    file=logs/(name+'.png')
    with Image.open(file) as image:
        size=list(image.size)
        image.verify()
    tree=ET.fromstring((logs/(name+'.xml')).read_bytes())
    nodes=[n for n in tree.findall('.//node') if n.get('content-desc') or n.get('text')]
    assert {n.get('package') for n in nodes}=={'com.yixing.app.e02qa'}
    descriptions=[n.get('content-desc','') for n in nodes]
    errors=sum('缩略图无法读取，重试' in s for s in descriptions)
    records.append({'file':str(file),'size':size,'sha256':hashlib.sha256(file.read_bytes()).hexdigest(),'errorCount':errors})
assert [r['errorCount'] for r in records]==[0,0,0,3,2]
def media_rows(db):
    with sqlite3.connect('file:'+db.as_posix()+'?mode=ro',uri=True) as connection:
        return connection.execute('SELECT id,sort_order,local_path,updated_at FROM media ORDER BY id').fetchall()
before=media_rows(root/'.runtime/e02-fix-delivery-20261008/emulator-after-restart-confirmed.db')
after=media_rows(root/'.runtime/e02-fix-review-20261008/emulator-after-review.db')
assert before==after
result={'device':'emulator-5554 Android 15 / API 35','installedApkSha256':'C993E62CC245A1E13540B1FD802FCAC3B5205FA55314DFBD08EF96D4B5C3CD38','mediaRowsUnchanged':True,'mediaRows':len(after),'rotationRestored':{'user_rotation':0,'accelerometer_rotation':1},'packageForceStopped':True,'screenshots':records}
(logs/'android-regression-evidence.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf8')
# 交付图联系页仅缩放排版，不覆盖原始截图
sources=json.loads((root/'docs/qa/E02/fix-20261008/logs/screenshots.json').read_text(encoding='utf8'))
for suffix in ['390-1.0','360-1.3']:
    group=[s for s in sources if suffix in s['file']]
    canvas=Image.new('RGB',(5*230,4*525),'#e2e8ef')
    draw=ImageDraw.Draw(canvas)
    for i,source in enumerate(group):
        image=Image.open(source['file']).convert('RGB')
        image.thumbnail((220,485))
        x=(i%5)*230+5;y=(i//5)*525+30
        canvas.paste(image,(x,y))
        draw.text((x,y-22),Path(source['file']).stem.replace('-'+suffix,''),fill='#111111')
    canvas.save(logs/('contact-'+suffix+'.png'))
print(json.dumps(result,ensure_ascii=False))
