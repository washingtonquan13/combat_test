"""eyes.py BODY SIZE [COLOUR] -- paints the eyeball sheet (both eyes share it): white with fine veins, iris, pupil. Worked out on the ball itself.
eyes.py parts SIZE -- the two pictures the Godot eye shader uses instead: the white alone, and one iris disc per colour. No pupil: the shader draws it."""
import os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import distance_transform_edt
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'rig'))
from build import get
from paint import sheet, noise, step, unit, OUT
IRIS = {'brown': ((.085, .032, .012), (.23, .10, .035)), 'hazel': ((.10, .065, .022), (.26, .15, .05)), 'blue': ((.06, .13, .20), (.22, .33, .40)), 'green': ((.06, .10, .05), (.24, .26, .12))}
SIZE, PUPIL = 5.9, 1.9                                           # radii in millimetres


def threads(S, seed=4):
    """0..1 picture of fine branching blood vessels: each wanders in from the back of the ball, thins out and forks; densest toward the two corners."""
    rng = np.random.default_rng(seed); Z = 2 * S; im = Image.new('L', (Z, Z)); d = ImageDraw.Draw(im)
    def grow(p, way, wide, left):
        bend = 0.
        while left > 0:
            far = np.hypot(*p)
            if far < .36: return
            bend = .8 * bend + rng.normal(0, .07); home = np.arctan2(-p[1], -p[0])
            way += bend + .16 * np.sin(home - way); n = p + .012 * np.array([np.cos(way), np.sin(way)])
            a, b = [tuple((q * [1, -1] + 1) * S) for q in (p, n)]
            d.line([a, b], fill=int(255 * min(1, .35 + wide * .22)), width=max(1, round(wide * S / 512)))
            if rng.random() < .075: grow(n, way + rng.choice([-1, 1]) * rng.uniform(.4, .9), wide * .65, left * rng.uniform(.4, .8))
            p, wide, left = n, wide * .982, left - .012
    for k in range(64):
        t = rng.choice([0, np.pi]) + rng.normal(0, .55) if k < 46 else rng.uniform(0, 2 * np.pi)
        grow(.88 * np.array([np.cos(t), np.sin(t)]), t + np.pi + rng.normal(0, .4), rng.uniform(.9, 2.4), rng.uniform(.30, .75))
    return np.asarray(im.filter(ImageFilter.GaussianBlur(S / 700)).resize((S, S), Image.LANCZOS), float).ravel() / 255


def whites(P, r, ring):
    # the white: warm, pinker toward the back and corners, with branching red threads
    side = step(r, 7, 17)
    white = np.array([.70, .655, .60]) * (1 - np.outer(side, [.10, .28, .30]))
    wob = P + np.stack([noise(P, .006, 700 + k, 3) for k in range(3)], 1) * .0011
    q = np.stack([ring[:, 0] * .010, ring[:, 1] * .010, r * .0006], 1) + (wob - P)      # long threads running in from the edges
    vein = sum(g * np.exp(-(noise(q, s, sd) / w) ** 2) * step(noise(P, .006, sd + 1), b, b + 1) for s, sd, w, g, b in ((.0022, 710, .035, .5, -.2), (.0013, 720, .05, .3, -.1)))
    white *= 1 - np.outer(vein * step(r, 7, 13), [.10, .48, .46])
    return white


def irises(ring, t, colour):
    # the iris: fibres run from the pupil outward, with a paler ragged collar and a dark outer band
    f = lambda across, along, sd: noise(np.stack([ring[:, 0], ring[:, 1], t * along], 1) / across, 1., sd, 2)
    fibre = .5 + .30 * f(.035, .05, 730) + .22 * f(.09, .10, 735)
    collar = np.exp(-((t - .30 - .05 * f(.12, .01, 740)) / .10) ** 2)
    dark, lite = [np.array(x) for x in IRIS[colour]]
    mixv = np.clip(fibre * (.75 + .35 * (1 - t)) + .28 * collar - .25 * step(t, .72, 1), 0, 1.3)
    iris = dark + (lite - dark) * mixv[:, None]
    iris *= (1 - .55 * step(t, .80, 1.0) - .35 * (1 - step(t, .0, .12)))[:, None]
    return iris


