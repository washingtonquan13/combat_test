"""sheet.py OUT.png COLUMNS a.png b.png ..."""
import sys
from PIL import Image
out, c, *fs = sys.argv[1:]
c = int(c)
im = [Image.open(f).convert('RGB') for f in fs]
w, h = max(i.width for i in im), max(i.height for i in im)
o = Image.new('RGB', (c * w, -(-len(im) // c) * h), (238, 238, 238))
for k, i in enumerate(im):
    o.paste(i, (k % c * w + (w - i.width) // 2, k // c * h + (h - i.height) // 2))
o.save(out)
