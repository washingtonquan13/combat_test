"""Builds the shelter kit's meshes and exports them as one glTF.

  blender --background --factory-startup --python-exit-code 1 \
      --python tools/kits/shelter_kit.py -- <out.glb>
then tools/kits/make_shelter_kit.gd turns that into assets/level/shelter_kit/.

Everything here is in Godot's axes: x along the wall, h up, z out of the wall
into the room. A wall is a FACE: it stands on a grid line (z = 0) and looks
towards +z, so two rooms that share a wall are two faces back to back, and what
lies between them is hollow: a door's leaf slides into it.
"""
import bpy, bmesh, sys

OUT = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
PANEL = (0.08, 0.12)   # the flat panel, set back behind the pillars
FACE = 0.40            # how far pillars stand out from the grid line
HOME_FACE = 0.33       # the same in homes, where a doorway may be 0.35 from the corner
STYLES = {             # bay length, height, pillar width, corner post
    "home": (2.0, 3.0, 0.22, 0.335),   # the post stands clear of a doorway in the end bay
    "hall": (4.0, 6.0, 0.70, 0.55),
}
parts = []


def material(name):
    return bpy.data.materials.get(name) or bpy.data.materials.new(name)


def solid(verts, faces, mat, bevel):
    """One closed part. Its bevelled edges get the colour the wear is read from."""
    me = bpy.data.meshes.new("part")
    me.from_pydata([(x, -z, h) for x, h, z in verts], [], faces)
    b = bmesh.new(); b.from_mesh(me); bmesh.ops.recalc_face_normals(b, faces=b.faces); b.to_mesh(me); b.free()
    me.materials.append(material(mat)); me.materials.append(material("edge"))
    ob = bpy.data.objects.new("part", me); bpy.context.scene.collection.objects.link(ob)
    if bevel:
        m = ob.modifiers.new("b", "BEVEL"); m.width = bevel; m.segments = 2; m.material = 1
        m.limit_method = "ANGLE"; m.harden_normals = True
        for p in me.polygons: p.use_smooth = True
        bpy.context.view_layer.objects.active = ob; ob.select_set(True)
        bpy.ops.object.modifier_apply(modifier="b"); ob.select_set(False)
        me = ob.data
    ca = me.color_attributes.new("Color", "BYTE_COLOR", "CORNER")
    for p in me.polygons:
        c = 1.0 if p.material_index == 1 else 0.6   # linear; the materials multiply by it
        for i in p.loop_indices: ca.data[i].color = (c, c, c, 1)
        p.material_index = 0
    me.materials.pop(index=1)
    parts.append(ob)


def box(x0, x1, h0, h1, z0, z1, mat, bevel=0.0):
    v = [(x, h, z) for x in (x0, x1) for h in (h0, h1) for z in (z0, z1)]
    solid(v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], mat, bevel)


def portal(ow, oh, w, h, cut, z0, z1, mat, bevel=0.012):
    """A frame ow x oh round an opening w x h whose top corners are cut."""
    a, b = ow / 2, w / 2
    top = [(b, 0), (b, h - cut), (b - cut, h), (cut - b, h), (-b, h - cut), (-b, 0)] if cut else [(b, 0), (b, h), (-b, h), (-b, 0)]
    pts = [(-a, 0), (-a, oh), (a, oh), (a, 0)] + top
    n = len(pts)
    solid([(x, y, z0) for x, y in pts] + [(x, y, z1) for x, y in pts],
          [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))] + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)], mat, bevel)


def piece(name):
    for o in parts: o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; o.name = o.data.name = name; o.select_set(False)
    parts.clear()


def cap(length, height):
    box(-length / 2, length / 2, height, height + 0.02, 0, HOME_FACE if height < 4 else FACE, "cut")


