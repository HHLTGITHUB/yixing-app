"""核对真实 Flutter PNG 并生成 QA 浏览缩略页，不改写原截图"""
import hashlib
import json
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

sys.stdout.reconfigure(encoding='utf-8')

root = Path(__file__).resolve().parent
render = json.loads((root / 'logs/visual-render.json').read_text(encoding='utf-8'))
records = []
for item in render['screenshots']:
    path = Path(item['file'])
    with Image.open(path) as image:
        size = list(image.size)
        assert size == item['size'] == item['viewport'], (path, size, item)
        image.verify()
    records.append({**item, 'bytes': path.stat().st_size, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()})
assert len(records) == 34
(root / 'logs/screenshots.json').write_text(json.dumps(records, ensure_ascii=False, indent=2), encoding='utf-8')
font = ImageFont.truetype('C:/Windows/Fonts/msyh.ttc', 12)
for suffix in ['390-1.0', '360-1.3']:
    pages = [item for item in records if suffix in item['file']]
    sheet = Image.new('RGB', (880, 5 * 500), '#e8edf0')
    painter = ImageDraw.Draw(sheet)
    for index, item in enumerate(pages):
        x, y = index % 4 * 220, index // 4 * 500
        with Image.open(item['file']) as image:
            image.thumbnail((210, 460))
            sheet.paste(image, (x + 5, y + 32))
        painter.text((x + 5, y + 4), Path(item['file']).stem.replace('-' + suffix, ''), font=font, fill='#172133')
    sheet.save(root / 'logs' / f'contact-{suffix}.png')
sources = []
for item in render['sources']:
    path = Path(item['path'])
    sources.append({**item, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()})
(root / 'logs/test-sources.json').write_text(json.dumps(sources, ensure_ascii=False, indent=2), encoding='utf-8')
targets = []
for name in ['04_地点事件与详情.png', '06_旅记时间轴.png']:
    path = root.parents[2] / 'UI设计图' / name
    with Image.open(path) as image:
        targets.append({'file': str(path), 'size': list(image.size), 'bytes': path.stat().st_size, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()})
(root / 'logs/target-designs.json').write_text(json.dumps(targets, ensure_ascii=False, indent=2), encoding='utf-8')
print(f'PNG 尺寸与数据清单核对通过：{len(records)} 张，源素材 {len(sources)} 个')
