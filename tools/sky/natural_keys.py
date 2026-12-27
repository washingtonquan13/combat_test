"""Writes world/sky/profiles/natural.tres: the day/night timeline worked out
from how sunlight dims and reddens on its way through the air, so that every
brightness comes from one curve. Run: python -I tools/sky/natural_keys.py"""
import math, os
import numpy as np

DAY = 38.0
KEYS = [38, 30, 22, 16, 11, 7, 4, 2, 0.5, -0.5, -1.7, -3.4, -5, -7, -8.5, -10, -12, -15, -18]


def curve(points):
    """A smooth curve (monotone cubic) through (elevation, value) points."""
    x = np.array([p[0] for p in points], float)
    y = np.array([p[1] for p in points], float)
    o = np.argsort(x); x, y = x[o], y[o]
    h = np.diff(x); d = np.diff(y, axis=0) / (h if y.ndim == 1 else h[:, None])
    m = np.zeros_like(y)
    for i in range(1, len(x) - 1):
        a, b = d[i - 1], d[i]
        w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
        with np.errstate(divide='ignore', invalid='ignore'):
            m[i] = np.where(a * b > 0, (w1 + w2) / (w1 / a + w2 / b), 0.0)

    def at(e):
        e = min(max(e, x[0]), x[-1])
        i = min(max(int(np.searchsorted(x, e)) - 1, 0), len(h) - 1)
        t = (e - x[i]) / h[i]
        return ((2*t**3 - 3*t**2 + 1) * y[i] + (t**3 - 2*t**2 + t) * h[i] * m[i]
                + (-2*t**3 + 3*t**2) * y[i + 1] + (t**3 - t**2) * h[i] * m[i + 1])
    return at


def air_mass(e):
    e = max(e, 0.0)  # Kasten and Young 1989
    return 1.0 / (math.sin(math.radians(e)) + 0.50572 * (e + 6.07995) ** -1.6364)


# Optical depth of clear, slightly hazy air straight up, red green blue.
DEPTH = np.array([0.09, 0.15, 0.28])
DAY_COLOR, DAY_ENERGY = np.array([1, 0.93, 0.8]), 2.3
# The eye follows the light down and gets used to its colour: this share of
# the dimming (in stops) and of the reddening is seen.
SEEN_DIM, SEEN_RED = 0.6, 0.42


def sunlight(e):
    t = np.exp(-DEPTH * (air_mass(e) - air_mass(DAY)))
    lum = float(t @ [0.2126, 0.7152, 0.0722])
    color = DAY_COLOR * (t / t.max()) ** SEEN_RED
    down = min(max((e + 0.8) / 1.6, 0.0), 1.0)  # the disc goes under
    return color / color.max(), DAY_ENERGY * lum ** SEEN_DIM * down * down * (3 - 2 * down)


EXPOSURE = curve([(38, 1.0), (22, 1.15), (11, 1.4), (4, 1.7), (0, 1.9), (-4, 2.15), (-8, 2.4), (-12, 2.5), (-18, 2.6)])
# How bright the sky is kept against its physical fall, stops.
SKY_STOPS = curve([(38, 0), (4, 0), (0, 0.6), (-1.7, 2.4), (-3.4, 3.7), (-5, 4.3), (-7, 3.8), (-8.5, 3.2), (-10, 2.8), (-12, 2.4), (-15, 2.0), (-18, 1.8)])
SKY_EXPOSURE = curve([(38, 3.75), (15, 4.0), (3, 4.8), (-3, 5.5), (-18, 5.75)])
# The sky lights the ground; the moonlit floor comes in as it goes.
AMBIENT = curve([(38, 0.75), (20, 0.95), (10, 1.35), (4, 1.8), (0, 2.4), (-4, 3.2), (-8, 2.9), (-12, 1.6), (-18, 1.2)])
SKY_SHARE = curve([(38, 1), (8, 1), (0, 0.68), (-6, 0.66), (-10, 0.56), (-14, 0.38), (-18, 0.3)])
FLOOR = curve([(38, (0.22, 0.25, 0.36)), (0, (0.22, 0.25, 0.36)), (-6, (0.2, 0.25, 0.41)), (-12, (0.16, 0.24, 0.48)), (-18, (0.15, 0.23, 0.5))])
MOON = curve([(38, 0), (-5, 0), (-9, 0.12), (-14, 0.42), (-18, 0.5)])
MOON_SKY = curve([(38, 0), (-1, 0), (-3.4, 0.7), (-5, 0.95), (-8.5, 0.7), (-12, 0.48), (-18, 0.45)])
HAZE = curve([(38, 0), (22, 0.4), (10, 1.5), (3, 2.5), (-3, 2.4), (-8, 1.0), (-14, 0), (-18, 0)])
GRADE = curve([(38, 0), (14, 0), (4, 0.25), (-3, 0.25), (-9, 0), (-18, 0)])
STARS = curve([(38, 0), (-5, 0), (-9, 0.35), (-13, 1.0), (-18, 1.5)])
SATURATION = curve([(38, 1), (-3, 1), (-8, 0.88), (-14, 0.78), (-18, 0.75)])
CONTRAST = curve([(38, 1.04), (4, 1.06), (-8, 1.06), (-18, 1.05)])
FOG = curve([(38, 0.006), (10, 0.005), (-18, 0.004)])
FOG_ALBEDO = curve([(38, (1, 0.96, 0.9)), (4, (0.9, 0.88, 0.92)), (-6, (0.75, 0.8, 0.95)), (-18, (0.4, 0.5, 0.7))])
FOG_LIGHT = curve([(38, 1.4), (-6, 1.2), (-18, 1.0)])
DISK = curve([(38, 200), (3, 80), (-18, 80)])
DITHER = curve([(38, 0.008), (3, 0.02), (-18, 0.02)])
SUN_IN_SKY = curve([(38, 0.3), (3, 0.2), (-5, 0.2), (-18, 0.3)])


