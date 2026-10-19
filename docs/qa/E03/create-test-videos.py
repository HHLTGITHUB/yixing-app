"""自制动态图形与正弦音测试素材，不使用任何用户照片、轨迹或第三方影片"""
import hashlib
import json
import pathlib
import subprocess
import sys
sys.stdout.reconfigure(encoding='utf-8')

root = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(root / '.runtime/e03-tools'))
import imageio_ffmpeg

ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
output = root / 'docs/qa/E03/fixtures'
output.mkdir(parents=True, exist_ok=True)
records = []
for name, size, duration, codec in [
    ('self-made-landscape.mp4', '640x360', 8, 'libx264'),
    ('self-made-portrait.mp4', '360x640', 8, 'libx264'),
    ('self-made-too-long.mp4', '320x180', 61, 'libx264'),
    ('self-made-unsupported.mp4', '320x180', 4, 'mpeg4'),
]:
    path = output / name
    args = [ffmpeg, '-hide_banner', '-y', '-f', 'lavfi', '-i', f'testsrc2=size={size}:rate=15',
            '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=44100', '-t', str(duration),
            '-c:v', codec, '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '64k', '-movflags', '+faststart', str(path)]
    result = subprocess.run(args, capture_output=True, text=True)
    (output / (name + '.generation.log')).write_text(result.stderr, encoding='utf-8')
    if result.returncode:
        raise RuntimeError(result.stderr)
    records.append({'name': name, 'size': size, 'durationSeconds': duration, 'videoCodec': codec,
                    'audioCodec': 'AAC', 'rotation': 0, 'bytes': path.stat().st_size,
                    'sha256': hashlib.sha256(path.read_bytes()).hexdigest(), 'source': '本项目 FFmpeg lavfi 自制测试图形与正弦音，无真实用户媒体'})
source = output / 'self-made-landscape.mp4'
rotated = output / 'self-made-rotation90.mp4'
subprocess.run([ffmpeg, '-hide_banner', '-y', '-display_rotation', '-90', '-i', str(source), '-c', 'copy', str(rotated)], check=True, capture_output=True)
records.append({'name': rotated.name, 'size': '640x360', 'displaySize': '360x640', 'rotation': 90, 'durationSeconds': 8, 'videoCodec': 'H.264', 'audioCodec': 'AAC', 'bytes': rotated.stat().st_size, 'sha256': hashlib.sha256(rotated.read_bytes()).hexdigest(), 'source': '同一自制横屏测试片，仅添加 90 度旋转元数据'})
(output / 'corrupt.mp4').write_bytes(b'\x00\x00\x00\x18ftypisom' + b'broken media body')
records.append({'name': 'corrupt.mp4', 'source': '故意截断的自制损坏容器，不是有效视频', 'bytes': (output / 'corrupt.mp4').stat().st_size})
(output / 'sources.json').write_text(json.dumps(records, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps(records, ensure_ascii=False, indent=2))
