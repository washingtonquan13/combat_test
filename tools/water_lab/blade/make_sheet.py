"""LAB ONLY: contact sheets for Water Blade renders (copied from water_lab/wall).
    python -I make_sheet.py <dir>
Stills dirs: phases.tsv rows "<ms>\t<phase>" -> strip_<phase>.png (game row
on top, close row below) and sheet.png (all strips stacked).
Video dirs: moments.tsv rows "<frame>\t<label>" -> f<frame>.png, five per row.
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


def strip(cols, path):
    nrows = max(len(c[1]) for c in cols)
    h = H if nrows == 1 else H
    img = Image.new("RGB", (W * len(cols), LAB + nrows * h), (20, 20, 24))
    d = ImageDraw.Draw(img)
    for c, (label, files) in enumerate(cols):
        d.text((c * W + 8, 4), label, fill=(235, 235, 235), font=font)
        for r, f in enumerate(files):
            if f.exists():
                im = Image.open(f).convert("RGB")
                if im.height > im.width * 0.75:   # stacked video frame: two cells
                    im = im.resize((W, 2 * H), Image.LANCZOS)
                else:
                    im = im.resize((W, H), Image.LANCZOS)
                img.paste(im, (c * W, LAB + r * H))
    img.save(path)
    return img


if (out / "moments.tsv").exists():
    rows = [l.split("\t") for l in (out / "moments.tsv").read_text().splitlines() if l.strip()]
    cols = [(label, out / f"f{int(tag):04d}.png") for tag, label in rows]
    # single 16:9 frames, wrapped five to a row
    per = 5
    nr = (len(cols) + per - 1) // per
    img = Image.new("RGB", (W * min(per, len(cols)), nr * (LAB + H)), (20, 20, 24))
    d = ImageDraw.Draw(img)
    for i, (label, f) in enumerate(cols):
        x, y = (i % per) * W, (i // per) * (LAB + H)
        d.text((x + 8, y + 4), label, fill=(235, 235, 235), font=font)
        if f.exists():
            img.paste(Image.open(f).convert("RGB").resize((W, H), Image.LANCZOS), (x, y + LAB))
    img.save(out / "sheet.png")
    print("sheet", img.size)
else:
    rows = [l.split("\t") for l in (out / "phases.tsv").read_text().splitlines() if l.strip()]
    phases = {}
    for tag, ph in rows:
        phases.setdefault(ph, []).append(tag)
    strips = []
    for ph, tags in phases.items():
        cols = [(f"{ph} {int(t) / 1000:.2f} s", [out / f"{t}_game.png", out / f"{t}_close.png"]) for t in tags]
        strips.append(strip(cols, out / f"strip_{ph}.png"))
        print("strip", ph, strips[-1].size)
