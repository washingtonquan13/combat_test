"""Draws burning ground's tiling texture: assets/vfx/fire/char_tile.png.

Data, not colour; fire_ground_film.gdshader reads each channel:
  R  how burnt, at small scale: mottling that breaks up the char so the
     ground under it still shows in places.
  G  ash: separate soft grey patches, a few tens of cm across.
  B  ember edges: the rims of crust plates (Voronoi cell borders, warped),
     kept only in short pieces, so lit they read as short glowing edges
     with dark gaps, never long connected cracks.
Everything is periodic, so the tile repeats seamlessly. RGB only: a PNG
alpha would be bled into by the importer's alpha-border fix.

    python tools/vfx/make_char_texture.py [--seed N] [--size 512]
"""
import argparse
import os

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree

## Crust plates per tile (the shader spreads a tile over 3 m).
PLATES = 260


def periodic_noise(rng, size, scale):
	"""Smooth tiling noise in 0..1: white noise low-passed in frequency space."""
	white = rng.standard_normal((size, size))
	f = np.fft.fftfreq(size)
	radius = np.sqrt(f[:, None] ** 2 + f[None, :] ** 2)
	smooth = np.real(np.fft.ifft2(np.fft.fft2(white) * np.exp(-(radius * scale) ** 2)))
	return (smooth - smooth.min()) / (smooth.max() - smooth.min())


def smoothstep(a, b, x):
	t = np.clip((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


def plate_edges(rng, size):
	"""Distance to the nearest plate border, in pixels, warped so the plates
	aren't straight-sided polygons. Seeds are copied to the 9 wrap offsets,
	so borders cross the tile's edge unbroken."""
	seeds = rng.random((PLATES, 2)) * size
	tiled = np.concatenate([seeds + np.array([ox, oy]) * size for ox in (-1, 0, 1) for oy in (-1, 0, 1)])
	tree = cKDTree(tiled)
	y, x = np.mgrid[0:size, 0:size].astype(np.float64)
	warp = 0.035 * size
	x = x + (periodic_noise(rng, size, 40.0) - 0.5) * warp
	y = y + (periodic_noise(rng, size, 40.0) - 0.5) * warp
	d, _ = tree.query(np.stack([x.ravel(), y.ravel()], axis=1), k=2)
	return ((d[:, 1] - d[:, 0]) * 0.5).reshape(size, size)


def main():
	parser = argparse.ArgumentParser()
	parser.add_argument("--seed", type=int, default=7)
	parser.add_argument("--size", type=int, default=512)
	parser.add_argument("--out", default=os.path.join("assets", "vfx", "fire", "char_tile.png"))
	args = parser.parse_args()
	rng = np.random.default_rng(args.seed)
	size = args.size

	burnt = periodic_noise(rng, size, 40.0) * 0.5 + periodic_noise(rng, size, 12.0) * 0.3 + periodic_noise(rng, size, 4.0) * 0.2
	burnt = smoothstep(0.2, 0.8, burnt)

	ash_shape = periodic_noise(rng, size, 70.0) * 0.7 + periodic_noise(rng, size, 10.0) * 0.3
	ash = smoothstep(0.6, 0.75, ash_shape)

	border = plate_edges(rng, size)
	line = 1.0 - smoothstep(0.6, 2.2, border)
	# Short pieces only: a fine noise switches the border on and off along
	# its length, and a second varies how bright each piece burns.
	pieces = smoothstep(0.52, 0.62, periodic_noise(rng, size, 28.0))
	strength = 0.45 + 0.55 * periodic_noise(rng, size, 6.0)
	edges = line * pieces * strength

	rgb = np.stack([burnt, ash, edges], axis=-1)
	Image.fromarray((np.clip(rgb, 0, 1) * 255).astype(np.uint8), "RGB").save(args.out)
	print("wrote", args.out)


if __name__ == "__main__":
	main()
