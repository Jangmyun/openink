# Composes App Store screenshots: a pastel background, a headline and the
# screen in an iPad frame. Input: raw-<lang>-<slide>.png from capture.sh.
# Output: final-<lang>-<slide>.jpg (2732 × 2048).
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

O = sys.argv[1]
W, H = 2732, 2048
FONT = "/System/Library/Fonts/AppleSDGothicNeo.ttc"
slides = [
    ("1-library",  ("광고도, 구독도 없는 필기 노트", "Handwritten notes. No ads, no subscription."), ((250, 236, 190), (246, 226, 160))),
    ("2-pdf",      ("PDF 위에 바로 쓰고, 칠하고, 표시하세요", "Highlight and annotate any PDF."), ((214, 229, 252), (191, 214, 250))),
    ("3-shapes",   ("그리고 멈추면, 깔끔한 도형으로", "Draw and hold for clean shapes."), ((209, 241, 224), (184, 230, 205))),
    ("4-board",    ("끝없는 캔버스를 프레임으로 정리", "An endless canvas, organized in frames."), ((231, 222, 250), (214, 199, 247))),
    ("5-lab",      ("표와 그래프까지, 노트 하나에", "Tables, graphs and notes in one place."), ((253, 228, 214), (250, 210, 188))),
    ("6-settings", ("툴바는 내 손에 맞게", "Make the tool bar yours."), ((232, 234, 238), (215, 219, 226))),
]
INK = (28, 34, 52)

def gradient(top, bottom):
    img = Image.new("RGB", (W, H), top)
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / H
        d.line([(0, y), (W, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)))
    return img

def rounded(img, radius):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, img.size[0] - 1, img.size[1] - 1], radius, fill=255)
    out = Image.new("RGBA", img.size)
    out.paste(img, (0, 0), mask)
    return out

for lang_index, lang in enumerate(["ko", "en"]):
    for name, titles, colors in slides:
        canvas = gradient(*colors).convert("RGBA")
        draw = ImageDraw.Draw(canvas)
        title = titles[lang_index]
        size = 118
        font = ImageFont.truetype(FONT, size, index=6)
        while draw.textlength(title, font=font) > W - 260:
            size -= 4
            font = ImageFont.truetype(FONT, size, index=6)
        tw = draw.textlength(title, font=font)
        draw.text(((W - tw) / 2, 150), title, font=font, fill=INK)

        shot = Image.open(f"{O}/raw-{lang}-{name}.png").convert("RGB")
        shot = shot.crop((0, 58, shot.width, shot.height))          # drop the status bar
        screen_w = 2240
        screen_h = round(shot.height * screen_w / shot.width)
        shot = shot.resize((screen_w, screen_h), Image.LANCZOS)
        bezel = 34
        dev_w, dev_h = screen_w + 2 * bezel, screen_h + 2 * bezel
        x0, y0 = (W - dev_w) // 2, 400

        shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle([x0 + 10, y0 + 30, x0 + dev_w - 10, y0 + dev_h + 40], 90, fill=(20, 30, 60, 95))
        canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(45)))
        device = Image.new("RGBA", (dev_w, dev_h), (0, 0, 0, 0))
        ImageDraw.Draw(device).rounded_rectangle([0, 0, dev_w - 1, dev_h - 1], 88, fill=(24, 24, 27, 255))
        device.alpha_composite(rounded(shot, 56), (bezel, bezel))
        canvas.alpha_composite(device, (x0, y0))
        canvas.convert("RGB").save(f"{O}/final-{lang}-{name}.jpg", quality=90)
print("done")
