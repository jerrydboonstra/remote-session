# Recipe: social-preview.png

- image: social-preview.png (1280x640, GitHub's social preview) and social-preview-light.png (the same card on white)
- kind: edit
- made: 2026-11-19, rebuilt for the new logo 2026-11-20 and set in Zilla Slab 2026-11-28, with Pillow (no image generation: text set beside the logo)
- inputs:
  - logo.png sha256 4d21c32f6e03cfbba078fda78f2efbbecabadd1ad2acbaed278f1d26186bd876
  - logo-light.png sha256 f362fc233c06e607593bc785dedbbc62144734f3b150a028af33e2b25804842b
  - fonts/ZillaSlab-Bold.ttf sha256 4ec3a04a4eef37074b42ef542e4d874e13646668cfe65256e0bf100441cf8719
  - fonts/ZillaSlab-Medium.ttf sha256 d344b0f60cd5fb2d34c4168d2811ba684163e5665e20cccbcfb6ac822d84a500
- font licence: Zilla Slab, SIL Open Font License 1.1 (fonts/ZillaSlab-LICENSE.txt), from github.com/google/fonts, ofl/zillaslab

## Steps

Two 1280x640 canvases. Dark: the logo's own background colour (read from its corner), logo.png scaled to 560 wide and pasted at x=40, centred vertically. Light: white, logo-light.png cropped to the glasses (its file has wide empty margins), scaled to 506 wide and set at x=63, centred, where the dark card has them. "remote-session" in Zilla Slab Bold, sized to fit 560 px from x=640, so its right edge keeps about the logo's margin; under it the pitch in Zilla Slab Medium, 40 px, on three lines. The script prints each card's text-to-background contrast ratios and stops with an error, saving nothing for that card, when one is under 4.5. The script is the block below (no make_card.py file is kept): write it to a temporary file and run it from this folder with Pillow, `python3 /tmp/make_card.py`. The output is byte-identical only with the same Pillow (13.0.0 here); another version can differ in the text's pixels. social-preview.png is the one uploaded in the repository's settings.

```python
# Builds social-preview.png and social-preview-light.png (1280x640): the logo left, the name and a one-line pitch right,
# set in Zilla Slab (fonts/, SIL OFL 1.1). Run from this folder.
import sys
from PIL import Image, ImageDraw, ImageFont
W, H = 1280, 640
NAME_FONT, PITCH_FONT = "fonts/ZillaSlab-Bold.ttf", "fonts/ZillaSlab-Medium.ttf"
LINES = ["Start, message, watch and stop", "a Claude Code session on", "a second machine."]
x, maxw = 640, 560   # title right edge at most x+560 = 1200, an 80px margin like the logo's left

def luminance(c):
    parts = [v / 255 for v in c[:3]]
    r, g, b = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in parts]
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

def contrast(a, b):
    hi, lo = sorted((luminance(a), luminance(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)

def card(mode, out):
    canvas = Image.new("RGB", (W, H), (255, 255, 255))
    if mode == "dark":
        logo = Image.open("logo.png").convert("RGB")
        bg = logo.getpixel((5, 5))
        ink, sub = (0xF2, 0xF0, 0xEA), (0xC8, 0xC6, 0xC0)
        canvas.paste(bg, (0, 0, W, H))
        logo = logo.resize((560, round(logo.height * 560 / logo.width)), Image.LANCZOS)
        canvas.paste(logo, (40, (H - logo.height) // 2))
    else:
        logo = Image.open("logo-light.png").convert("RGBA")
        bg = (255, 255, 255)
        ink, sub = (0x22, 0x22, 0x26), (0x55, 0x55, 0x5C)
        logo = logo.crop(logo.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox())
        logo = logo.resize((506, round(logo.height * 506 / logo.width)), Image.LANCZOS)
        canvas.paste(logo, (63, H // 2 - logo.height // 2), logo)
    ratios = {"name": contrast(ink, bg), "pitch": contrast(sub, bg)}
    print(out, "contrast", {k: round(v, 1) for k, v in ratios.items()})
    if min(ratios.values()) < 4.5:
        sys.exit(f"{out}: text contrast under 4.5")

    d = ImageDraw.Draw(canvas)
    size = 120
    while True:
        name_f = ImageFont.truetype(NAME_FONT, size)
        nb = d.textbbox((0, 0), "remote-session", font=name_f)
        if nb[2] - nb[0] <= maxw: break
        size -= 2
    psize = 40
    while True:
        sub_f = ImageFont.truetype(PITCH_FONT, psize)
        boxes = [d.textbbox((0, 0), ln, font=sub_f) for ln in LINES]
        if max(r - l for l, _, r, _ in boxes) <= maxw: break
        psize -= 1
    lh = 52
    nh = nb[3] - nb[1]
    y = (H - (nh + 36 + lh * len(LINES))) // 2
    d.text((x - nb[0], y - nb[1]), "remote-session", font=name_f, fill=ink)
    y += nh + 36
    for ln in LINES:
        d.text((x, y), ln, font=sub_f, fill=sub); y += lh
    canvas.save(out)
    print(out, "name size", size, "pitch size", psize)

card("dark", "social-preview.png")
card("light", "social-preview-light.png")
```
