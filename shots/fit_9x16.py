# -*- coding: utf-8 -*-
"""把真机截图重排到 AGC 要求的 1080x1920(9:16) 画布：等比缩放 + 左右留边。"""
import os
from PIL import Image

SRC = [(f"S{i}.jpeg", f"S{i}_9x16.jpg") for i in range(1, 6)]
BASE = os.path.dirname(os.path.abspath(__file__))
W, H = 1080, 1920
BG = (243, 244, 246)  # 浅灰底，贴近应用界面

for s, d in SRC:
    p = os.path.join(BASE, s)
    im = Image.open(p).convert("RGB")
    scale = H / im.height
    nw = int(round(im.width * scale))
    im2 = im.resize((nw, H), Image.LANCZOS)
    canvas = Image.new("RGB", (W, H), BG)
    canvas.paste(im2, ((W - nw) // 2, 0))
    out = os.path.join(BASE, d)
    canvas.save(out, "JPEG", quality=92, optimize=True)
    print(d, canvas.size, os.path.getsize(out))
