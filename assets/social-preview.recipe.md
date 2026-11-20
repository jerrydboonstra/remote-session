# Recipe: social-preview.png

- image: social-preview.png (1280x640, GitHub's social preview)
- kind: edit
- made: 2026-11-19, rebuilt for the new logo 2026-11-20, with Pillow (no image generation: text set beside the logo)
- inputs:
  - logo.png sha256 4d21c32f6e03cfbba078fda78f2efbbecabadd1ad2acbaed278f1d26186bd876

## Steps

A 1280x640 canvas in the logo's own background colour (read from its corner). logo.png scaled to 560 wide and pasted at x=40, centred vertically. "remote-session" in Iowan Old Style Bold (ships with macOS), sized to fit 560 px from x=640, so its right edge keeps about the logo's margin; under it the pitch in Iowan Old Style Roman, 40 px, on three lines. The script is the block below (no make_card.py file is kept): write it to a temporary file and run it from this folder with Pillow, `python3 /tmp/make_card.py logo.png social-preview.png`. The output is byte-identical only with the same Pillow (13.0.0 here) and font file; another version can differ in the text's pixels.

```python
# Builds social-preview.png (1280x640) from logo.png: the logo left, the name and a one-line pitch right,
# set in Iowan Old Style, a font that ships with macOS. Run from this folder.
from PIL import Image, ImageDraw, ImageFont
W, H = 1280, 640
FONT = "/System/Library/Fonts/Supplemental/Iowan Old Style.ttc"
import sys
src = sys.argv[1] if len(sys.argv) > 1 else "logo.png"
out = sys.argv[2] if len(sys.argv) > 2 else "social-preview.png"
logo = Image.open(src).convert("RGB")
side = 560
logo = logo.resize((side, round(logo.height * side / logo.width)), Image.LANCZOS)
BG = logo.getpixel((5, 5))
lum = sum(BG) / 3
INK = (0x22, 0x22, 0x26) if lum > 128 else (0xF2, 0xF0, 0xEA)
SUB = (0x55, 0x55, 0x5C) if lum > 128 else (0xC8, 0xC6, 0xC0)
canvas = Image.new("RGB", (W, H), BG)
canvas.paste(logo, (40, (H - logo.height) // 2))
d = ImageDraw.Draw(canvas)
x, maxw = 640, 560   # title right edge at most x+560 = 1200, an 80px margin like the logo's left
def fit(text, idx, start, limit):
    size = start
    while True:
        f = ImageFont.truetype(FONT, size, index=idx)
        l, t, r, b = d.textbbox((0, 0), text, font=f)
        if r - l <= limit: return f, (l, t, r, b)
        size -= 2
name_f, nb = fit("remote-session", 1, 120, maxw)   # index 1: bold in the collection, checked below
lines = ["Start, message, watch and stop", "a Claude Code session on", "a second machine."]
sub_f = ImageFont.truetype(FONT, 40, index=0)
lh = 52
nh = nb[3] - nb[1]
total = nh + 36 + lh * len(lines)
y = (H - total) // 2
d.text((x - nb[0], y - nb[1]), "remote-session", font=name_f, fill=INK)
y += nh + 36
for ln in lines:
    d.text((x, y), ln, font=sub_f, fill=SUB); y += lh
canvas.save(out)
print("bg", BG, "name size", name_f.size, [ImageFont.truetype(FONT, 20, index=i).getname() for i in range(4)])
```
