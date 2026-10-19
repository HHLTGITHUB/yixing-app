"""自制纯色格式与超限测试素材，不使用用户照片或设计图"""
from pathlib import Path
from PIL import Image

root = Path(__file__).resolve().parent / "fixtures"
root.mkdir(exist_ok=True)
small = Image.new("RGB", (48, 32), (13, 148, 136))
small.save(root / "tiny.jpg")
small.save(root / "tiny.webp")
second = Image.new("RGB", (48, 32), (251, 146, 60))
small.save(root / "animated.webp", save_all=True, append_images=[second], duration=100, loop=0)
Image.new("RGB", (1, 8193), (13, 148, 136)).save(root / "edge-too-large.png")
Image.new("RGB", (6000, 4001), (13, 148, 136)).save(root / "pixels-too-large.png")
