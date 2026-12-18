"""LAB ONLY: contact sheet for water bolt renders.
    python -I make_sheet.py <dir>
Video dirs: moments.tsv rows "<frame>\t<label>" -> f<frame>.png, one row.
Stills dirs (no moments.tsv): every <ms>_game.png / <ms>_close.png, two rows.
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

out = Path(sys.argv[1])
W, H, LAB = 384, 216, 26
try:
    font = ImageFont.truetype("arial.ttf", 16)
except OSError:
    font = ImageFont.load_default()
if (out / "moments.tsv").exists():
    rows = [l.split("\t") for l in (out / "moments.tsv").read_text().splitlines() if l.strip()]
    cols = [(label, [out / f"f{int(tag):04d}.png"]) for tag, label in rows]
else:
    tags = sorted({p.name.split("_")[0] for p in out.glob("*_game.png")})
    cols = [(f"{int(t) / 1000:.2f} s", [out / f"{t}_game.png", out / f"{t}_close.png"]) for t in tags]
nrows = max(len(c[1]) for c in cols)
sheet = Image.new("RGB", (W * len(cols), LAB + nrows * H), (20, 20, 24))
d = ImageDraw.Draw(sheet)
for c, (label, files) in enumerate(cols):
    d.text((c * W + 8, 4), label, fill=(235, 235, 235), font=font)
    for r, f in enumerate(files):
        if f.exists():
            sheet.paste(Image.open(f).convert("RGB").resize((W, H), Image.LANCZOS), (c * W, LAB + r * H))
sheet.save(out / "sheet.png")
print("sheet", sheet.size)
