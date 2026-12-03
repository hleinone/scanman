# Makes a synthetic "scan" with made-up Finnish text and its line boxes (normalized, top-left origin).
import json
from PIL import Image, ImageDraw, ImageFont, ImageFilter
W, H = 2480, 3508  # A4 at 300 dpi
img = Image.new("L", (W, H), 245)
d = ImageDraw.Draw(img)
font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf", 46)
head = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf", 64)
lines = [
    ("Kalastusseuran vuosikokous", head),
    ("Hämeenlinnassa 14.3.1987", font),
    ("", None),
    ("Kokouksessa käsiteltiin seuran jäsenmaksuja, kevään", font),
    ("talkoita ja uuden veneen hankintaa. Päätettiin, että", font),
    ("vene ostetaan yhteisvaroin ja sen säilytyspaikaksi", font),
    ("tulee rannan vaja. Äänestyksessä ehdotus hyväksyttiin", font),
    ("äänin 12–3. Seuraava kokous pidetään syyskuussa.", font),
    ("", None),
    ("Pöytäkirjan vakuudeksi: sihteeri Öhman", font),
]
out = []
y = 300
for text, f in lines:
    if not text:
        y += 60; continue
    x = 250
    l, t, r, b = d.textbbox((x, y), text, font=f)
    d.text((x, y), text, font=f, fill=20)
    out.append({"text": text, "box": [l / W, t / H, (r - l) / W, (b - t) / H]})
    y += int((b - t) * 1.9)
img = img.rotate(0.4, fillcolor=245).filter(ImageFilter.GaussianBlur(0.6))
img.save("scan.png")
json.dump({"width_mm": 210, "height_mm": 297, "lines": out}, open("lines.json", "w"), ensure_ascii=False, indent=1)
print(len(out), "lines")