def casting(length, h0, h1, rim, slope=0.24, deep=0.13):
    """A thick block moulded in one piece: a rim round one recess with broad
    sloped sides. Blocks stop short of each other, so a dark joint is left."""
    a, b = length / 2 - JOINT, h1 - (0 if h1 == CAST[1] else JOINT)
    rings = [[(-x, lo), (x, lo), (x, hi), (-x, hi)] for x, lo, hi in (
        (a, h0, b), (a, h0, b), (length / 2 - rim, h0 + rim * 0.6, h1 - rim * 0.6),
        (length / 2 - rim - slope, h0 + rim * 0.6 + slope, h1 - rim * 0.6 - slope))]
    verts = [(x, h, z) for ring, z in zip(rings, (PANEL[0], FACE, FACE, deep)) for x, h in ring]
    faces = [(0, 1, 2, 3), (12, 13, 14, 15)]
    faces += [(k + i, k + (i + 1) % 4, k + 4 + (i + 1) % 4, k + 4 + i) for k in (0, 4, 8) for i in range(4)]
    solid(verts, faces, "cast", 0.02)


def backing(x0, x1, h0, h1):
    """What shows in the joints."""
    box(x0, x1, h0, h1, PANEL[0], 0.10, "cut")


# bay length, height, width of a rim, how far the corner block reaches, and
# the height of the joint between a bay's two blocks
CAST, JOINT = (4.0, 6.0, 0.80, 0.60, 4.1), 0.012
bay, high, rim, post, belt = CAST
backing(-bay / 2, bay / 2, 0, high); casting(bay, 0, belt, rim); casting(bay, belt, high, rim); cap(bay, high); piece("cast_wall")
box(-0.012, 0.012, 0, high, PANEL[0], FACE - 0.03, "cut"); piece("cast_pillar")
corner = [(0, 0), (post, 0), (post, FACE + 0.02), (FACE + 0.02, post), (0, post)]
solid([(x, h, z) for h in (0, high) for x, z in corner],
      [(0, 1, 2, 3, 4), (5, 6, 7, 8, 9)] + [(i, (i + 1) % 5, (i + 1) % 5 + 5, i + 5) for i in range(5)], "cast", 0.02)
piece("cast_corner")

for style, (bay, high, wide, post) in STYLES.items():
    half = bay / 2
    box(-half, half, 0, high, *PANEL, "panel"); cap(bay, high); piece(style + "_wall")
    box(-wide / 2, wide / 2, 0, high, 0, HOME_FACE if style == "home" else FACE, "trim", 0.025); piece(style + "_pillar")
    # stands in the corner itself: the walls either side start at its origin
    box(0, post, 0, high, 0, post, "trim", 0.025); piece(style + "_corner")


def doorway(style, name, ow, oh, w, h, cut, grow):
    if style == "cast":
        bay, high, rim, _, belt = CAST
        backing(-bay / 2, -ow / 2, 0, belt); backing(ow / 2, bay / 2, 0, belt); backing(-bay / 2, bay / 2, oh, high)
        portal(bay - 2 * JOINT, belt - JOINT, ow, oh, 0, PANEL[0], FACE, "cast", 0.02); casting(bay, belt, high, rim)
        frame(style, name, bay, high, ow, oh, w, h, cut, grow); return
    bay, high = STYLES[style][:2]
    for s in (-1, 1): box(*sorted((s * bay / 2, s * ow / 2)), 0, high, *PANEL, "panel")
    if high > oh: box(-ow / 2, ow / 2, oh, high, *PANEL, "panel")
    frame(style, name, bay, high, ow, oh, w, h, cut, grow)


def frame(style, name, bay, high, ow, oh, w, h, cut, grow):
    portal(ow, oh, w, h, cut, 0.09, 0.34, "frame")
    portal(ow, oh, w + 2 * grow, h + grow, cut and cut + 0.04, 0.34, 0.48, "frame", 0.02)
    box(-w / 2 + cut + 0.08, w / 2 - cut - 0.08, h - 0.012, h + 0.01, 0.17, 0.23, "lamp")
    cap(bay, high); piece("%s_%s" % (style, name))


HOME = (1.78, 3.0, 1.30, 2.30, 0.0, 0.10)
SECTION = (3.30, 3.70, 2.40, 3.00, 0.45, 0.12)
doorway("home", "home_door", *HOME)
doorway("hall", "home_door", *HOME)
doorway("hall", "section_door", *SECTION)
doorway("cast", "home_door", *HOME)
doorway("cast", "section_door", *SECTION)

