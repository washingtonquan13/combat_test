"""Builds the overworld kit's proof pieces (docs/plans/overworld_regions.md,
Phase 1) and exports them as one glb, one object per piece:
  blender -b --factory-startup --python tools/overworld_kit/build_proof.py
Then cut it into piece scenes:
  godot --headless --path . --script res://tools/kits/make_pieces.gd -- \
      res://assets/level/overworld_kit/proof/proof.glb res://assets/level/overworld_kit/proof 1.0 \
      res://assets/level/overworld_kit/materials

Pieces are seen from 40-160 m: forms are chunky, nothing under ~25 cm is
modelled. Pivot at ground centre; +X runs along a wall or road, -Y is the
outside of the settlement. No UVs: kit_surface.gdshader maps by position.
Vertex colour rgb is the surface's paint colour; UV.x is its rust/wear (0-1).
"""
import math
import os
import random

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

OUT = os.path.join("assets", "level", "overworld_kit", "proof", "proof.glb")
I = Matrix.Identity(4)
# The colour layer must carry this exact name. Blender 5.2's glTF exporter
# (primitive_extract.py, "Using the same Vertex Color") maps every material
# after the first to the layer's name instead of to "COLOR_0", and so writes
# white for them unless the two are the same string. That only holds with no
# alpha, which is why wear travels in a UV channel.
COL = "COLOR_0"


def lin(h):
    """sRGB hex to linear rgb (glTF vertex colour is linear)."""
    h = h.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return tuple(out)


def T(x=0.0, y=0.0, z=0.0):
    return Matrix.Translation((x, y, z))


def R(rx=0.0, ry=0.0, rz=0.0):
    """Rotation in degrees."""
    return Euler((math.radians(rx), math.radians(ry), math.radians(rz))).to_matrix().to_4x4()


PAINTS = [lin(h) for h in ("8c3b2e", "3e6f7a", "c9b458", "d8d2c2", "4a5a3a", "2f4a6b", "b56a2c", "8a8c86")]
RUST = lin("6b3a1e")
DARK = lin("1b1a18")
STEEL = lin("5a5d5e")
GLASS = lin("3d4d58")
RUBBER = lin("18181a")
WOOD = lin("8a6a46")
CONCRETE = lin("9a968c")
ASPHALT = lin("3b3b3d")
TARPS = [lin(h) for h in ("b8432f", "2f6f8f", "d9a93a", "e8e0cc", "5d8a4a")]
GRASS = lin("5f7a35")


