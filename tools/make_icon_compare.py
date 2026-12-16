# -*- coding: utf-8 -*-
"""把包内分层图标（background+foreground 合成）与 AGC 上传的 1024 图标并排输出，供人工核对一致性。"""
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def path(*p):
    return os.path.join(ROOT, *p)


bg = Image.open(path("AppScope", "resources", "base", "media", "background.png")).convert("RGBA").resize((1024, 1024))
fg = Image.open(path("AppScope", "resources", "base", "media", "foreground.png")).convert("RGBA").resize((1024, 1024))
comp = Image.alpha_composite(bg, fg)

agc = Image.open(path("tu", "icon_agc_1024.png")).convert("RGBA")

GAP = 80
TOP = 120
W = 1024 * 2 + GAP * 3
H = 1024 + TOP + 110
canvas = Image.new("RGB", (W, H), (255, 255, 255))
canvas.paste(comp.convert("RGB"), (GAP, TOP))
canvas.paste(agc.convert("RGB"), (GAP * 2 + 1024, TOP))

try:
    font = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 44)
except Exception:
    font = ImageFont.load_default()

d = ImageDraw.Draw(canvas)
d.text((GAP, 34), "包内分层图标（后台+前台合成，手机桌面所见）", fill=(30, 30, 30), font=font)
d.text((GAP * 2 + 1024, 34), "AGC 后台上传的 1024 图标", fill=(30, 30, 30), font=font)
d.text((GAP, TOP + 1024 + 30), "两者应视觉一致：同款深蓝底 + 米色单据 + 金色￥币", fill=(90, 90, 90), font=font)

out = path("tu", "图标对照-AGC与安装图标.png")
canvas.save(out)
print("saved", out, canvas.size)