box(-0.70, 0.70, 0, 2.36, -0.06, 0.06, "leaf", 0.012); box(0.43, 0.50, 0.88, 1.34, -0.062, 0.062, "trim"); piece("leaf_home")
box(0.004, 1.27, 0, 3.06, -0.06, 0.06, "leaf", 0.012); box(0.09, 0.17, 1.0, 1.5, -0.062, 0.062, "trim"); piece("leaf_section")
box(-0.055, 0.055, -0.12, 0.12, 0, 0.03, "trim", 0.006); piece("control")
box(-0.6, 0.6, 0, STYLES["hall"][1], -0.6, 0.6, "concrete", 0.05); piece("hall_column")
for n, s in (("lamp_home", 0.25), ("lamp_hall", 0.45), ("lamp_big", 1.4)):
    box(-s, s, -0.03, 0.02, -s, s, "trim", 0.008); box(-s + 0.03, s - 0.03, -0.034, -0.01, -s + 0.03, s - 0.03, "lamp"); piece(n)
box(-1.75, 1.75, 0, 0.45, -0.3, 0.3, "metal", 0.03); piece("bench")
# furniture: the back stands at z = 0
def bed(name, wide, pillows, half=0.34):
    """The mattress top is BED high: the wake-up scene's body lies on it."""
    a = wide / 2
    box(-a + 0.05, a - 0.05, 0, 0.06, 0.04, 2.02, "trim"); box(-a, a, 0.06, 0.17, 0, 2.10, "metal", 0.02); box(-a, a, 0.17, 0.80, 0, 0.12, "metal", 0.02)
    box(-a + 0.05, a - 0.05, 0.17, BED - 0.01, 0.13, 2.06, "sheet", 0.05); box(-a + 0.035, a - 0.035, 0.175, BED - 0.002, 0.85, 2.08, "blanket", 0.05)
    for x in pillows: box(x - half, x + half, BED - 0.02, BED + 0.10, 0.18, 0.56, "sheet", 0.05)
    piece(name)


BED = 0.34
bed("bed", 1.50, (0,), 0.58); bed("bed_double", 1.80, (-0.42, 0.42)); bed("bed_child", 1.00, (0,))
box(-0.80, 0.80, 0.70, 0.75, 0, 0.75, "metal", 0.01)
for x in (-0.80, 0.74): box(x, x + 0.06, 0, 0.70, 0.04, 0.72, "metal", 0.008)
box(-0.22, 0.22, 0.75, 1.13, 0.10, 0.52, "beige", 0.03); box(-0.17, 0.17, 0.82, 1.07, 0.50, 0.525, "trim", 0.008); box(-0.22, 0.22, 0.75, 0.775, 0.56, 0.70, "beige", 0.005); piece("desk")
box(-0.19, 0.19, 0.40, 0.45, -0.19, 0.19, "metal", 0.01)
for x in (-0.15, 0.11): box(x, x + 0.04, 0, 0.40, -0.17, 0.17, "metal", 0.005)
piece("stool")
box(-0.80, 0.80, 0.70, 0.75, -0.45, 0.45, "metal", 0.01)
for x in (-0.72, 0.60): box(x, x + 0.12, 0, 0.70, -0.32, 0.32, "metal", 0.01)
piece("table")


def cabinet(name, wide, high, deep, doors):
    """A plain box on a dark foot, its front parted into doors by dark gaps."""
    a = wide / 2; step = wide / doors
    box(-a + 0.03, a - 0.03, 0, 0.08, 0.02, deep - 0.06, "cut"); box(-a, a, 0.08, high, 0, deep - 0.025, "metal", 0.01)
    for i in range(doors): box(-a + i * step + 0.012, -a + (i + 1) * step - 0.012, 0.10, high - 0.03, deep - 0.03, deep, "frame", 0.006)
    piece(name)