class Piece:
    def __init__(self, name, seed):
        self.name = name
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.float_color.new(COL)
        self.wear = self.bm.loops.layers.uv.new("wear")
        self.mats = []
        self.rng = random.Random(seed)

    def _mat(self, name):
        if name not in self.mats:
            self.mats.append(name)
        return self.mats.index(name)

    def face(self, pts, color, a, mat):
        f = self.bm.faces.new([self.bm.verts.new(p) for p in pts])
        f.material_index = self._mat(mat)
        for loop in f.loops:
            loop[self.col] = (color[0], color[1], color[2], 1.0)
            loop[self.wear].uv = (a, 0.0)

    def box(self, size, at, color, a=0.0, mat="paint", M=I, rot=(0, 0, 0), top=1.0):
        """A box centred on `at`; `top` scales its upper face (a taper)."""
        L = M @ T(*at) @ R(*rot)
        hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2

        def c(x, y, z):
            k = top if z else 1.0
            return L @ Vector(((hx if x else -hx) * k, (hy if y else -hy) * k, hz if z else -hz))

        for q in (((0, 0, 0), (0, 0, 1), (0, 1, 1), (0, 1, 0)), ((1, 0, 0), (1, 1, 0), (1, 1, 1), (1, 0, 1)),
                  ((0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)), ((0, 1, 0), (0, 1, 1), (1, 1, 1), (1, 1, 0)),
                  ((0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 0, 0)), ((0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1))):
            self.face([c(*p) for p in q], color, a, mat)

    def prism(self, profile, width, color, a=0.0, mat="paint", M=I):
        """A side profile [(x, z)...] (counter-clockwise seen from -Y)
        swept across Y. `width` is one number or one per profile point."""
        n = len(profile)
        ws = width if isinstance(width, (list, tuple)) else [width] * n
        near = [M @ Vector((x, -w / 2, z)) for (x, z), w in zip(profile, ws)]
        far = [M @ Vector((x, w / 2, z)) for (x, z), w in zip(profile, ws)]
        self.face(near, color, a, mat)
        self.face(far[::-1], color, a, mat)
        for i in range(n):
            j = (i + 1) % n
            self.face([near[j], near[i], far[i], far[j]], color, a, mat)

    def cyl(self, r, length, at, color, a=0.0, mat="paint", M=I, rot=(0, 0, 0), n=10, r_top=None):
        """A cylinder along local Z, centred on `at`."""
        L = M @ T(*at) @ R(*rot)
        rt = r if r_top is None else r_top
        lo = [L @ Vector((r * math.cos(i * math.tau / n), r * math.sin(i * math.tau / n), -length / 2)) for i in range(n)]
        hi = [L @ Vector((rt * math.cos(i * math.tau / n), rt * math.sin(i * math.tau / n), length / 2)) for i in range(n)]
        self.face(lo[::-1], color, a, mat)
        self.face(hi, color, a, mat)
        for i in range(n):
            j = (i + 1) % n
            self.face([lo[i], lo[j], hi[j], hi[i]], color, a, mat)

    def beam(self, p0, p1, thick, color, a=0.0, mat="paint", M=I):
        """A square bar from p0 to p1."""
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        q = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        self.box((thick, thick, d.length), (0, 0, 0), color, a, mat, M @ Matrix.Translation((p0 + p1) / 2) @ q)

    def sheet(self, w, h, at, color, a=0.5, M=I, rot=(0, 0, 0), ribs=0.4, mat="paint"):
        """A corrugated panel in the local XZ plane, ribs on its -Y face."""
        L = M @ T(*at) @ R(*rot)
        self.box((w, 0.06, h), (0, 0, 0), color, a, mat, L)
        n = max(1, int(w / ribs))
        for i in range(n):
            x = -w / 2 + (i + 0.5) * w / n
            self.box((w / n * 0.45, 0.07, h), (x, -0.06, 0), color, a, mat, L)

    def finish(self):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for name in self.mats:
            mesh.materials.append(material(name))
        mesh.color_attributes.active_color = mesh.color_attributes[COL]
        mesh.color_attributes.render_color_index = 0
        ob = bpy.data.objects.new(self.name, mesh)
        bpy.context.scene.collection.objects.link(ob)
        print("piece", self.name, len(mesh.polygons), "faces")


