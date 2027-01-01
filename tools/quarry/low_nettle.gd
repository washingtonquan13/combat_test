extends SceneTree

# Makes the quarry's nettles: low plants of 32 to 143 triangles. The scan they
# come from (assets/level/forest/models/nettle_plant.glb) spends 120 to 270 on
# every leaf and has no stem on most plants. Here a leaf is a blade of six
# triangles, folded along its rib and bent half way down it, on a petiole of
# two; the top sprig is three folded leaflets; a three-sided stem carries them.
# Every leaf sits, folds and droops where the scan's does (the points are fitted
# to the scan's own by least squares) and wears the scan's texture.
#
#   godot --path . --headless -s tools/quarry/low_nettle.gd
#
# rewrites world/goblin_quarry/meshes/nettle_plant_*.res at the same paths, size
# and origin, so the placed plants in terrain.scn take them as they are. The
# bake calls low() itself (_meshes_of() in bake_goblin_quarry.gd).

const PlantWind := preload("res://tools/quarry/scanned_plant_wind.gd")
const FILE := "nettle_plant"
const SCAN := "res://assets/level/forest/models/nettle_plant.glb"
const OUT := "res://world/goblin_quarry/meshes/"

const SIZE := 1024.0  # the texture the outlines below are measured on
# Each leaf drawn in the texture: where the petiole meets it, two corners down
# one side, the tip, two corners back up the other. Drawn round the leaf's
# alpha and clear of the scan's stray scraps.
const LEAVES := {
	"a": [Vector2(176, 154), Vector2(177, 88), Vector2(100, 61), Vector2(6, 128), Vector2(67, 242), Vector2(142, 256)],
	"b": [Vector2(539, 225), Vector2(534, 211), Vector2(416, 149), Vector2(339, 309), Vector2(493, 359), Vector2(545, 244)],
	"c": [Vector2(225, 377), Vector2(224, 372), Vector2(115, 299), Vector2(18, 418), Vector2(115, 490), Vector2(215, 435)],
	"d": [Vector2(554, 398), Vector2(511, 475), Vector2(525, 521), Vector2(641, 599), Vector2(676, 425), Vector2(591, 394)],
	"e": [Vector2(192, 649), Vector2(225, 597), Vector2(102, 570), Vector2(2, 629), Vector2(117, 748), Vector2(189, 700)],
	"f": [Vector2(767, 643), Vector2(714, 633), Vector2(620, 693), Vector2(595, 742), Vector2(694, 764), Vector2(793, 722)],
	"g": [Vector2(845, 635), Vector2(815, 717), Vector2(874, 748), Vector2(1015, 733), Vector2(983, 657), Vector2(946, 621)],
	"h": [Vector2(497, 852), Vector2(578, 856), Vector2(609, 763), Vector2(496, 620), Vector2(366, 763), Vector2(390, 848)],
	"i": [Vector2(131, 851), Vector2(173, 820), Vector2(98, 749), Vector2(26, 813), Vector2(49, 917), Vector2(154, 909)],
	"j": [Vector2(339, 879), Vector2(300, 891), Vector2(318, 942), Vector2(396, 941), Vector2(424, 857), Vector2(342, 845)],
	"k": [Vector2(824, 866), Vector2(818, 884), Vector2(858, 964), Vector2(1005, 892), Vector2(905, 789), Vector2(822, 787)],
	"l": [Vector2(639, 919), Vector2(626, 949), Vector2(673, 954), Vector2(706, 903), Vector2(668, 880), Vector2(628, 908)],
}
# The two top sprigs, three leaflets each: foot, one side, tip, other side.
const SPRIGS := [
	[
		[Vector2(442, 551), Vector2(391, 522), Vector2(300, 416), Vector2(331, 519)],
		[Vector2(442, 551), Vector2(366, 530), Vector2(321, 526), Vector2(366, 558)],
		[Vector2(442, 551), Vector2(330, 551), Vector2(279, 648), Vector2(399, 565)],
	], [
		[Vector2(820, 449), Vector2(923, 391), Vector2(934, 277), Vector2(862, 410)],
		[Vector2(820, 449), Vector2(901, 416), Vector2(942, 444), Vector2(890, 444)],
		[Vector2(820, 449), Vector2(925, 440), Vector2(976, 535), Vector2(896, 472)],
	],
]
const STEM := Rect2(478, 989, 120, 19)     # the one stretch of stem the scan uses; the petioles wear it too
const STEM_RADIUS := 0.0015                # of the tallest plant's foot; the plants are placed at 4.5 to 8 times
const ONE_LEAF := 0.01                     # halves whose ribs lie closer than this are one leaf; others are 0.016 or more apart
const PETIOLE_WIDTH := 0.0017
const SHOOT := 0.009                       # a petiole starting farther than this from the stem grows on a side shoot