cabinet("wardrobe", 1.0, 2.0, 0.60, 2); cabinet("chest", 0.9, 0.55, 0.45, 1); cabinet("counter", 2.4, 0.90, 0.60, 4)
for x in (-0.70, 0.66): box(x, x + 0.04, 0, 1.50, 0, 0.36, "metal", 0.006)
for h in (0.10, 0.55, 1.00, 1.46): box(-0.66, 0.66, h, h + 0.03, 0.01, 0.35, "metal", 0.004)
piece("shelf")

# Stairs behind a section doorway, in a stairwell of their own: floor to step
# in on, then one flight away from the room (-z), long enough that going up it
# passes the top of the doorway and going down it passes under the slope of the
# ceiling. It ends on a landing, open to one side, where the light comes from.
RISE, TREAD, STEPS, ENTRY, LANDING = 0.18, 0.28, 18, 1.2, 1.6
for name, way in (("stairs_up", 1), ("stairs_down", -1)):
    side, land = -way, RISE * STEPS * way
    head = 2.7 if way > 0 else 2.8   # going up, its roof stays under a 6 m wall's top
    near = -ENTRY - TREAD * STEPS; far = near - LANDING
    foot = min(0.0, land) - 0.2
    box(-1.45, 1.45, -0.2, 0, -ENTRY, 0, "floor")
    for i in range(STEPS):
        top = RISE * (i + 1) * way; back = -ENTRY - TREAD * (i + 1)
        box(-1.45, 1.45, foot, top, back - 0.02, back + TREAD, "metal", 0.012)
    box(-1.45, 1.45, foot, land, far, near, "metal", 0.012)
    piece(name)
    tall = land + head if way > 0 else 3.4
    out = 3.4
    box(*sorted((-1.45 * side, -1.75 * side)), foot, tall, far, 0, "cast")
    box(*sorted((1.45 * side, 1.75 * side)), foot, tall, near, 0, "cast")
    box(-1.75, 1.75, foot, tall, far - 0.1, far, "cast")
    # the way on, off the landing's side
    box(*sorted((1.45 * side, out * side)), land - 0.1, land, far, near, "metal")
    box(*sorted((1.75 * side, out * side)), land, land + head, near, near + 0.1, "cast")
    box(*sorted((1.75 * side, out * side)), land, land + head, far - 0.1, far, "cast")
    box(*sorted((out * side, (out + 0.1) * side)), land, land + head, far - 0.1, near + 0.1, "cast")
    box(*sorted((1.45 * side, out * side)), land + head, land + head + 0.05, far - 0.1, near + 0.1, "cast")
    if way > 0:
        box(-1.75, 1.75, tall, tall + 0.05, far - 0.1, 0, "cast")
    else:   # the ceiling comes down with the flight
        line = [(0.0, tall), (-ENTRY, tall), (near, land + head), (far, land + head)]
        pts = [(h, z) for z, h in line] + [(h + 0.1, z) for z, h in reversed(line)]; n = len(pts)
        solid([(x, h, z) for x in (-1.6, 1.6) for h, z in pts],
              [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))] + [(k, (k + 1) % n, (k + 1) % n + n, k + n) for k in range(n)], "cast", 0)
    piece(name.replace("stairs", "shaft"))
# --- Floor 1: the way in and out
# The outer door: a bay whose doorway steps in, ring by ring, to two thick leaves.
bay, high, rim, _, belt = CAST
backing(-bay / 2, bay / 2, 3.8, high)
portal(bay - 2 * JOINT, belt - JOINT, 3.7, 3.8, 0, PANEL[0], FACE, "cast", 0.02); casting(bay, belt, high, rim)
for w, h, cut, z in ((2.7, 3.1, 0.62, 0.26), (3.02, 3.28, 0.70, 0.42), (3.34, 3.46, 0.78, 0.58)):
    portal(3.7, 3.8, w, h, cut, 0.09, z, "frame", 0.02)