def material(name):
    """Every material reads the colour layer into its base colour, which is
    what makes the glTF exporter write it (see COL)."""
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    attr = tree.nodes.new("ShaderNodeVertexColor")
    attr.layer_name = COL
    tree.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def car(P, M, paint, rust=0.3, wheels=(1, 1, 1, 1), glass=True, crush=1.0, hood=True, length=4.2):
    """A chunky saloon, nose to +X, sitting on its wheels at z = 0."""
    k = length / 4.2
    body = [(-2.1, 0.32), (2.1, 0.32), (2.1, 0.70), (1.95, 0.84), (0.75, 0.93), (-1.35, 0.93), (-2.05, 0.88), (-2.1, 0.70)]
    P.prism([(x * k, z) for x, z in body], 1.75, paint, rust, "paint", M)
    top = 0.93 + 0.47 * crush
    cab = [(0.75 * k, 0.93), (0.25 * k, top), (-1.0 * k, top), (-1.45 * k, 0.93)]
    P.prism(cab, [1.62, 1.42, 1.42, 1.62], GLASS if glass else DARK, 0.0, "glass" if glass else "dark", M)
    P.box((1.33 * k, 1.46, 0.07), (-0.375 * k, 0, top + 0.02), paint, rust, "paint", M)
    for sx in (-1, 1):
        P.box((0.14, 1.8, 0.2), (sx * 2.1 * k, 0, 0.47), STEEL, 0.6, "paint", M)
    if not hood:
        P.box((1.0 * k, 1.35, 0.04), (1.35 * k, 0, 0.9), DARK, 0.0, "dark", M, rot=(0, 4.3, 0))
    i = 0
    for sx in (1, -1):
        for sy in (1, -1):
            if wheels[i]:
                P.cyl(0.36, 0.3, (sx * 1.3 * k, sy * 0.78, 0.34), RUBBER, 0.0, "rubber", M, rot=(90, 0, 0))
                P.cyl(0.17, 0.26, (sx * 1.3 * k, sy * 0.8, 0.34), STEEL, 0.5, "paint", M, rot=(90, 0, 0), n=8)
            else:
                P.box((0.7, 0.2, 0.5), (sx * 1.3 * k, sy * 0.78, 0.5), DARK, 0.0, "dark", M)
            i += 1


def tyres(P, x, y, count, M=I):
    for i in range(count):
        P.cyl(0.38, 0.24, (x + P.rng.uniform(-0.06, 0.06), y + P.rng.uniform(-0.06, 0.06), 0.12 + i * 0.24),
              RUBBER, 0.0, "rubber", M, n=10)


def sandbags(P, x, y, z, along=3, rows=2, M=I, yaw=0.0):
    bag = lin("9c8e6a")
    L = M @ T(x, y, z) @ R(0, 0, yaw)
    for r in range(rows):
        for i in range(along - (r % 2)):
            P.box((0.62, 0.34, 0.2), ((i - (along - 1 - (r % 2)) / 2) * 0.66, 0, 0.1 + r * 0.2), bag, 0.0, "cloth", L,
                  rot=(0, 0, P.rng.uniform(-6, 6)), top=0.85)


def grass(P, x, y, r=0.5, M=I):
    """A low tuft clump: a few squat cones."""
    for _ in range(3):
        g = tuple(c * P.rng.uniform(0.75, 1.2) for c in GRASS)
        P.cyl(r * P.rng.uniform(0.4, 0.7), r * P.rng.uniform(0.5, 0.9),
              (x + P.rng.uniform(-r, r) * 0.6, y + P.rng.uniform(-r, r) * 0.6, r * 0.25), g, 0.0, "plant", M, n=6, r_top=0.05)


