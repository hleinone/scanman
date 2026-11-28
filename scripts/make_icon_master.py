# Builds Resources/AppIcon-1024.png from the Gemini v7-1 image:
# softens the face (edge-preserving blur inside a face mask), then cuts the
# macOS rounded-square tile with a soft shadow. Usage: make_icon_master.py in.jpg out.png
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

src = Image.open(sys.argv[1]).convert("RGB")
a = np.asarray(src).astype(np.float32)
gray = a @ np.array([0.299, 0.587, 0.114], dtype=np.float32)

# Selective blur: Gaussian (sigma 4) over neighbours whose brightness is within 12%.
sigma, r, thr = 4.0, 12, 0.12 * 255
H, W = gray.shape
pad = lambda x: np.pad(x, ((r, r), (r, r)) + ((0, 0),) * (x.ndim - 2), mode="edge")
pa, pg = pad(a), pad(gray)
acc = np.zeros_like(a); wsum = np.zeros_like(gray)
for dy in range(-r, r + 1):
    for dx in range(-r, r + 1):
        g = np.exp(-(dx * dx + dy * dy) / (2 * sigma * sigma))
        if g < 1e-3:
            continue
        ng = pg[r + dy:r + dy + H, r + dx:r + dx + W]
        w = g * (np.abs(ng - gray) < thr)
        acc += pa[r + dy:r + dy + H, r + dx:r + dx + W] * w[..., None]
        wsum += w
soft = acc / wsum[..., None]

m = Image.new("L", (1024, 1024), 0)
d = ImageDraw.Draw(m)
d.ellipse((512 - 150, 470 - 130, 512 + 150, 470 + 130), fill=255)
d.ellipse((512 - 105, 600 - 85, 512 + 105, 600 + 85), fill=255)
m = np.asarray(m.filter(ImageFilter.GaussianBlur(18))).astype(np.float32)[..., None] / 255
img = Image.fromarray(np.clip(a * (1 - m) + soft * m + 0.5, 0, 255).astype(np.uint8))

S = 777
tile = img.crop((123, 128, 123 + S, 128 + S)).resize((824, 824), Image.LANCZOS)
SS = 4
mask = Image.new("L", (824 * SS, 824 * SS), 0)
ImageDraw.Draw(mask).rounded_rectangle((4 * SS, 4 * SS, 820 * SS, 820 * SS), radius=182 * SS, fill=255)
mask = mask.resize((824, 824), Image.LANCZOS)
canvas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
sh = Image.new("L", (1024, 1024), 0); sh.paste(mask, (100, 112))
sh = sh.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.30))
shadow = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0)); shadow.putalpha(sh)
canvas = Image.alpha_composite(canvas, shadow)
t = tile.convert("RGBA"); t.putalpha(mask)
layer = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0)); layer.paste(t, (100, 100), t)
Image.alpha_composite(canvas, layer).save(sys.argv[2])