def key(e):
    color, energy = sunlight(e)
    f = lambda v: f"{round(float(v), 5):g}"
    c = lambda v: "Color(%s, 1)" % ", ".join(f(x) for x in v)
    return [("elevation_deg", f"{float(e)}"), ("ambient_light_energy", f(AMBIENT(e))), ("ambient_light_color", c(FLOOR(e))),
            ("ambient_light_sky_contribution", f(SKY_SHARE(e))), ("volumetric_fog_density", f(FOG(e))), ("volumetric_fog_albedo", c(FOG_ALBEDO(e))),
            ("adjustment_contrast", f(CONTRAST(e))), ("adjustment_saturation", f(SATURATION(e))), ("tonemap_exposure", f(EXPOSURE(e))),
            ("sky_exposure", f(SKY_EXPOSURE(e))), ("light_color_amount", f(SUN_IN_SKY(e))), ("atmo_haze_strength", f(HAZE(e))),
            ("sun_disk_intensity", f(DISK(e))), ("dither_strength", f(DITHER(e))), ("stars_intensity", f(STARS(e))),
            ("sky_grade_amount", f(GRADE(e))), ("sky_grade_full_deg", "5.0"), ("sky_grade_zero_deg", "20.0"),
            ("sky_zenith_tint", "Vector3(0.8, 0.85, 1)"), ("sky_horizon_tint", "Vector3(1, 0.72, 0.5)"),
            ("sky_horizon_tint_away", "Vector3(0.95, 0.75, 0.85)"), ("sky_horizon_tint_width", "0.2"), ("sky_tint_toward_sun", "1.0"),
            ("sky_grade_saturation", "0.9"), ("light_color", c(color)), ("light_energy", f(energy)),
            ("light_volumetric_fog_energy", f(FOG_LIGHT(e))), ("moon_energy", f(MOON(e))), ("sun_sky_stops", f(SKY_STOPS(e))),
            ("sun_light_stops", "0.0"), ("moon_sky_energy", f(MOON_SKY(e)))]


def main():
    name = lambda e: "key_" + str(e).replace("-", "m").replace(".", "_")
    out = [f'[gd_resource type="Resource" script_class="SkyTimeProfile" load_steps={len(KEYS) + 3} format=3]', "",
           '[ext_resource type="Script" path="res://world/sky/sky_time_profile.gd" id="1_profile"]',
           '[ext_resource type="Script" path="res://world/sky/sky_mood.gd" id="2_mood"]', ""]
    for e in KEYS:
        out += [f'[sub_resource type="Resource" id="{name(e)}"]', 'script = ExtResource("2_mood")'] + [f"{k} = {v}" for k, v in key(e)] + [""]
    refs = ", ".join(f'SubResource("{name(e)}")' for e in reversed(KEYS))
    out += ["[resource]", 'script = ExtResource("1_profile")', f'keys = Array[ExtResource("2_mood")]([{refs}])', "light_in_keys = true",
            "pole = Vector3(0.328144, 0.730629, -0.59875)", "lunar_days = 8.0", ""]
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../world/sky/profiles/natural.tres")
    open(path, "w", encoding="utf8", newline="\n").write("\n".join(out))
    for e in KEYS:
        k = dict(key(e)); print(e, k["light_color"], k["light_energy"], k["tonemap_exposure"])


main()