def car_wall():
    """8 m of wall: dead cars stacked side-on, three rows, each row pressed
    flatter than the one under it, so the outside face is car profiles. A
    scrap parapet stands on the top row with a plank walk behind it.
    Outside is -Y."""
    P = Piece("wall_car_8m", 11)
    rng = P.rng
    z = -0.12
    for row, (xs, crush) in enumerate((((-2.0, 2.0), 0.9), ((-2.35, 1.65), 0.55), ((-1.7, 2.3), 0.4))):
        for i, x in enumerate(xs):
            yaw = (180 if (i + row) % 2 else 0) + rng.uniform(-3, 3)
            M = T(x + rng.uniform(-0.08, 0.08), rng.uniform(-0.12, 0.12), z) @ R(rng.uniform(-2.5, 2.5), rng.uniform(-1.5, 1.5), yaw)
            car(P, M, PAINTS[(row * 3 + i * 5 + 1) % len(PAINTS)], rust=rng.uniform(0.25, 0.55),
                wheels=(1, 1, 1, 1) if row == 0 else (0, 0, 0, 0), glass=(row + i) % 2 == 0, crush=crush, hood=True, length=3.95)
        z += 0.93 + 0.47 * crush - (0.02 if row == 0 else 0.3)
    top = z + 0.3
    # Parapet: patchwork sheets on posts along the outer edge, uneven on top.
    x = -4.0
    while x < 4.0 - 0.01:
        w = min(rng.uniform(0.9, 1.7), 4.0 - x)
        lo, hi = top - rng.uniform(0.1, 0.3), top + rng.uniform(0.9, 1.7)
        colour = RUST if rng.random() < 0.3 else rng.choice(PAINTS)
        P.sheet(w - 0.04, hi - lo, (x + w / 2, -0.8 - rng.uniform(0, 0.06), (lo + hi) / 2), colour,
                rng.uniform(0.25, 0.75), rot=(rng.uniform(-3, 3), rng.uniform(-3, 3), 0))
        x += w
    for px in (-3.8, -1.3, 1.3, 3.8):
        P.box((0.18, 0.18, 1.9), (px, -0.68, top + 0.8), STEEL, 0.8)
        P.beam((px, -0.68, top + 1.3), (px, 0.7, top + 0.05), 0.14, STEEL, 0.8)
        P.box((0.1, 0.1, 1.0), (px, -0.86, top + 2.0), WOOD, 0.0, "wood", rot=(22, 0, 0), top=0.2)
    P.box((8.0, 0.12, 0.12), (0, -0.72, top + 1.0), STEEL, 0.8)
    for i in range(4):
        P.box((1.96, 1.5, 0.1), (-3.0 + i * 2.0, 0.1 + rng.uniform(-0.05, 0.05), top + 0.05 + rng.uniform(0, 0.04)),
              tuple(c * rng.uniform(0.8, 1.1) for c in WOOD), 0.0, "wood", rot=(0, 0, rng.uniform(-2, 2)))
    sandbags(P, 1.6, -0.3, top + 0.12, along=3, rows=2)
    P.box((0.6, 0.6, 0.6), (-2.6, 0.2, top + 0.42), tuple(c * 0.85 for c in WOOD), 0.0, "wood", rot=(0, 0, 14))
    # Scrap at the foot of the outside face.
    tyres(P, -3.3, -1.35, 3)
    tyres(P, 0.3, -1.4, 2)
    P.sheet(1.6, 1.5, (2.4, -1.15, 0.7), rng.choice(PAINTS), 0.6, rot=(-14, 0, 0))
    # Props shoring the inside.
    P.beam((-1.3, 3.2, 0.0), (-1.3, 0.9, 2.6), 0.18, WOOD, 0.0, "wood")
    P.beam((2.6, 3.1, 0.0), (2.6, 0.9, 2.5), 0.18, WOOD, 0.0, "wood")
    grass(P, -3.9, -1.5, 0.5)
    grass(P, 1.1, -1.5, 0.45)
    grass(P, -3.8, 1.9, 0.4)
    P.finish()


def container(P, M, colour, rust):
    """A 20 ft shipping container, long axis on Y, base at z = 0."""
    w, l, h = 2.44, 6.06, 2.59
    P.box((w, l, h), (0, 0, h / 2), colour, rust, "paint", M)
    n = 12
    for i in range(n):
        y = -l / 2 + (i + 0.5) * l / n
        for sx in (-1, 1):
            P.box((0.08, l / n * 0.5, h - 0.3), (sx * (w / 2 + 0.03), y, h / 2), colour, rust, "paint", M)
    for sy in (-1, 1):
        for sx in (-0.6, -0.15, 0.15, 0.6):
            P.box((0.07, 0.07, h - 0.2), (sx, sy * (l / 2 + 0.03), h / 2), STEEL, 0.7, "paint", M)
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box((0.18, 0.18, h + 0.04), (sx * (w / 2 - 0.05), sy * (l / 2 - 0.05), h / 2), colour, min(1.0, rust + 0.25), "paint", M)


