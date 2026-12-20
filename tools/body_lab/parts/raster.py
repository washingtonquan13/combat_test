"""raster.py -- a plain numpy software rasteriser for looking at meshes: orthographic camera, flat grey faces, z-buffer."""
import numpy as np
from PIL import Image


def unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def render(V, Q, centre, view, size, px=600, aspect=1., grey=None, ss=2, up=(0, 0, 1)):
    """V, Q: quads.  centre: what the camera looks at.  view: direction from the subject to the camera.
    size: metres across the picture's height.  grey: per quad base grey (0..1), default .78.  Returns a PIL image."""
    f = unit(view)                                   # towards the camera
    r = unit(np.cross(up, f))
    u = np.cross(f, r)
    H, W = px * ss, int(px * aspect) * ss
    k = H / size
    P = V - centre
    x, y, d = P @ r * k + W / 2, -P @ u * k + H / 2, P @ f      # d: larger = nearer the camera
    T = np.r_[Q[:, [0, 1, 2]], Q[:, [0, 2, 3]]]
    g = np.full(len(Q), .78) if grey is None else np.asarray(grey, float)
    g = np.r_[g, g]
    n = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]])
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    light = unit(f + .45 * u + .35 * r)
    shade = g * (.28 + .72 * np.abs(n @ light))          # two-sided: some test meshes are not closed
    X, Y, D = x[T], y[T], d[T]
    x0, x1 = np.floor(X.min(1)).astype(int), np.floor(X.max(1)).astype(int)
    y0, y1 = np.floor(Y.min(1)).astype(int), np.floor(Y.max(1)).astype(int)
    ok = (x1 >= 0) & (x0 < W) & (y1 >= 0) & (y0 < H)
    s = np.maximum(x1 - x0, y1 - y0) + 1
    pix, dep, sh = [], [], []
    for size_ in np.unique(s[ok]):
        m = np.nonzero(ok & (s == size_))[0]
        ax, ay, bx, by, cx, cy = X[m, 0], Y[m, 0], X[m, 1], Y[m, 1], X[m, 2], Y[m, 2]
        area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
        good = np.abs(area) > 1e-12
        m, ax, ay, bx, by, cx, cy, area = (a[good] for a in (m, ax, ay, bx, by, cx, cy, area))
        for dy in range(size_):
            for dx in range(size_):
                qx, qy = x0[m] + dx, y0[m] + dy
                sx, sy = qx + .5, qy + .5
                w0 = ((bx - sx) * (cy - sy) - (by - sy) * (cx - sx)) / area
                w1 = ((cx - sx) * (ay - sy) - (cy - sy) * (ax - sx)) / area
                w2 = 1 - w0 - w1
                inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0) & (qx >= 0) & (qx < W) & (qy >= 0) & (qy < H)
                if inside.any():
                    t = m[inside]
                    pix.append(qy[inside] * W + qx[inside])
                    dep.append(w0[inside] * D[t, 0] + w1[inside] * D[t, 1] + w2[inside] * D[t, 2])
                    sh.append(shade[t])
    img = np.full(H * W, .93)
    if pix:
        pix, dep, sh = np.concatenate(pix), np.concatenate(dep), np.concatenate(sh)
        o = np.lexsort((-dep, pix))
        first = np.r_[True, pix[o][1:] != pix[o][:-1]]
        img[pix[o][first]] = sh[o][first]
    img = img.reshape(H, W)
    if ss > 1:
        img = img.reshape(H // ss, ss, W // ss, ss).mean((1, 3))
    return Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)).convert('RGB')
