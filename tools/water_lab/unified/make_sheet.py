"""LAB ONLY: contact sheet for unified_stills.gd renders.
    python -I make_sheet.py <dir>
-> sheet_orb.png, sheet_hydro.png (time-labelled grids, 5 across).
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

out = Path(sys.argv[1])
W, H, LAB, COLS = 448, 252, 22, 5
try:
    font = ImageFont.truetype("arial.ttf", 15)
except OSError:
    font = ImageFont.load_default()
for cam in ("orb", "hydro"):
    files = sorted(out.glob(f"*_{cam}.png"))
    rows = (len(files) + COLS - 1) // COLS
    img = Image.new("RGB", (W * COLS, rows * (H + LAB)), (20, 20, 24))
    d = ImageDraw.Draw(img)
    for i, f in enumerate(files):
        x, y = (i % COLS) * W, (i // COLS) * (H + LAB)
        d.text((x + 6, y + 3), f"{int(f.name[:4]) / 1000:.2f} s", fill=(235, 235, 235), font=font)
        img.paste(Image.open(f).convert("RGB").resize((W, H), Image.LANCZOS), (x, y + LAB))
    img.save(out / f"sheet_{cam}.png")
    print(f"sheet_{cam}.png", img.size)