def door_leaf(P, M, width, height, rng):
    """A gate leaf hinged at local x = 0, running to +X: a steel frame
    patched with sheets."""
    P.box((width, 0.16, 0.2), (width / 2, 0, 0.3), STEEL, 0.8, "paint", M)
    P.box((width, 0.16, 0.2), (width / 2, 0, height), STEEL, 0.8, "paint", M)
    for x in (0.1, width / 2, width - 0.1):
        P.box((0.2, 0.16, height), (x, 0, height / 2 + 0.1), STEEL, 0.8, "paint", M)
    P.beam((0.1, 0, 0.3), (width - 0.1, 0, height), 0.14, STEEL, 0.8, "paint", M)
    x = 0.0
    while x < width - 0.01:
        w = min(rng.uniform(0.9, 1.5), width - x)
        z = 0.35
        while z < height - 0.2:
            hgt = min(rng.uniform(1.2, 2.2), height - z)
            colour = RUST if rng.random() < 0.4 else rng.choice(PAINTS)
            P.sheet(w - 0.05, hgt - 0.05, (x + w / 2, -0.12, z + hgt / 2), colour, rng.uniform(0.25, 0.7), M)
            z += hgt
        x += w


def gate():
    """The town gate: 8 m opening between two container towers, a walkway
    over it, two swing leaves (one standing open)."""
    P = Piece("gate_main", 23)
    rng = P.rng
    tower_paint = ((lin("7a2f24"), lin("2e5f6e")), (lin("c08a2e"), lin("4b5d3a")))
    for side, sx in enumerate((-1, 1)):
        x = sx * 5.4
        container(P, T(x, 0.3, 0) @ R(0, 0, sx * 1.5), tower_paint[side][0], 0.38)
        container(P, T(x + sx * 0.1, -0.2, 2.62) @ R(0, 0, -sx * 2.5), tower_paint[side][1], 0.28)
        top = 5.22
        # Watch platform: deck, rail, a tin roof on posts.
        P.box((2.9, 4.4, 0.12), (x, -0.9, top + 0.06), WOOD, 0.0, "wood")
        for px in (-1.3, 1.3):
            for py in (-2.95, 1.15):
                P.box((0.14, 0.14, 2.3), (x + px, py, top + 1.2), WOOD, 0.0, "wood")
        for py in (-2.95, 1.15):
            P.box((2.8, 0.08, 0.1), (x, py, top + 1.05), WOOD, 0.0, "wood")
        for px in (-1.3, 1.3):
            P.box((0.08, 4.1, 0.1), (x + px, -0.9, top + 1.05), WOOD, 0.0, "wood")
        roof_m = T(x, -0.9, top + 2.45) @ R(-96, 0, 0)
        for i in range(3):
            colour = RUST if i != 1 else rng.choice(PAINTS)
            P.sheet(1.1, 5.0, (-1.1 + i * 1.1, 0, 0), colour, rng.uniform(0.35, 0.8), roof_m, rot=(0, rng.uniform(-2, 2), 0))
        sandbags(P, x, -2.75, top + 0.12, along=4, rows=2)
        # Floodlight on a mast at the outer corner.
        P.box((0.12, 0.12, 3.6), (x - sx * 1.25, -3.0, top + 1.8), STEEL, 0.6)
        P.box((0.7, 0.25, 0.5), (x - sx * 1.25, -3.15, top + 3.5), STEEL, 0.3, rot=(-25, 0, 0))
        P.box((0.56, 0.05, 0.38), (x - sx * 1.25, -3.3, top + 3.44), lin("fff2c4"), 0.0, "light", rot=(-25, 0, 0))
        # Scrap infill from the tower out to where the wall starts.
        for i, (w, lo, hi) in enumerate(((0.75, 0.0, 3.6), (0.7, 0.0, 4.1))):
            xx = sx * (6.62 + 0.35 + i * 0.7)
            P.sheet(w, hi - lo, (xx, -0.8, (lo + hi) / 2), RUST if i else rng.choice(PAINTS), 0.8, rot=(0, sx * 3, 0))
        tyres(P, x - sx * 0.6, -3.2, 3)
        tyres(P, x + sx * 0.3, -3.25, 2)
        # Fire drum by the leaf.
        P.cyl(0.3, 0.9, (sx * 3.6, -1.6, 0.45), RUST, 0.9, n=10)
        P.cyl(0.24, 0.04, (sx * 3.6, -1.6, 0.9), lin("ff8a2a"), 0.0, "light", n=8)
    P.box((0.14, 0.14, 6.0), (-6.5, 1.0, 5.22 + 3.0), STEEL, 0.5)
    P.box((2.2, 0.05, 1.3), (-5.35, 1.0, 5.22 + 5.2), TARPS[0], 0.0, "cloth", rot=(0, 6, 0))
    P.box((2.2, 0.06, 0.3), (-5.35, 1.0, 5.22 + 5.2), TARPS[3], 0.0, "cloth", rot=(0, 6, 0))
    P.cyl(0.95, 1.7, (5.6, 1.9, 5.22 + 0.95), lin("3e6f7a"), 0.45, n=12)
    for a in range(3):
        P.box((0.12, 0.12, 0.3), (5.6 + 0.7 * math.cos(a * 2.1), 1.9 + 0.7 * math.sin(a * 2.1), 5.22 + 0.05), STEEL, 0.8)
    # The walkway over the gate.
    z = 5.0
    for y in (-0.7, 0.7):
        P.box((8.6, 0.2, 0.34), (0, y, z), STEEL, 0.75)
        P.box((8.6, 0.08, 0.1), (0, y, z + 1.2), STEEL, 0.7)
        for i in range(5):
            P.box((0.1, 0.1, 1.1), (-4.0 + i * 2.0, y, z + 0.65), STEEL, 0.7)
    for i in range(4):
        P.beam((-4.2 + i * 2.1, -0.7, z), (-2.1 + i * 2.1, 0.7, z), 0.12, STEEL, 0.8)
    for i in range(6):
        P.box((1.4, 1.36, 0.08), (-3.6 + i * 1.44, 0, z + 0.22), tuple(c * rng.uniform(0.8, 1.1) for c in WOOD), 0.0,
              "wood", rot=(0, 0, rng.uniform(-1.5, 1.5)))
    # Sign board and banners on the outside face.
    P.box((4.4, 0.12, 1.15), (0, -0.86, z - 0.75), lin("d8cfb4"), 0.25, "wood")
    P.box((4.0, 0.14, 0.26), (0, -0.87, z - 0.45), lin("7a2f24"), 0.1, "wood")
    P.box((2.4, 0.14, 0.2), (-0.6, -0.87, z - 0.95), DARK, 0.0, "wood")
    for bx, colour in ((-3.3, TARPS[0]), (3.3, TARPS[0]), (-2.75, TARPS[2]), (2.75, TARPS[2])):
        P.box((0.5, 0.05, 2.6), (bx, -0.84, z - 1.45), colour, 0.0, "cloth", rot=(rng.uniform(-4, 4), rng.uniform(-3, 3), 0), top=0.8)
    # Leaves: the west one nearly shut, the east one standing open inwards.
    door_leaf(P, T(-4.05, 0.0, 0) @ R(0, 0, 8), 3.95, 4.3, rng)
    door_leaf(P, T(4.05, 0.0, 0) @ R(0, 0, 180 - 74), 3.95, 4.3, rng)
    for sx in (-1, 1):
        P.box((0.3, 0.3, 4.8), (sx * 4.12, 0.0, 2.4), STEEL, 0.8)
    P.finish()