def save(A, name):
    A = np.where(A <= .0031308, A * 12.92, 1.055 * np.maximum(A, 1e-9) ** (1 / 2.4) - .055)
    Image.fromarray((np.clip(A, 0, 1) * 255 + .5).astype(np.uint8)).save(f'{OUT}/{name}.png')


def parts(S):
    """White: straight-ahead in the middle, 90 degrees at the edge. Iris: pupil edge at a quarter of the way out, outer rim at 1."""
    y, x = np.mgrid[:S, :S]; x, y = (x.ravel() + .5) / S * 2 - 1, 1 - (y.ravel() + .5) / S * 2
    far = np.maximum(np.hypot(x, y), 1e-6); ring = np.stack([x, y], 1) / far[:, None]
    a = np.minimum(far, 1.15) * np.pi / 2; R = .0125
    P = R * np.stack([ring[:, 0] * np.sin(a), -np.cos(a), ring[:, 1] * np.sin(a)], 1)
    side = step(far, .42, 1.); white = np.array([.70, .655, .60]) * (1 - np.outer(side, [.10, .26, .28]))
    save((white * (1 - np.outer(threads(S), [.16, .62, .60]))).reshape(S, S, 3), 'eye_white')
    for c in IRIS: save(irises(ring, np.clip((far - .25) / .75, 0, 1.2), c).reshape(S, S, 3), 'eye_iris_' + c)


def paint(body, S, colour):
    rig = get(body); uv = np.load(OUT + '/uv.npy').astype(float)
    keep = (np.floor(uv.mean(1)[:, 0]) == 4) & (rig.V[rig.Q][:, :, 0].mean(1) > 0)
    uv[~keep] = -5
    tri, ba, C, _ = sheet(rig, uv, 4, S)
    on = tri >= 0; c, (u, v) = C[tri[on]], ba[on].T
    P = (rig.V[c[:, 0]].T * (1 - u - v) + rig.V[c[:, 1]].T * u + rig.V[c[:, 2]].T * v).T
    ball = rig.V[np.unique(rig.Q[keep])]
    mid = (ball.min(0) + ball.max(0)) / 2; R = np.ptp(ball[:, 0]) / 2
    mid[1] = ball[:, 1].max() - R
    D = unit(P - mid)
    r = R * 1000 * np.arccos(np.clip(-D[:, 1], -1, 1))           # millimetres from the middle of the pupil, along the ball
    a = np.arctan2(D[:, 2], D[:, 0]); ring = np.stack([np.cos(a), np.sin(a)], 1)
    white = whites(P, r, ring)
    iris = irises(ring, np.clip((r - PUPIL) / (SIZE - PUPIL), 0, 1), colour)
    f = lambda across, along, sd: noise(np.stack([ring[:, 0], ring[:, 1], 0 * r], 1) / across, 1., sd, 2)
    edge = step(r + .05 * f(.2, .01, 745), SIZE - .30, SIZE + .25)
    col = iris * (1 - edge)[:, None] + white * edge[:, None]
    col *= (1 - .985 * (1 - step(r + .025 * f(.15, .01, 750), PUPIL - .12, PUPIL + .12)))[:, None]
    near = distance_transform_edt(~on, return_distances=False, return_indices=True)
    A = np.zeros((S, S, 3)); A[on] = col; A = A[near[0], near[1]]
    save(A, f'{body}_4_colour_{colour}')
    print('ball radius mm', round(R * 1000, 2), 'middle', mid.round(4), 'front', ball[:, 1].min().round(4))


if sys.argv[1] == 'parts': parts(int(sys.argv[2]))
else: paint(sys.argv[1], int(sys.argv[2]), sys.argv[3] if len(sys.argv) > 3 else 'brown')
