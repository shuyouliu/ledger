# -*- coding: utf-8 -*-
"""生成「阿三记账本」朋友圈宣传图（1080x1440，纯代码排版，不依赖浏览器）。"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 1080, 1440
OUT_DIR = r"D:\mywork\ledger\tu\朋友圈"
os.makedirs(OUT_DIR, exist_ok=True)

F_REG = r"C:\Windows\Fonts\msyh.ttc"
F_BOLD = r"C:\Windows\Fonts\msyhbd.ttc"

BLUE = (47, 85, 245)
BLUE_DEEP = (32, 62, 196)
INK = (16, 20, 28)
INK2 = (74, 82, 98)
INK3 = (138, 147, 166)
BG_TOP = (255, 255, 255)
BG_BOT = (238, 242, 252)
CARD = (255, 255, 255)
LINE = (222, 228, 240)


def font(bold, size):
    return ImageFont.truetype(F_BOLD if bold else F_REG, size)


def text_w(draw, s, f):
    box = draw.textbbox((0, 0), s, font=f)
    return box[2] - box[0]


def vgrad(w, h, c1, c2):
    img = Image.new("RGB", (1, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(1, h - 1)
        d.point((0, y), tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3)))
    return img.resize((w, h))


def rounded_shadow(canvas, box, radius, blur=26, alpha=46, offset=(0, 14)):
    x0, y0, x1, y1 = box
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle([x0 + offset[0], y0 + offset[1], x1 + offset[0], y1 + offset[1]],
                        radius=radius, fill=(20, 30, 60, alpha))
    layer = layer.filter(ImageFilter.GaussianBlur(blur))
    canvas.alpha_composite(layer)


def phone_card(canvas, shot_path, x, y, w):
    """把一张 9:16 截图做成带白边和阴影的手机卡片。"""
    h = round(w * 1920 / 1080)
    zoom = 3  # 超采样，保证圆角平滑
    inner = Image.open(shot_path).convert("RGB").resize((w * zoom, h * zoom), Image.LANCZOS)
    mask = Image.new("L", (w * zoom, h * zoom), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, w * zoom - 1, h * zoom - 1],
                                           radius=26 * zoom, fill=255)
    inner.putalpha(mask)
    inner = inner.resize((w, h), Image.LANCZOS)

    pad = 7
    card_w, card_h = w + pad * 2, h + pad * 2
    rounded_shadow(canvas, (x - pad, y - pad, x - pad + card_w, y - pad + card_h),
                   radius=30, blur=28, alpha=52, offset=(0, 16))
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(layer).rounded_rectangle(
        [x - pad, y - pad, x - pad + card_w, y - pad + card_h],
        radius=30, fill=CARD + (255,))
    canvas.alpha_composite(layer)
    canvas.alpha_composite(inner, (x, y))


def pill(draw, x, y, label, f, fg, bg, padx=22, pady=12):
    w = text_w(draw, label, f)
    h = f.size + pady * 2
    draw.rounded_rectangle([x, y, x + w + padx * 2, y + h], radius=h // 2, fill=bg)
    draw.text((x + padx, y + pady - 2), label, font=f, fill=fg)
    return w + padx * 2, h


canvas = vgrad(W, H, BG_TOP, BG_BOT).convert("RGBA")

# 右上淡蓝光晕
glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
ImageDraw.Draw(glow).ellipse([W - 520, -360, W + 340, 500], fill=(76, 112, 255, 34))
canvas.alpha_composite(glow.filter(ImageFilter.GaussianBlur(80)))

d = ImageDraw.Draw(canvas)

f_tag = font(False, 25)
f_title = font(True, 86)
f_sub = font(False, 37)
f_lead = font(False, 26)
f_kw = font(True, 33)
f_desc = font(False, 25)
f_foot = font(True, 28)
f_foot2 = font(False, 24)

# —— 顶部 ——
M = 60
pill(d, M, 84, "HarmonyOS NEXT · 纯本地", f_tag, BLUE, (232, 238, 255))

d.text((M, 150), "阿三记账本", font=f_title, fill=INK)
d.text((M, 268), "一行输入记账 · 合伙分账 · 账号台账", font=f_sub, fill=INK2)
d.text((M, 330), "不联网 · 不要账号 · 数据就存在你自己手机里", font=f_lead, fill=INK3)

# —— 手机区 ——
shots = [
    (r"D:\mywork\ledger\tu\2\上架_1080x1920\01-首页记账.jpg", 60, 452, 300),
    (r"D:\mywork\ledger\tu\2\上架_1080x1920\03-收支统计.jpg", 390, 418, 300),
    (r"D:\mywork\ledger\tu\2\上架_1080x1920\04-多账目多合伙人.jpg", 720, 452, 300),
]
for path, x, y, w in shots:
    phone_card(canvas, path, x, y, w)

# —— 卖点 ——
items = [
    ("合伙分账", "出资 / 支出 / 收入 / 转账，个人余额和总余额分开算"),
    ("一行入账", "「-268 买菜」一句话记完，金额后空格或逗号分备注"),
    ("账号台账", "密码打码、卖没卖出、变更历史，导入是合并不是覆盖"),
]
y = 1012
for kw, desc in items:
    d.ellipse([M, y + 12, M + 12, y + 24], fill=BLUE)
    d.text((M + 28, y), kw, font=f_kw, fill=INK)
    kw_w = text_w(d, kw, f_kw)
    d.text((M + 28 + kw_w + 24, y + 6), desc, font=f_desc, fill=INK2)
    y += 76

# —— 底部 CTA ——
f_cta = font(True, 30)
pill(d, M, 1266, "华为应用市场搜索「阿三记账本」", f_cta, (255, 255, 255), BLUE, padx=34, pady=16)
d.text((M, 1352), "仅支持 HarmonyOS NEXT 手机，其他机型暂不可用 · 源码已开源",
       font=f_foot2, fill=INK3)

out = os.path.join(OUT_DIR, "阿三记账本-朋友圈-1080x1440.png")
canvas.convert("RGB").save(out, "PNG", optimize=True)
print(out, canvas.size)