cap(bay, high); piece("cast_outer_door")
for name, s in (("leaf_outer", 1), ("leaf_outer_left", -1)):
    a, b, lo, hi = 0.012, 1.50, 0, 3.25
    rings = [[(a, lo), (b, lo), (b, hi), (a, hi)]] * 2 + [[(a + 0.2, 0.25), (1.18, 0.25), (1.18, 2.35), (a + 0.2, 2.85)], [(a + 0.32, 0.37), (1.06, 0.37), (1.06, 2.28), (a + 0.32, 2.68)]]
    solid([(s * x, h, z) for ring, z in zip(rings, (-0.30, 0.05, 0.05, -0.06)) for x, h in ring],
          [(0, 1, 2, 3), (12, 13, 14, 15)] + [(k + i, k + (i + 1) % 4, k + 4 + (i + 1) % 4, k + 4 + i) for k in (0, 4, 8) for i in range(4)], "leaf", 0.014)
    box(*sorted((0, s * 0.03)), 0, 3.24, -0.29, 0.03, "cut")
    for h in (0.95, 1.75): box(*sorted((s * 0.10, s * 1.32)), h, h + 0.16, -0.07, 0.064, "trim", 0.02)
    piece(name)
# between that door and the stairs behind it, clear of where the leaves slide
box(-1.45, 1.45, -0.2, 0, -0.6, 0, "floor"); box(-1.75, 1.75, 3.4, 3.5, -0.6, 0, "cast")
for s in (-1, 1): box(*sorted((s * 1.45, s * 1.75)), 0, 3.4, -0.6, -0.33, "cast")
piece("outer_sill")


def drum(cx, cy, r, z0, z1, mat, bevel=0.0, inner=0.0, n=32):
    """A round part facing the room; with inner, a ring."""
    from math import cos, sin, pi
    turn = [(cos(2 * pi * i / n), sin(2 * pi * i / n)) for i in range(n)]
    v = [(cx + r * x, cy + r * y, z) for z in (z0, z1) for x, y in turn]
    side = [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
    if not inner:
        solid(v, [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))] + side, mat, bevel); return
    v += [(cx + inner * x, cy + inner * y, z) for z in (z0, z1) for x, y in turn]
    k = 2 * n
    solid(v, side + [(a + k, b + k, c + k, d + k) for a, b, c, d in side]
          + [(i + o, (i + 1) % n + o, (i + 1) % n + o + k, i + o + k) for o in (0, n) for i in range(n)], mat, bevel)


def block(x0, x1, h0, h1, z0, z1, chamfer, mat, bevel=0.012):
    """A moulded case: its upper front edge is cut."""
    side = [(h0, z0), (h0, z1), (h1 - chamfer, z1), (h1, z1 - chamfer), (h1, z0)]; n = len(side)
    solid([(x, h, z) for x in (x0, x1) for h, z in side],
          [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))] + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)], mat, bevel)


# Cleans the air: a case with two round intakes, and a duct to a 6 m ceiling.
box(-1.45, 1.45, 0, 0.12, 0.04, 1.30, "cut"); block(-1.5, 1.5, 0.12, 2.3, 0, 1.40, 0.35, "metal", 0.03)
for x in (-0.72, 0.72):
    drum(x, 1.05, 0.52, 1.38, 1.402, "cut"); drum(x, 1.05, 0.62, 1.38, 1.50, "trim", 0.015, inner=0.50)
    for i in range(-3, 4):
        half = (0.50 ** 2 - (i * 0.14) ** 2) ** 0.5
        box(x - half, x + half, 1.05 + i * 0.14 - 0.02, 1.05 + i * 0.14 + 0.02, 1.40, 1.45, "frame")
box(-0.012, 0.012, 0.14, 1.93, 1.39, 1.404, "cut")
box(-0.62, 0.62, 2.28, 2.42, 0.10, 0.95, "trim", 0.02); box(-0.5, 0.5, 2.40, 5.98, 0.18, 0.86, "frame", 0.03)
for h in (3.6, 4.8): box(-0.53, 0.53, h, h + 0.10, 0.15, 0.89, "trim", 0.015)
piece("air_machine")