func _init() -> void:
	var scene: Node = (load(SCAN) as PackedScene).instantiate()
	var i := 0
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := low(mi.mesh)
		PlantWind.apply(mesh)
		var path := OUT + "%s_%d.res" % [FILE, i]
		if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("can't save %s" % path)
			quit(1)
			return
		print("%s: %d triangles (the scan %d), %s, the scan %s" % [path, _tris(mesh), _tris(mi.mesh), mesh.get_aabb(), mi.mesh.get_aabb()])
		i += 1
	scene.free()
	quit()


static func _tris(mesh: Mesh) -> int:
	return mesh.surface_get_array_index_len(0) / 3


## The low plant that stands for a scanned one, in the scan's material.
static func low(scan: Mesh) -> ArrayMesh:
	var a := scan.surface_get_arrays(0)
	var pieces := _pieces(a)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var joints: Array[Vector3] = []   # where the petioles leave the stem
	var feet: Array[Vector3] = []     # where they meet their blades
	var top := Vector3.INF
	var has_stem := false
	# Most leaves are two pieces of the scan, one each side of the rib; a few
	# are one side alone.
	var halves := {}
	for p: Dictionary in pieces:
		if p.kind == "stem":
			has_stem = true
		elif p.kind.begins_with("sprig"):
			var foot := _sprig(st, p, SPRIGS[int(p.kind)])
			if top == Vector3.INF or foot.y > top.y:
				top = foot
		elif p.both:
			_leaf(st, p, LEAVES[p.kind], joints, feet)
		else:
			halves.get_or_add(p.kind, []).append(p)
	for kind: String in halves:
		var list: Array = halves[kind]
		while not list.is_empty():
			var p: Dictionary = list.pop_back()
			var best := -1
			for j in list.size():
				if best < 0 or _apart(p, list[j], kind) < _apart(p, list[best], kind):
					best = j
			if best >= 0 and _apart(p, list[best], kind) < ONE_LEAF:
				var q: Dictionary = list.pop_at(best)
				for ch in ["at", "normal", "uv"]:
					p[ch].append_array(q[ch])
				p.both = true
			_leaf(st, p, LEAVES[kind], joints, feet)
	if top == Vector3.INF and has_stem:
		for j in joints:
			if top == Vector3.INF or j.y > top.y:
				top = j
	var rings := []
	if top != Vector3.INF:
		rings = _stem(st, joints, top)
	for i in joints.size():
		_petiole(st, joints[i], feet[i], rings)
	st.generate_tangents()
	st.index()
	var out := st.commit()
	out.resource_name = scan.resource_name
	out.surface_set_material(0, scan.surface_get_material(0))
	return out


## The scan's separate pieces, each with the drawing it wears.
static func _pieces(a: Array) -> Array[Dictionary]:
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normal: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var boss := PackedInt32Array()
	boss.resize(at.size())
	var first := {}
	for i in at.size():
		boss[i] = first.get_or_add([at[i].snapped(Vector3.ONE * 1e-6), uv[i].snapped(Vector2.ONE * 1e-6)], i)
	for f in range(0, index.size(), 3):
		for j in [1, 2]:
			boss[_top_of(boss, index[f + j])] = _top_of(boss, index[f])
	var found := {}
	for i in at.size():
		var p: Dictionary = found.get_or_add(_top_of(boss, i), {"at": PackedVector3Array(), "normal": PackedVector3Array(), "uv": PackedVector2Array()})
		p.at.append(at[i])
		p.normal.append(normal[i])
		p.uv.append(uv[i] * SIZE)
	var out: Array[Dictionary] = []
	for p: Dictionary in found.values():
		var mid := Vector2.ZERO
		for q: Vector2 in p.uv:
			mid += q / p.uv.size()
		p.kind = ""
		if STEM.has_point(mid):
			p.kind = "stem"
		for s in SPRIGS.size():
			var far := 0.0
			for q: Vector2 in p.uv:
				far = maxf(far, q.distance_to(SPRIGS[s][0][0]))
			if mid.distance_to(SPRIGS[s][1][1]) < 75.0 and far < 210.0:
				p.kind = "sprig%d" % s
		if p.kind == "":
			var near := INF
			for k: String in LEAVES:
				var d := mid.distance_to((LEAVES[k][0] + LEAVES[k][3]) * 0.5)
				if d < near:
					near = d
					p.kind = k
			# Which side of the rib it lies on, or both.
			var foot: Vector2 = LEAVES[p.kind][0]
			var along: Vector2 = (LEAVES[p.kind][3] - foot).normalized()
			var lo := 0.0
			var hi := 0.0
			for q: Vector2 in p.uv:
				if (q - foot).dot(along) > 0.0:
					lo = minf(lo, along.cross(q - foot))
					hi = maxf(hi, along.cross(q - foot))
			p.both = minf(-lo, hi) > 0.5 * maxf(-lo, hi)
			p.side = hi > -lo
		out.append(p)
	return out