def stall(name, seed, a, b):
    """A market stall, 3.2 x 2.2 m: counter to -Y, striped awning."""
    P = Piece(name, seed)
    rng = P.rng
    for px in (-1.5, 1.5):
        P.box((0.12, 0.12, 2.7), (px, 1.0, 1.35), WOOD, 0.0, "wood")
        P.box((0.12, 0.12, 2.1), (px, -1.0, 1.05), WOOD, 0.0, "wood")
    aw = T(0, -0.15, 2.5) @ R(-15, 0, 0)
    n = 7
    for i in range(n):
        w = 3.5 / n
        P.box((w, 2.9, 0.05), (-1.75 + (i + 0.5) * w, 0, rng.uniform(-0.015, 0.015)), a if i % 2 == 0 else b, 0.0, "cloth", aw)
    for i in range(n):
        w = 3.5 / n
        P.box((w * 0.92, 0.04, 0.3), (-1.75 + (i + 0.5) * w, -1.45, -0.16), a if i % 2 == 0 else b, 0.0, "cloth", aw, top=0.7)
    # Counter and goods.
    P.box((3.0, 0.7, 0.08), (0, -0.75, 0.95), WOOD, 0.0, "wood")
    P.box((3.0, 0.06, 0.9), (0, -1.05, 0.48), tuple(c * 0.8 for c in WOOD), 0.0, "wood")
    goods = [lin(h) for h in ("c8502e", "d9b23c", "6f9a3c", "8a4a8f", "d98a4a")]
    for i in range(4):
        P.box((0.55, 0.45, 0.16), (-1.15 + i * 0.76, -0.75, 1.07), WOOD, 0.0, "wood")
        P.box((0.46, 0.36, 0.1), (-1.15 + i * 0.76, -0.75, 1.17), goods[(i + seed) % len(goods)], 0.0, "cloth", top=0.8)
    for cx, cy, s in ((-1.9, 0.5, 0.7), (-2.0, -0.35, 0.55), (-1.9, 0.5, 0.5)):
        z = 0.35 if s != 0.5 else 0.95
        P.box((s, s, s), (cx, cy, z), tuple(c * rng.uniform(0.75, 1.05) for c in WOOD), 0.0, "wood", rot=(0, 0, rng.uniform(-12, 12)))
    for bx, by in ((2.0, 0.55), (2.05, -0.3)):
        P.cyl(0.3, 0.9, (bx, by, 0.45), rng.choice((RUST, PAINTS[1], PAINTS[5])), 0.7, n=10)
    P.box((2.6, 1.0, 0.5), (0, 0.4, 0.25), lin("6f6552"), 0.0, "cloth", top=0.9)
    P.finish()


