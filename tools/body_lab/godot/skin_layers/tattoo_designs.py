"""tattoo_designs.py OUT_DIR -- draws our own simple tattoo designs as pictures whose alpha is the ink: vine.png and bands.png."""
import math, os, sys
from PIL import Image, ImageDraw
INK = (30, 36, 40)                                                          # healed black ink is a soft blue-grey black, never pure black


def save(mask, path, scale):
    mask = mask.resize((mask.width // scale, mask.height // scale), Image.LANCZOS)
    out = Image.new('RGBA', mask.size, INK + (0,)); out.putalpha(mask); out.save(path); print(path, out.size)


def vine(path, w=1000, h=1700, k=3):
    im = Image.new('L', (w * k, h * k)); d = ImageDraw.Draw(im)
    at = lambda t: (w * (.5 + .17 * math.sin(t * 7.4 + .3) * (1 - .35 * t)), h * (.965 - .86 * t))

    def heading(t):
        (a, b), (c, e) = at(t - .004), at(t + .004); return math.atan2(e - b, c - a)

    def dot(x, y, r, tone=255):
        d.ellipse([(x - r) * k, (y - r) * k, (x + r) * k, (y + r) * k], fill=tone)

    def leaf(x, y, a, size):
        """A pointed leaf, solid on one half and open on the other with fine veins, so it does not read as a blob."""
        c, s = math.cos(a), math.sin(a); put = lambda u, v: ((x + (u * c - v * s) * size) * k, (y + (u * s + v * c) * size) * k)
        half = lambda u: .27 * math.sin(math.pi * u ** .8) * (1 - .25 * u); bow = lambda u: .10 * math.sin(math.pi * u)
        us = [i / 40 for i in range(41)]; rib = [put(u, bow(u)) for u in us]
        up = [put(u, bow(u) + half(u)) for u in us]; low = [put(u, bow(u) - half(u)) for u in us]
        d.polygon(up + rib[::-1], fill=255); d.line(low, fill=255, width=int(8 * k), joint='curve'); d.line(rib, fill=255, width=int(7 * k), joint='curve')
        for u in (.25, .4, .55, .7):
            d.line([put(u, bow(u)), put(u + .10, bow(u + .1) - half(u + .1) * .72)], fill=255, width=int(5 * k))

    def curl(x, y, a, size, way):
        for i in range(160):
            t = i / 159; dot(x, y, 4.6 - 2 * t); a += way * (.015 + .075 * t * t); x += math.cos(a) * size / 95; y += math.sin(a) * size / 95
        dot(x, y, 8)
    for i in range(2400):
        t = i / 2399; dot(*at(t), 9.5 - 6 * t)
    for n, t in enumerate((.07, .19, .31, .43, .55, .67, .78, .88)):
        side = 1 if n % 2 else -1; x, y = at(t); a = heading(t); leaf(x, y, a + side * .95, 250 * (1 - .5 * t))
        if n in (2, 4, 6):
            curl(x, y, a - side * .75, 190 * (1 - .35 * t), -side)
    leaf(*at(1), heading(.99), 120); save(im, path, k)


def bands(path, w=4000, h=1700, k=2):
    """Runs exactly once round a limb: every repeat divides the width, so the ends meet."""
    im = Image.new('L', (w * k, h * k)); d = ImageDraw.Draw(im); R = lambda a, b: d.rectangle([0, a * k, w * k, b * k], fill=255)
    P = lambda pts: d.polygon([(x * k, y * k) for x, y in pts], fill=255)
    R(60, 230); R(275, 295)
    n = 20; s = w / n
    for i in range(n):
        P([(i * s, 560), ((i + .5) * s, 350), ((i + 1) * s, 560)]); x = (i + .5) * s
        d.polygon([(a * k, b * k) for a, b in ((x - 32, 535), (x, 470), (x + 32, 535))], fill=0)
        P([((i - .5) * s, 600), (i * s, 700), ((i + .5) * s, 600), (i * s, 650)])
        if i == 0:
            P([(w - .5 * s, 600), (w, 700), (w, 650)])
    R(760, 780)
    m = 40; s = w / m
    for i in range(m):
        x = (i + .5) * s; d.ellipse([(x - 17) * k, 828 * k, (x + 17) * k, 862 * k], fill=255)
    R(910, 930); R(975, 1230); R(1275, 1295)
    n = 10; s = w / n
    for i in range(n):
        x = (i + .5) * s; d.polygon([(a * k, b * k) for a, b in ((x - 130, 1102), (x, 1025), (x + 130, 1102), (x, 1180))], fill=0)
        P([(x - 62, 1102), (x, 1065), (x + 62, 1102), (x, 1140)])
    n = 80; s = w / n
    for i in range(n):
        x = (i + .5) * s; d.line([(x * k, 1340 * k), (x * k, (1430 + 90 * (i % 2)) * k)], fill=255, width=11 * k)
    save(im, path, k)


os.makedirs(sys.argv[1], exist_ok=True); vine(sys.argv[1] + '/vine.png'); bands(sys.argv[1] + '/bands.png')
