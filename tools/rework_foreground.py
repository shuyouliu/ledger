# -*- coding: utf-8 -*-
"""把包内分层图标的前景层等比缩放到与 AGC 商店图标一致的主体占比并对齐中心。

用法：python tools/rework_foreground.py            # 只生成预览 tu/图标对齐-预览.png
      python tools/rework_foreground.py --apply    # 同时覆盖两份 foreground.png
"""
import os
import shutil
import sys
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def p(*a):
    return os.path.join(ROOT, *a)


# AGC 图主体实测包围盒（tools/measure_icon.py 得到），作为对齐目标
TARGET = (280, 150, 714, 684)
TW = TARGET[2] - TARGET[0]
TH = TARGET[3] - TARGET[1]

agc = Image.open(p("tu", "icon_agc_1024.png")).convert("RGB")
bg = Image.open(p("AppScope", "resources", "base", "media", "background.png")).convert("RGBA").resize((1024, 1024))
fg_old = Image.open(p("AppScope", "resources", "base", "media", "foreground.png")).convert("RGBA").resize((1024, 1024))

# 前景层取 alpha 实体范围，等比缩放到目标尺寸，按目标位置贴回 1024 透明画布
sprite = fg_old.crop(fg_old.getchannel("A").getbbox())
sprite = sprite.resize((TW, TH), Image.LANCZOS)

fg_new = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
fg_new.paste(sprite, (TARGET[0], TARGET[1]), sprite)

comp_old = Image.alpha_composite(bg, fg_old)
comp_new = Image.alpha_composite(bg, fg_new)

# 三图对照：旧包内 / 新包内 / AGC
GAP, TOP = 70, 130
W = 1024 * 3 + GAP * 4
H = 1024 + TOP + 100
canvas = Image.new("RGB", (W, H), (255, 255, 255))
canvas.paste(comp_old.convert("RGB"), (GAP, TOP))
canvas.paste(comp_new.convert("RGB"), (GAP * 2 + 1024, TOP))
canvas.paste(agc, (GAP * 3 + 2048, TOP))

font = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 40)
d = ImageDraw.Draw(canvas)
d.text((GAP, 40), "旧：包内图标（主体偏大）", fill=(30, 30, 30), font=font)
d.text((GAP * 2 + 1024, 40), "新：主体缩到 0.816 后", fill=(30, 30, 30), font=font)
d.text((GAP * 3 + 2048, 40), "AGC 商店图标（基准）", fill=(30, 30, 30), font=font)
d.text((GAP, TOP + 1024 + 26), "目标：新包内图标与 AGC 图主体同尺寸同位置", fill=(90, 90, 90), font=font)

prev = p("tu", "图标对齐-预览.png")
canvas.save(prev)
print("preview", prev, canvas.size)

if "--apply" in sys.argv:
    for rel in (
        ("AppScope", "resources", "base", "media", "foreground.png"),
        ("entry", "src", "main", "resources", "base", "media", "foreground.png"),
    ):
        dst = p(*rel)
        bak = dst + ".bak-icon"
        if not os.path.exists(bak):
            shutil.copy2(dst, bak)
        fg_new.save(dst)
        print("wrote", dst)
