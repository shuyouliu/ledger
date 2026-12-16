# -*- coding: utf-8 -*-
"""生成 1080x1920 竖屏宣传片 v2：截图缩为手机卡片置于上部，字幕独立在下方，缓慢推近。

素材：tu/shot/上架_1080x1920 的真机图；编码：opencv mp4v（本机无 ffmpeg）。
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import cv2

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

W, H = 1080, 1920
FPS = 30
NAVY_TOP = (36, 92, 138)
NAVY_BOT = (16, 40, 62)
GOLD = (242, 200, 121)
WHITE = (255, 255, 255)
MUTED = (198, 216, 231)

CARD_W = 820                      # 卡片宽，高按 9:16 推得
CARD_H = int(CARD_W * 1920 / 1080)
CARD_Y = 110                       # 卡片顶
FADE = 12


def p(*a):
    return os.path.join(ROOT, *a)


def F(size, bold=True):
    return ImageFont.truetype("C:/Windows/Fonts/" + ("msyhbd.ttc" if bold else "msyh.ttc"), size)


def vgrad():
    img = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / (H - 1)
        d.line([(0, y), (W, y)], fill=tuple(int(NAVY_TOP[i] + (NAVY_BOT[i] - NAVY_TOP[i]) * t) for i in range(3)))
    return img


BASE = vgrad()


def center_text(d, y, text, font, fill):
    w = d.textlength(text, font=font)
    d.text(((W - w) / 2, y), text, font=font, fill=fill)


def make_card(path, radius=34):
    im = Image.open(path).convert("RGB").resize((CARD_W, CARD_H), Image.LANCZOS)
    mask = Image.new("L", (CARD_W, CARD_H), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, CARD_W - 1, CARD_H - 1], radius=radius, fill=255)
    card = im.convert("RGBA")
    card.putalpha(mask)
    # 1px 浅色内描边，让卡片在深底上有边界
    edge = Image.new("RGBA", (CARD_W, CARD_H), (0, 0, 0, 0))
    ImageDraw.Draw(edge).rounded_rectangle(
        [0, 0, CARD_W - 1, CARD_H - 1], radius=radius, outline=(255, 255, 255, 70), width=3
    )
    card.alpha_composite(edge)
    return card


def shadow_layer():
    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(sh)
    d.rounded_rectangle(
        [(W - CARD_W) // 2 + 8, CARD_Y + 18, (W + CARD_W) // 2 + 8, CARD_Y + CARD_H + 12],
        radius=44,
        fill=(0, 0, 0, 120),
    )
    return sh.filter(ImageFilter.GaussianBlur(18))


from PIL import ImageFilter  # noqa: E402


SHADOW = shadow_layer()


def compose_frame(card, scale, cap, foot):
    """把卡片按 scale 放大后居中放在 CARD_Y，再叠字幕。"""
    cw, ch = int(CARD_W * scale), int(CARD_H * scale)
    c = card.resize((cw, ch), Image.LANCZOS)
    x = (W - cw) // 2
    y = CARD_Y - (ch - CARD_H) // 2
    img = BASE.copy().convert("RGBA")
    img.alpha_composite(SHADOW)
    img.alpha_composite(c, (x, y))
    d = ImageDraw.Draw(img)
    lines = cap.split("\n")
    start = 1636 - (len(lines) - 1) * 34
    for i, ln in enumerate(lines):
        f = F(50) if i == 0 else F(40, False)
        col = WHITE if i == 0 else MUTED
        center_text(d, start + i * 66, ln, f, col)
    center_text(d, 1794, foot, F(26, False), (120, 152, 176))
    return img.convert("RGB")


def title_card():
    img = BASE.copy().convert("RGBA")
    d = ImageDraw.Draw(img)
    icon = Image.open(p("tu", "icon_agc_1024.png")).convert("RGB").resize((320, 320), Image.LANCZOS)
    mask = Image.new("L", (320, 320), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, 319, 319], radius=72, fill=255)
    img.paste(icon, ((W - 320) // 2, 520), mask)
    d2 = ImageDraw.Draw(img)
    center_text(d2, 906, "阿三记账本", F(116), WHITE)
    center_text(d2, 1052, "合伙人分账 · 账号台账", F(50, False), GOLD)
    center_text(d2, 1126, "数据只在本机，不注册不联网", F(42, False), MUTED)
    center_text(d2, 1794, "华为应用市场 · 开源", F(26, False), (120, 152, 176))
    return img.convert("RGB")


def end_card():
    img = BASE.copy().convert("RGBA")
    d = ImageDraw.Draw(img)
    icon = Image.open(p("tu", "icon_agc_1024.png")).convert("RGB").resize((220, 220), Image.LANCZOS)
    mask = Image.new("L", (220, 220), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, 219, 219], radius=50, fill=255)
    img.paste(icon, ((W - 220) // 2, 470), mask)
    d2 = ImageDraw.Draw(img)
    center_text(d2, 780, "华为应用市场", F(46, False), MUTED)
    center_text(d2, 848, "搜「阿三记账本」", F(94), WHITE)
    d2.rounded_rectangle([150, 1000, 930, 1082], radius=41, fill=GOLD)
    center_text(d2, 1016, "只支持华为 / 鸿蒙手机", F(42), (26, 46, 62))
    center_text(d2, 1160, "开源：Gitee / GitHub  shuyouliu/ledger", F(38, False), GOLD)
    center_text(d2, 1224, "整本备份与恢复 · 换手机不丢账", F(36, False), MUTED)
    center_text(d2, 1794, "华为应用市场 · 开源", F(26, False), (120, 152, 176))
    return img.convert("RGB")


SEGS = [
    ("01-首页记账.jpg", "合伙记账\n谁出资、谁花的，一眼看清", 6.0),
    ("02-直接切出资转账.jpg", "出资、转账直接点\n不用翻抽屉，转给不会是自己", 6.0),
    ("04-按类型查明细.jpg", "统计按类型查\n支出 / 收入 / 出资 / 转账都带备注", 6.0),
    ("07-账号台账.jpg", "账号台账\n短按看详情，长按直接复制密码", 6.0),
]

cards = [make_card(p("tu", "shot", "上架_1080x1920", s[0])) for s in SEGS]

out_path = p("tu", "视频", "阿三记账本-宣传-1080x1920.mp4")
os.makedirs(os.path.dirname(out_path), exist_ok=True)
vw = cv2.VideoWriter(out_path, cv2.VideoWriter_fourcc(*"mp4v"), FPS, (W, H))
if not vw.isOpened():
    raise SystemExit("VideoWriter 打不开")


def write(img):
    vw.write(cv2.cvtColor(np.array(img), cv2.COLOR_RGB2BGR))


title = title_card()
for i in range(int(4.0 * FPS)):
    write(title)

prev_last = title
for idx, (card, (_, cap, dur)) in enumerate(zip(cards, SEGS)):
    total = int(dur * FPS)
    last = None
    for f in range(total):
        prog = f / max(1, total - 1)
        frame = compose_frame(card, 1.0 + 0.035 * prog, cap, "阿三记账本 · 华为应用市场")
        if f < FADE and idx > 0:
            frame = Image.blend(prev_last, frame, f / FADE)
        write(frame)
        last = frame
    prev_last = last

end = end_card()
for i in range(int(5.0 * FPS)):
    write(end)

vw.release()
print("saved", out_path, "%.1f MB" % (os.path.getsize(out_path) / 1024 / 1024), "33 秒")