def wreck(name, seed, paint, burnt):
    """One dead car left where it stopped, sunk on its rims."""
    P = Piece(name, seed)
    rng = P.rng
    colour = lin("2a2522") if burnt else paint
    wheels = tuple(1 if rng.random() < 0.45 else 0 for _ in range(4))
    M = T(0, 0, -0.16) @ R(rng.uniform(-4, 4), rng.uniform(-3, 3), 0)
    car(P, M, colour, rust=0.9 if burnt else rng.uniform(0.3, 0.55), wheels=wheels, glass=not burnt and rng.random() < 0.5,
        crush=rng.uniform(0.8, 1.0), hood=False)
    # The bonnet propped open, a door hanging.
    P.box((1.15, 1.4, 0.05), (1.05, 0, 1.4), colour, 0.5, "paint", M, rot=(0, -55, 0))
    P.box((1.0, 0.06, 0.7), (-0.15, -1.3, 0.7), colour, 0.45, "paint", M, rot=(0, 0, -50))
    if not wheels[0]:
        P.cyl(0.34, 0.24, (2.6, 1.3, 0.28), RUBBER, 0.0, "rubber", n=10, rot=(8, 0, 0))
    grass(P, -1.7, 1.2, 0.5)
    grass(P, 1.9, -1.2, 0.45)
    grass(P, 0.2, 1.3, 0.35)
    P.finish()


