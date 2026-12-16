# -*- coding: utf-8 -*-
"""测量 AGC 1024 图标与包内分层合成的非背景区域范围，输出对齐所需的缩放比例。"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def p(*a):
    return os.path.join(ROOT, *a)


def bbox_of(img, is_blue_bg):
    """返回主体（非深蓝底）像素的包围盒。"""
    img = img.convert("RGB")
    w, h = img.size
    px = img.load()
    minx, miny, maxx, maxy = w, h, -1, -1
    for y in range(0, h, 2):
        for x in range(0, w, 2):
            r, g, b = px[x, y]
            blue = (b > 110) and (b > r + 40) and (g < 130)
            if is_blue_bg:
                hit = not blue
            else:
                hit = not blue
            if hit:
                if x < minx:
                    minx = x
                if y < miny:
                    miny = y
                if x > maxx:
                    maxx = x
                if y > maxy:
                    maxy = y
    return (minx, miny, maxx, maxy)


agc = Image.open(p("tu", "icon_agc_1024.png"))
bg = Image.open(p("AppScope", "resources", "base", "media", "background.png")).convert("RGBA").resize((1024, 1024))
fg = Image.open(p("AppScope", "resources", "base", "media", "foreground.png")).convert("RGBA").resize((1024, 1024))
comp = Image.alpha_composite(bg, fg)

ba = bbox_of(agc, True)
bc = bbox_of(comp, True)
wa = ba[2] - ba[0]
wc = bc[2] - bc[0]
ha = ba[3] - ba[1]
hc = bc[3] - bc[1]

print("AGC      bbox", ba, "w,h", wa, ha, "占比 %.3f/%.3f" % (wa / 1024, ha / 1024))
print("包内合成 bbox", bc, "w,h", wc, hc, "占比 %.3f/%.3f" % (wc / 1024, hc / 1024))
print("缩放因子 width %.3f  height %.3f  取平均 %.3f" % (wa / wc, ha / hc, ((wa / wc) + (ha / hc)) / 2))
print("AGC 中心", ((ba[0] + ba[2]) / 2, (ba[1] + ba[3]) / 2))
print("合成中心", ((bc[0] + bc[2]) / 2, (bc[1] + bc[3]) / 2))
