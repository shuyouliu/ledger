# -*- coding: utf-8 -*-
"""生成 1.0.3 朋友圈宣传图 1080x1440：真实截图三张 + 卖点 + 下载引导。

素材取 tu/shot/上架_1080x1920 里的真机成品图，纯本地 PIL 合成（本机无 Playwright，不走 HTML 预览）。
"""
import os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHOTS = os.path.join(ROOT, "tu", "shot", "上架_1080x1920")


def p(*a):
    return os.path.join(ROOT, *a)


W, H = 1080, 1440
NAVY_TOP = (36, 92, 138)
NAVY_BOT = (18, 44, 68)
GOLD = (242, 200, 121)
WHITE = (255, 255, 255)
MUTED = (206, 222, 235)


def font(size, bold=False):
    name = "msyhbd.ttc" if bold else "msyh.ttc"
    return ImageFont.truetype("C:/Windows/Fonts/" + name, size)


def vgrad(w, h, top, bot):
    img = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(1, h - 1)
        c = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3))
        d.line([(0, y), (w, y)], fill=c)
    return img


def rounded(img, radius):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, img.size[0] - 1, img.size[1] - 1], radius=radius, fill=255)
    out = img.convert("RGBA")
    out.putalpha(mask)
    return out


def phone_card(path, width, radius=26):
    im = Image.open(path).convert("RGB")
    h = int(im.size[1] * width / im.size[0])
    im = im.resize((width, h), Image.LANCZOS)
    card = rounded(im, radius)
    # 浅色描边，让卡片从深底上浮起来
    border = Image.new("RGBA", (card.size[0] + 8, card.size[1] + 8), (0, 0, 0, 0))
    ImageDraw.Draw(border).rounded_rectangle(
        [0, 0, border.size[0] - 1, border.size[1] - 1], radius=radius + 4, fill=(255, 255, 255, 60)
    )
    border.alpha_composite(card, (4, 4))
    return border


canvas = vgrad(W, H, NAVY_TOP, NAVY_BOT).convert("RGBA")
d = ImageDraw.Draw(canvas)

# 标题区
d.text((72, 96), "阿三记账本", font=font(104, True), fill=WHITE)
d.text((76, 236), "合伙人分账 · 账号台账 · 数据只在本机", font=font(38), fill=GOLD)
d.text((76, 296), "华为应用市场 已上架 · 开源", font=font(34), fill=MUTED)

# 三张手机卡
specs = [
    ("01-首页记账.jpg", -26, 250),
    ("04-按类型查明细.jpg", 0, 292),
    ("07-账号台账.jpg", 26, 250),
]
card_w = 272
gap = 16
total = card_w * 3 + gap * 2
start_x = (W - total) // 2
base_y = 364

for i, (name, dy, _) in enumerate(specs):
    card = phone_card(os.path.join(SHOTS, name), card_w)
    x = start_x + i * (card_w + gap)
    y = base_y + dy
    # 阴影
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        [x + 6, y + 14, x + card.size[0] - 2, y + card.size[1] + 6], radius=32, fill=(0, 0, 0, 110)
    )
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(14)))
    canvas.alpha_composite(card, (x, y))

# 卖点
points = [
    ("记账一行搞定", "金额后空格写备注，自动落到当前视角的人"),
    ("出资、转账直接点", "不用翻抽屉，转账候选不会出现自己"),
    ("统计按类型查", "支出 / 收入 / 出资 / 转账，都能翻明细"),
]
y = 976
for title, desc in points:
    d.ellipse([76, y + 10, 100, y + 34], fill=GOLD)
    d.text((120, y), title, font=font(38, True), fill=WHITE)
    d.text((120, y + 50), desc, font=font(28), fill=MUTED)
    y += 112

# 底部 CTA
d.rounded_rectangle([72, 1338, 1008, 1404], radius=32, fill=GOLD)
d.text((136, 1352), "华为手机搜「阿三记账本」，源码在 Gitee / GitHub", font=font(30, True), fill=(26, 46, 62))

out = p("tu", "朋友圈", "阿三记账本-朋友圈-1080x1440-v2.png")
os.makedirs(os.path.dirname(out), exist_ok=True)
canvas.convert("RGB").save(out, quality=94)
print("saved", out, canvas.size)