def road():
    """8 m of street: 8 m carriageway, kerbs, 3 m pavements of loose slabs."""
    P = Piece("road_8m", 5)
    rng = P.rng
    P.box((8.0, 8.2, 0.6), (0, 0, -0.25), ASPHALT, 0.0, "asphalt")
    # Older repair patches and the worn centre line.
    for _ in range(3):
        P.box((rng.uniform(1.0, 2.4), rng.uniform(0.8, 2.0), 0.02), (rng.uniform(-2.5, 2.5), rng.uniform(-2.8, 2.8), 0.052),
              tuple(c * rng.uniform(0.6, 0.8) for c in ASPHALT), 0.0, "asphalt", rot=(0, 0, rng.uniform(-8, 8)))
    for x in (-2.7, 1.3):
        P.box((2.2, 0.16, 0.02), (x + 1.1, 0.0, 0.055), lin("b9a24a"), 0.0, "paint_flat")
    for sy in (-1, 1):
        P.box((8.0, 0.12, 0.02), (0, sy * 3.7, 0.055), lin("a9a79c"), 0.0, "paint_flat")
    # Cracks: dark irregular strips.
    for _ in range(4):
        x, y = rng.uniform(-3.5, 3.5), rng.uniform(-3.5, 3.5)
        heading = rng.uniform(0, 180)
        for _ in range(rng.randint(3, 6)):
            length = rng.uniform(0.6, 1.3)
            heading += rng.uniform(-40, 40)
            dx, dy = math.cos(math.radians(heading)) * length, math.sin(math.radians(heading)) * length
            if abs(x + dx) > 3.9 or abs(y + dy) > 3.9:
                break
            P.box((length + 0.05, rng.uniform(0.07, 0.13), 0.02), (x + dx / 2, y + dy / 2, 0.056), DARK, 0.0, "dark", rot=(0, 0, heading))
            x, y = x + dx, y + dy
    for sy in (-1, 1):
        # Kerb stones, then the pavement slabs: each a little off true.
        for i in range(8):
            P.box((0.97, 0.3, 0.5), (-3.5 + i, sy * 4.15, 0.0 + rng.uniform(-0.02, 0.03)),
                  tuple(c * rng.uniform(0.85, 1.05) for c in CONCRETE), 0.0, "concrete", rot=(0, rng.uniform(-1.5, 1.5), rng.uniform(-1, 1)))
        P.box((8.0, 2.9, 0.4), (0, sy * 5.7, -0.12), lin("5a4f3e"), 0.0, "dirt")
        for i in range(4):
            for j in range(2):
                cx, cy = -3.0 + i * 2.0, sy * (5.0 + j * 1.45)
                if (i, j, sy) in ((1, 1, 1), (3, 0, -1)):
                    grass(P, cx, cy, 0.7)
                    grass(P, cx + 0.5, cy - 0.3, 0.5)
                    continue
                broken = rng.random() < 0.25
                P.box((1.94, 1.4, 0.12), (cx, cy, 0.16 + rng.uniform(-0.02, 0.04)),
                      tuple(c * rng.uniform(0.8, 1.08) for c in CONCRETE), 0.0, "concrete",
                      rot=(rng.uniform(-3, 3) if broken else rng.uniform(-0.6, 0.6), rng.uniform(-3, 3) if broken else 0, rng.uniform(-1.5, 1.5)))
        for _ in range(3):
            grass(P, rng.uniform(-3.8, 3.8), sy * 3.95, 0.3)
    P.finish()


def main():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob)
    car_wall()
    gate()
    stall("stall_a", 3, TARPS[0], TARPS[3])
    stall("stall_b", 4, TARPS[1], TARPS[2])
    wreck("wreck_a", 7, PAINTS[1], False)
    wreck("wreck_b", 8, PAINTS[2], False)
    wreck("wreck_c", 9, PAINTS[0], True)
    road()
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=os.path.abspath(OUT), export_format="GLB", export_yup=True,
                              export_vertex_color="MATERIAL", export_all_vertex_colors=False,
                              export_active_vertex_color_when_no_material=True, export_texcoords=True,
                              export_normals=True, export_apply=True)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
