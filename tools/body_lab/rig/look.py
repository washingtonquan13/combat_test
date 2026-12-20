"""look.py a,b -- stack close-up sheets into rig_test/look.png at a readable size."""
import os, sys
from PIL import Image
O = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'reports', 'body_lab', 'rig_test')
ims = [Image.open(f'{O}/{n}.png') for n in sys.argv[1].split(',')]
ims = [a.resize((1800, a.height * 1800 // a.width)) for a in ims]
S = Image.new('RGB', (1800, sum(a.height for a in ims)))
y = 0
for a in ims:
    S.paste(a, (0, y))
    y += a.height
S.save(f'{O}/look.png')
