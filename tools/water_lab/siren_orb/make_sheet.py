"""Lay out the Siren orb as sheet.png, one labelled column per moment.
    python -I make_sheet.py <dir>
<dir>/moments.tsv rows are either "<frame>\t<label>" (siren_orb_video.gd:
one row from f<frame>.png) or "<tag>\t<label>" (the old siren_orb_stills.gd:
two rows, <tag>_game.png and <tag>_close.png).
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

out = Path(sys.argv[1])
rows = [l.split("\t") for l in (out / "moments.tsv").read_text().splitlines() if l.strip()]
frames = all(tag.isdigit() for tag, _ in rows)
views = [""] if frames else ["game", "close"]
W, H, LAB, SIDE = 384, 216, 26, (0 if frames else 70)
sheet = Image.new("RGB", (SIDE + W * len(rows), LAB + len(views) * H), (20, 20, 24))
d = ImageDraw.Draw(sheet)
try:
    font = ImageFont.truetype("arial.ttf", 16)
except OSError:
    font = ImageFont.load_default()
for c, (tag, label) in enumerate(rows):
    d.text((SIDE + c * W + 8, 4), label, fill=(235, 235, 235), font=font)
    for r, view in enumerate(views):
        name = f"f{int(tag):04d}.png" if frames else f"{tag}_{view}.png"
        im = Image.open(out / name).convert("RGB").resize((W, H), Image.LANCZOS)
        sheet.paste(im, (SIDE + c * W, LAB + r * H))
if not frames:
    for r, view in enumerate(views):
        d.text((8, LAB + r * H + H // 2 - 8), view, fill=(235, 235, 235), font=font)
sheet.save(out / "sheet.png")
print("sheet", sheet.size)