static func _top_of(boss: PackedInt32Array, i: int) -> int:
	while boss[i] != i:
		i = boss[i]
	return i


## How far apart two half leaves lie along the rib they would share.
static func _apart(p: Dictionary, q: Dictionary, kind: String) -> float:
	var sum := 0.0
	for k in [0, 3]:
		sum += _nearest(p, LEAVES[kind][k]).distance_to(_nearest(q, LEAVES[kind][k]))
	return sum


static func _nearest(p: Dictionary, to: Vector2) -> Vector3:
	var best := 0
	for i in p.uv.size():
		if p.uv[i].distance_squared_to(to) < p.uv[best].distance_squared_to(to):
			best = i
	return p.at[best]


## Six triangles round the middle of the rib (three for half a leaf), and
## notes where its petiole runs from and to.
static func _leaf(st: SurfaceTool, p: Dictionary, outline: Array, joints: Array[Vector3], feet: Array[Vector3]) -> void:
	var pts := PackedVector2Array(outline)
	pts.append((pts[0] + pts[3]) * 0.5)
	var tris := PackedInt32Array([0, 1, 6, 1, 2, 6, 2, 3, 6, 3, 4, 6, 4, 5, 6, 5, 0, 6])
	if not p.both:
		var first: bool = ((pts[3] - pts[0]).cross(pts[2] - pts[0]) > 0.0) == p.side
		tris = tris.slice(0, 9) if first else tris.slice(9)
	# The blade's points only: the petiole's would pull on the blade's foot.
	var keep := PackedInt32Array()
	var far := 0
	for i in p.uv.size():
		if p.uv[i].distance_squared_to(pts[3]) > p.uv[far].distance_squared_to(pts[3]):
			far = i
		if Geometry2D.is_point_in_polygon(p.uv[i], pts.slice(0, 6)):
			keep.append(i)
	var fit := _fit(p, keep, pts, tris)
	_put(st, fit, pts, tris)
	joints.append(p.at[far])
	# A little way in along the rib, so no gap shows at the blade's corner.
	feet.append(fit[0][0].lerp(fit[0][6], 0.12))


## A flat strip of two triangles, face to the sky, from the middle of the stem.
static func _petiole(st: SurfaceTool, from: Vector3, to: Vector3, rings: Array) -> void:
	for s in rings.size() - 1:
		var a: Vector3 = rings[s][0]
		var b: Vector3 = rings[s + 1][0]
		if from.y >= a.y and from.y <= b.y:
			var on := a.lerp(b, (from.y - a.y) / (b.y - a.y))
			if on.distance_to(from) < SHOOT:
				from = on
	var side := (to - from).cross(Vector3.UP).normalized() * PETIOLE_WIDTH * 0.5
	var up := side.cross(to - from).normalized()
	var at := [from - side, from + side, to + side * 0.8, to - side * 0.8]
	var px := [STEM.position, STEM.position + Vector2(0.0, STEM.size.y), STEM.end, STEM.position + Vector2(STEM.size.x, 0.0)]
	for c: Array in [[0, 1, 2], [0, 2, 3]]:
		_triangle(st, c.map(func(i: int) -> Vector3: return at[i]), [up, up, up], c.map(func(i: int) -> Vector2: return px[i]))


## Two triangles a leaflet, folded along the rib. Returns the foot.
static func _sprig(st: SurfaceTool, p: Dictionary, leaflets: Array) -> Vector3:
	var mine: Array[PackedInt32Array] = [[], [], []]
	for i in p.uv.size():
		var best := 0
		var near := INF
		for l in 3:
			var d: float = p.uv[i].distance_to(Geometry2D.get_closest_point_to_segment(p.uv[i], leaflets[l][0], leaflets[l][2]))
			if d < near:
				near = d
				best = l
		mine[best].append(i)
	for l in 3:
		var pts := PackedVector2Array(leaflets[l])
		var tris := PackedInt32Array([0, 1, 2, 0, 2, 3])
		_put(st, _fit(p, mine[l], pts, tris), pts, tris)
	return _nearest(p, leaflets[0][0])


