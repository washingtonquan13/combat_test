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
STYLES = {             # bay length, height, pillar width, corner post
    "home": (2.0, 3.0, 0.22, 0.40),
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
    box(-length / 2, length / 2, height, height + 0.02, 0, FACE, "cut")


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
    box(-wide / 2, wide / 2, 0, high, 0, FACE, "trim", 0.025); piece(style + "_pillar")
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
box(-0.70, 0.70, 0, 0.10, 0.04, 2.02, "trim"); box(-0.75, 0.75, 0.10, 0.34, 0, 2.10, "metal", 0.02); box(-0.75, 0.75, 0.34, 0.95, 0, 0.12, "metal", 0.02)
box(-0.70, 0.70, 0.34, 0.54, 0.13, 2.06, "sheet", 0.06); box(-0.715, 0.715, 0.345, 0.56, 0.80, 2.08, "blanket", 0.065); box(-0.36, 0.36, 0.52, 0.65, 0.18, 0.58, "sheet", 0.055); piece("bed")
box(-0.80, 0.80, 0.70, 0.75, 0, 0.75, "metal", 0.01)
for x in (-0.80, 0.74): box(x, x + 0.06, 0, 0.70, 0.04, 0.72, "metal", 0.008)
box(-0.22, 0.22, 0.75, 1.13, 0.10, 0.52, "beige", 0.03); box(-0.17, 0.17, 0.82, 1.07, 0.50, 0.525, "trim", 0.008); box(-0.22, 0.22, 0.75, 0.775, 0.56, 0.70, "beige", 0.005); piece("desk")
box(-0.19, 0.19, 0.40, 0.45, -0.19, 0.19, "metal", 0.01)
for x in (-0.15, 0.11): box(x, x + 0.04, 0, 0.40, -0.17, 0.17, "metal", 0.005)
piece("stool")
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_vertex_color="ACTIVE", export_all_vertex_colors=True, export_texcoords=False)
print("KIT", sorted(o.name for o in bpy.data.objects))
