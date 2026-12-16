"""LAB ONLY: tiles the Hydrosphere stills into sheet.png.
Rows: game camera, close camera. Columns: lifecycle moments, labelled with their time.
    python make_sheet.py <stills_dir>
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

MOMENTS = [0.25, 0.6, 1.2, 1.6, 1.85, 3.0, 4.75, 5.4]
NOTES = {0.25: "travel", 0.6: "arrival", 1.2: "idle", 1.6: "nova 1", 1.85: "nova 1",
         3.0: "nova 2 end", 4.75: "end", 5.4: "fade out"}
VIEWS = ["game", "close"]
TW, TH, HEAD = 480, 270, 26

src = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
sheet = Image.new("RGB", (TW * len(MOMENTS) + 70, (TH + HEAD) * len(VIEWS)), (20, 20, 20))
draw = ImageDraw.Draw(sheet)
try:
    font = ImageFont.truetype("arial.ttf", 18)
except OSError:
    font = ImageFont.load_default()
for r, view in enumerate(VIEWS):
    y = r * (TH + HEAD)
    draw.text((6, y + HEAD + TH // 2 - 10), view, fill=(230, 230, 230), font=font)
    for c, t in enumerate(MOMENTS):
        x = 70 + c * TW
        draw.text((x + 6, y + 4), "t = %.2f s  %s" % (t, NOTES[t]), fill=(230, 230, 230), font=font)
        im = Image.open(src / ("still_%.2f_%s.png" % (t, view))).convert("RGB").resize((TW, TH), Image.LANCZOS)
        sheet.paste(im, (x, y + HEAD))
sheet.save(src / "sheet.png")
print("sheet", sheet.size)