## Where the flat points `pts` must stand so that the triangles between them
## pass closest to the scan's points `keep`: [places, normals].
static func _fit(p: Dictionary, keep: PackedInt32Array, pts: PackedVector2Array, tris: PackedInt32Array) -> Array:
	var n := pts.size()
	var rows: Array[PackedFloat64Array] = []
	var place: Array[Vector3] = []
	var face: Array[Vector3] = []
	for i in n:
		# A light pull to the scan's nearest point holds a corner that has few.
		var row := PackedFloat64Array()
		row.resize(n)
		row[i] = 0.15
		rows.append(row)
		var nearest := 0
		for j in p.uv.size():
			if p.uv[j].distance_squared_to(pts[i]) < p.uv[nearest].distance_squared_to(pts[i]):
				nearest = j
		place.append(p.at[nearest] * 0.15)
		face.append(p.normal[nearest] * 0.15)
	for k in keep:
		var best := Vector3.ZERO
		var tri := 0
		var worst := -INF
		for t in range(0, tris.size(), 3):
			var w := _weights(p.uv[k], pts[tris[t]], pts[tris[t + 1]], pts[tris[t + 2]])
			var least := minf(w.x, minf(w.y, w.z))
			if least > worst:
				worst = least
				best = w
				tri = t
		if worst < -0.3:
			continue
		for i in 3:
			for j in 3:
				rows[tris[tri + i]][tris[tri + j]] += best[i] * best[j]
			place[tris[tri + i]] += p.at[k] * best[i]
			face[tris[tri + i]] += p.normal[k] * best[i]
	# Gauss; the table is symmetric and its diagonal never zero.
	for i in n:
		for r in range(i + 1, n):
			var f := rows[r][i] / rows[i][i]
			for c in range(i, n):
				rows[r][c] -= f * rows[i][c]
			place[r] -= place[i] * f
			face[r] -= face[i] * f
	for i in range(n - 1, -1, -1):
		for c in range(i + 1, n):
			place[i] -= place[c] * rows[i][c]
			face[i] -= face[c] * rows[i][c]
		place[i] /= rows[i][i]
		face[i] /= rows[i][i]
	for i in n:
		face[i] = face[i].normalized()
	return [place, face]


static func _weights(q: Vector2, a: Vector2, b: Vector2, c: Vector2) -> Vector3:
	var all := (b - a).cross(c - a)
	return Vector3((b - q).cross(c - q), (c - q).cross(a - q), (a - q).cross(b - q)) / all


static func _put(st: SurfaceTool, fit: Array, pts: PackedVector2Array, tris: PackedInt32Array) -> void:
	for t in range(0, tris.size(), 3):
		var c := [tris[t], tris[t + 1], tris[t + 2]]
		_triangle(st, c.map(func(i: int) -> Vector3: return fit[0][i]), c.map(func(i: int) -> Vector3: return fit[1][i]), c.map(func(i: int) -> Vector2: return pts[i]))


## One triangle, wound so its front is the side its normals are on: the shader
## draws both sides and turns the normal over on the back.
static func _triangle(st: SurfaceTool, at: Array, normal: Array, px: Array) -> void:
	var front: Vector3 = (at[2] - at[0]).cross(at[1] - at[0])
	var order := [0, 1, 2] if front.dot(normal[0] + normal[1] + normal[2]) > 0.0 else [2, 1, 0]
	for i: int in order:
		st.set_normal(normal[i])
		st.set_uv(px[i] / SIZE)
		st.add_vertex(at[i])


## Three sides from the ground through the middle of the petioles' feet to the
## top, narrowing. Returns its rings, [middle, radius], from the ground up.
static func _stem(st: SurfaceTool, joints: Array[Vector3], top: Vector3) -> Array:
	var low_mid := Vector3.ZERO
	var mid := Vector3.ZERO
	var lows := 0
	var mids := 0
	for j in joints:
		if j.y < top.y * 0.3:
			low_mid += j
			lows += 1
		elif j.y < top.y * 0.75:
			mid += j
			mids += 1
	var foot := low_mid / lows if lows else Vector3.ZERO
	foot.y = -0.003
	mid = mid / mids if mids else foot.lerp(top, 0.5)
	var radius := STEM_RADIUS * lerpf(0.6, 1.0, clampf(top.y / 0.19, 0.0, 1.0))
	var rings := [[foot, radius], [mid, radius * 0.8], [top, radius * 0.45]]
	for s in 2:
		for k in 3:
			var quad := []
			for c: Array in [[s, k], [s, k + 1], [s + 1, k + 1], [s + 1, k]]:
				var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * c[1] / 3.0)
				var along: float = (rings[c[0]][0].y - foot.y) / (top.y - foot.y)
				quad.append([rings[c[0]][0] + out * rings[c[0]][1], out, STEM.position + STEM.size * Vector2(along, c[1] / 3.0)])
			for c: Array in [[0, 1, 2], [0, 2, 3]]:
				_triangle(st, c.map(func(i: int) -> Vector3: return quad[i][0]), c.map(func(i: int) -> Vector3: return quad[i][1]), c.map(func(i: int) -> Vector2: return quad[i][2]))
	return rings