# The gauge: a dial at eye height on a console, and nothing written on it.
box(-0.52, 0.52, 0, 0.08, 0.04, 0.50, "cut"); block(-0.55, 0.55, 0.08, 1.02, 0, 0.55, 0.18, "metal", 0.02)
box(-0.62, 0.62, 1.00, 2.24, 0.04, 0.26, "frame", 0.03)
drum(0, 1.62, 0.50, 0.24, 0.272, "sheet", n=48); drum(0, 1.62, 0.56, 0.24, 0.33, "trim", 0.015, inner=0.49, n=48)
from math import cos, sin, radians
def hand(deg, r0, r1, wide, z, mat):
    c, s = cos(radians(deg)), sin(radians(deg)); v = []
    for zz in (0.27, z):
        for r, w in ((r0, wide), (r1, wide * (0.35 if mat == "cut" else 1)), (r1, -wide * (0.35 if mat == "cut" else 1)), (r0, -wide)):
            v.append((r * c - w * s, 1.62 + r * s + w * c, zz))
    solid(v, [(0, 1, 2, 3), (4, 5, 6, 7)] + [(i, (i + 1) % 4, (i + 1) % 4 + 4, i + 4) for i in range(4)], mat, 0)
for i in range(13): hand(225 - i * 22.5, 0.38 if i % 3 else 0.33, 0.45, 0.008 if i % 3 else 0.014, 0.276, "trim")
hand(62, -0.10, 0.40, 0.020, 0.290, "cut"); drum(0, 1.62, 0.045, 0.27, 0.30, "trim")
piece("gauge")


def crate(name, w, h, d):
    a = w / 2
    box(-a + 0.05, a - 0.05, 0, 0.07, 0.05, d - 0.05, "cut"); box(-a, a, 0.06, h * 0.70, 0, d, "metal", 0.03)
    box(-a + 0.015, a - 0.015, h * 0.69, h * 0.72, 0.015, d - 0.015, "cut"); box(-a, a, h * 0.715, h, 0, d, "metal", 0.03)
    for x in (-a * 0.55, a * 0.55): box(x - 0.05, x + 0.05, h * 0.60, h * 0.82, d - 0.01, d + 0.018, "trim", 0.006)
    piece(name)


crate("crate", 1.2, 0.75, 0.8); crate("crate_small", 0.7, 0.5, 0.5)

# A rack for five rifles stood on their butts; the level hangs none in it itself.
box(-0.85, 0.85, 0, 0.12, 0, 0.42, "metal", 0.012); box(-0.85, 0.85, 0.12, 1.35, 0, 0.05, "frame", 0.01)
for x in (-0.85, 0.79): box(x, x + 0.06, 0.12, 1.35, 0.04, 0.34, "metal", 0.01)
box(-0.79, 0.79, 0.80, 0.86, 0.04, 0.16, "trim", 0.008)
for i in range(6): box(-0.755 + i * 0.29, -0.695 + i * 0.29, 0.78, 0.88, 0.04, 0.30, "trim", 0.008)
piece("rifle_rack")

# One place to wash: a back panel, a side screen, a round head and a drained tray.
box(-0.6, 0.6, 0, 0.06, 0, 1.1, "trim", 0.01); box(-0.5, 0.5, 0.055, 0.066, 0.1, 1.0, "cut")
for i in range(9): box(-0.5, 0.5, 0.06, 0.072, 0.14 + i * 0.1, 0.19 + i * 0.1, "metal")
box(-0.6, 0.6, 0.06, 2.3, 0, 0.04, "leaf", 0.01); box(0.57, 0.6, 0.06, 2.0, 0.03, 1.1, "leaf", 0.008)
box(-0.025, 0.025, 1.0, 2.14, 0.04, 0.09, "metal", 0.01); box(-0.025, 0.025, 2.10, 2.15, 0.06, 0.42, "metal", 0.01); box(-0.11, 0.11, 2.06, 2.11, 0.31, 0.53, "metal", 0.015)
box(-0.08, 0.08, 1.02, 1.12, 0.05, 0.12, "trim", 0.012); piece("shower")
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_vertex_color="ACTIVE", export_all_vertex_colors=True, export_texcoords=False)
print("KIT", sorted(o.name for o in bpy.data.objects))
