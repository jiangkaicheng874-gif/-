"""原图已自带透明通道：只做裁边 + 边缘去污 + 生成浅底预览。"""
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "mobile" / "assets" / "images"
SRC = ASSETS / "xiaozhi_src.png"
OUT = ASSETS / "xiaozhi.png"
PREVIEW = ASSETS / "_preview_check.png"

im = Image.open(SRC).convert("RGBA")
bb = im.getbbox()
pad = 6
box = (max(bb[0] - pad, 0), max(bb[1] - pad, 0), min(bb[2] + pad, im.width), min(bb[3] + pad, im.height))
im = im.crop(box)

arr = np.array(im).astype(np.float32)
alpha = arr[:, :, 3:4]

# 检查半透明边缘是否发黑（黑边）
edge = (alpha[:, :, 0] > 8) & (alpha[:, :, 0] < 248)
if edge.any():
    rgb_edge = arr[:, :, :3][edge]
    print("edge pixels:", rgb_edge.shape[0], "mean RGB:", rgb_edge.mean(axis=0).round(1))
    # 反混合：假设实际是画在透明黑上，做一次轻微提亮
    a = np.clip(alpha / 255.0, 1e-3, 1.0)
    rgb = arr[:, :, :3]
    lifted = np.clip(rgb / a, 0, 255)
    arr[:, :, :3] = np.where(edge[:, :, None], lifted, rgb)

out = Image.fromarray(arr.astype(np.uint8), "RGBA")
out.save(OUT)
print("out:", out.size, "->", OUT)

bg = Image.new("RGB", out.size, (232, 240, 255))
bg.paste(out, (0, 0), out)
bg.save(PREVIEW)

# 再出一张深色底预览，深底最容易暴露白边/黑边
dark = Image.new("RGB", out.size, (32, 36, 48))
dark.paste(out, (0, 0), out)
(ASSETS / "_preview_dark.png").write_bytes(b"")
dark.save(ASSETS / "_preview_dark.png")
print("previews written")
