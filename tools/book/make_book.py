# Builds the open book body for the readable-book view (2026-12-09).
# Run: blender -b -P tools/book/make_book.py
# Blender is Z-up; glTF export turns it Y-up (Blender -Y becomes Godot +Z).
# Spine runs along Y at x=0; pages lie on +-X, PAGE_W wide, PAGE_D deep.
# Each page block's top falls into the gutter by the same curve the page
# shader uses (gutter_height, gutter_width), so printed pages sit on it.
import bpy, bmesh, math

PAGE_W, PAGE_D = 0.2, 0.28
GUTTER_H, GUTTER_W = 0.012, 0.045     # block thickness, width of the dip
COVER_T, MARGIN = 0.004, 0.012
OUT = bpy.path.abspath("//") or ""
OUT = r"C:/Godot Projects/combat_test/assets/props/book/open_book.glb"

bpy.ops.wm.read_factory_settings(use_empty=True)

def mat(name, rgb, rough):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    return m

paper = mat("Paper", (0.78, 0.7, 0.55), 0.95)
leather = mat("Leather", (0.2, 0.07, 0.03), 0.65)

def profile(s):  # block top height at distance s from the spine
    t = min(abs(s) / GUTTER_W, 1.0)
    return GUTTER_H * (1.0 - (1.0 - t) ** 3)

def page_block(side):
    bm = bmesh.new()
    n = 32
    xs = [side * (0.0005 + (PAGE_W - 0.003) * (i / n) ** 1.6) for i in range(n + 1)]
    y0, y1 = -PAGE_D / 2 + 0.002, PAGE_D / 2 - 0.002
    top0 = [bm.verts.new((x, y0, profile(x))) for x in xs]
    top1 = [bm.verts.new((x, y1, profile(x))) for x in xs]
    bot0 = [bm.verts.new((x, y0, 0.0)) for x in xs]
    bot1 = [bm.verts.new((x, y1, 0.0)) for x in xs]
    for i in range(n):
        f = [(top0[i], top0[i+1], top1[i+1], top1[i]),
             (bot0[i], bot1[i], bot1[i+1], bot0[i+1]),
             (top0[i], bot0[i], bot0[i+1], top0[i+1]),
             (top1[i], top1[i+1], bot1[i+1], bot1[i])]
        for q in f:
            bm.faces.new(q if side > 0 else q[::-1])
    e = (top0[n], top1[n], bot1[n], bot0[n])
    bm.faces.new(e if side > 0 else e[::-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("PageBlock")
    bm.to_mesh(me)
    ob = bpy.data.objects.new("PagesRight" if side > 0 else "PagesLeft", me)
    ob.data.materials.append(paper)
    bpy.context.collection.objects.link(ob)
    for p in me.polygons: p.use_smooth = True

page_block(1); page_block(-1)

# Cover: two boards and a rounded spine that sags under the gutter.
bm = bmesh.new()
w = PAGE_W + MARGIN
d = PAGE_D / 2 + MARGIN * 0.8
n = 40
ring_top, ring_bot = [], []
for i in range(n + 1):
    x = -w + 2 * w * i / n
    sag = -0.006 * max(0.0, 1 - (abs(x) / 0.018) ** 2) ** 0.5
    ring_top.append((x, sag))
    ring_bot.append((x, sag - COVER_T))
def strip(pts, y):
    return [bm.verts.new((x, y, z)) for x, z in pts]
t0, t1 = strip(ring_top, -d), strip(ring_top, d)
b0, b1 = strip(ring_bot, -d), strip(ring_bot, d)
for i in range(n):
    bm.faces.new((t0[i], t0[i+1], t1[i+1], t1[i]))
    bm.faces.new((b0[i], b1[i], b1[i+1], b0[i+1]))
    bm.faces.new((t0[i], b0[i], b0[i+1], t0[i+1]))
    bm.faces.new((t1[i], t1[i+1], b1[i+1], b1[i]))
bm.faces.new((t0[0], t1[0], b1[0], b0[0]))
bm.faces.new((t0[n], b0[n], b1[n], t1[n]))
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
bmesh.ops.bevel(bm, geom=[e for e in bm.edges if abs(e.verts[0].co.x) > w - 1e-4 and abs(e.verts[1].co.x) > w - 1e-4], offset=0.0012, segments=2)
me = bpy.data.meshes.new("Cover"); bm.to_mesh(me)
ob = bpy.data.objects.new("Cover", me); ob.data.materials.append(leather)
bpy.context.collection.objects.link(ob)

bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_apply=True)
print("BOOK_OK", OUT)
