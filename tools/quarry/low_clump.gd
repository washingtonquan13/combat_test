extends SceneTree

# Makes the quarry's grass clumps and celandine: low plants of 28 to 150
# triangles, from scans of up to 4,000. Every blade, leaf and stem of the scan is
# a piece of its own. A blade becomes a strip that tapers to a point, with a
# joint only where it bends most; the whole clump shares one budget, so a long
# curling blade gets joints and a short straight one is a single triangle. A
# clump with more blades than the budget can draw keeps the ones that spread
# widest and broadens them. A forked stem is taken apart into blades; leaves and
# seed heads are taken down corner by corner instead. A celandine flower, 12
# modelled petals and a hundred stamens in the scan, is a cupped card with the
# texture's own picture of a flower.
#
#   godot --path . --headless -s tools/quarry/low_clump.gd
#
# rewrites world/goblin_quarry/meshes/ celandine_01_*, grass_medium_01_* and
# grass_medium_02_*.res at the same paths, size and origin. The bake calls low()
# itself (_meshes_of() in bake_goblin_quarry.gd).

const PlantWind := preload("res://tools/quarry/scanned_plant_wind.gd")
const FILES := ["celandine_01", "grass_medium_01", "grass_medium_02"]
const SCANS := "res://assets/level/forest/models/"
const OUT := "res://world/goblin_quarry/meshes/"

const BUDGET := 150          # triangles a clump; a scan under it stays as it is
const PER_BLADE := 2.0       # triangles a blade gets on average: more blades matter more than more joints
const BROADEST := 1.8        # how much wider a blade may get for the ones left out
const INSIDE := 0.8          # how much of its width a strip wears: the texture beside a blade is scraps
const SLIM := 0.13           # a piece narrower than this share of its length is a blade
const PER_HEAD := 12         # triangles for a seed head among blades
const SMALL_PETAL := 0.085   # a flower's petals and stamens lie in one corner of the texture, each smaller than this
const PETALS := Rect2(0.0, 0.64, 0.283, 0.27)
const FLOWER_GAP := 0.012    # parts of one flower lie closer than this to each other
# The textures' pictures of whole flowers: middle and half width, 1024 to the side.
const FLOWERS := [Vector3(352.5, 824, 69), Vector3(522, 890, 58)]


func _init() -> void:
	for file: String in FILES:
		var scene: Node = (load(SCANS + file + ".glb") as PackedScene).instantiate()
		var i := 0
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			var mesh := low(mi.mesh)
			PlantWind.apply(mesh)
			var path := OUT + "%s_%d.res" % [file, i]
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


## The low clump that stands for a scanned one, in the scan's material.
static func low(scan: Mesh) -> ArrayMesh:
	var a := scan.surface_get_arrays(0)
	var all := _pieces(a)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var budget := BUDGET
	var pieces: Array[Dictionary] = []
	var petals: Array[Dictionary] = []
	for p in all:
		(petals if p.petal else pieces).append(p)
	var flowers := _flowers(petals)
	for i in flowers.size():
		_flower(st, flowers[i], FLOWERS[i % FLOWERS.size()])
		budget -= 4

	var count := 0
	for p in pieces:
		count += p.tris.size()
	if count > budget:
		var blades: Array[Dictionary] = []
		var rest: Array[Dictionary] = []
		for p in pieces:
			_line(p)
		if pieces.filter(func(p: Dictionary) -> bool: return p.slim).size() * 2 < pieces.size():
			rest = pieces
		else:
			var single: Array[Dictionary] = []
			for p in pieces:
				if p.slim:
					single.append(p)
				else:
					single.append_array(_unfork(p))
			for p in _spread(single, ceili(budget / PER_BLADE)):
				(blades if p.slim else rest).append(p)
		# The seed heads first, the blades share what is left.
		var left: int = budget if blades.is_empty() else mini(budget / 2, rest.size() * PER_HEAD)
		count = 0
		for p in rest:
			p.cuts = _cuts(p)
			p.done = 0
			count += p.tris.size()
		# The cheapest next cut of any piece, until they are in budget.
		while count > left:
			var best := {}
			for p in rest:
				if p.done < p.cuts.size() and (best.is_empty() or p.cuts[p.done].cost < best.cuts[best.done].cost):
					best = p
			if best.is_empty():
				break
			count -= best.cuts[best.done].lost
			best.done += 1
		for p in rest:
			p.tris = _cut(p, p.done)
		_strips(st, blades, budget - count)
		pieces = rest
	for p in pieces:
		for t: PackedInt32Array in p.tris:
			for i in t:
				st.set_normal(p.normal[i])
				st.set_uv(p.uv[i])
				st.add_vertex(p.at[i])
	st.generate_tangents()
	st.index()
	var out := st.commit()
	out.resource_name = scan.resource_name
	out.surface_set_material(0, scan.surface_get_material(0))
	return out


## The scan's separate pieces, welded: {at, normal, uv, tris, petal}.
static func _pieces(a: Array) -> Array[Dictionary]:
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normal: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var same := PackedInt32Array()
	var boss := PackedInt32Array()
	same.resize(at.size())
	boss.resize(at.size())
	var first := {}
	for i in at.size():
		same[i] = first.get_or_add([at[i].snapped(Vector3.ONE * 1e-6), uv[i].snapped(Vector2.ONE * 1e-6)], i)
		boss[i] = same[i]
	for f in range(0, index.size(), 3):
		for j in [1, 2]:
			boss[_top_of(boss, same[index[f + j]])] = _top_of(boss, same[index[f]])
	var found := {}
	for f in range(0, index.size(), 3):
		var t := PackedInt32Array([same[index[f]], same[index[f + 1]], same[index[f + 2]]])
		if t[0] == t[1] or t[1] == t[2] or t[2] == t[0]:
			continue
		var p: Dictionary = found.get_or_add(_top_of(boss, t[0]), {"at": PackedVector3Array(), "normal": PackedVector3Array(), "uv": PackedVector2Array(), "tris": [], "own": {}})
		for j in 3:
			if not p.own.has(t[j]):
				p.own[t[j]] = p.at.size()
				p.at.append(at[t[j]])
				p.normal.append(normal[t[j]])
				p.uv.append(uv[t[j]])
			t[j] = p.own[t[j]]
		p.tris.append(t)
	var out: Array[Dictionary] = []
	for p: Dictionary in found.values():
		var box := Rect2(p.uv[0], Vector2.ZERO)
		for q: Vector2 in p.uv:
			box = box.expand(q)
		p.petal = PETALS.encloses(box) and maxf(box.size.x, box.size.y) < SMALL_PETAL
		out.append(p)
	return out


static func _top_of(boss: PackedInt32Array, i: int) -> int:
	while boss[i] != i:
		i = boss[i]
	return i


# ---------------------------------------------------------------- which blades

static func _area(p: Dictionary) -> float:
	var sum := 0.0
	for t: PackedInt32Array in p.tris:
		sum += (p.at[t[1]] - p.at[t[0]]).cross(p.at[t[2]] - p.at[t[0]]).length() * 0.5
	return sum


## `want` of the pieces, each next one the farthest in root and tip from those
## already taken, broadened to cover what the rest covered.
static func _spread(pieces: Array[Dictionary], want: int) -> Array[Dictionary]:
	if pieces.size() <= want:
		return pieces
	var ends := []
	var total := 0.0
	var first := 0
	for i in pieces.size():
		var at: PackedVector3Array = pieces[i].at
		var root := at[0]
		var tip := at[0]
		for q in at:
			if q.y < root.y:
				root = q
		for q in at:
			if q.distance_squared_to(root) > tip.distance_squared_to(root):
				tip = q
		ends.append([root, tip])
		total += _area(pieces[i])
		if tip.y > ends[first][1].y:
			first = i
	var out: Array[Dictionary] = []
	var gap := PackedFloat32Array()
	gap.resize(pieces.size())
	gap.fill(INF)
	var next := first
	var kept := 0.0
	while out.size() < want:
		out.append(pieces[next])
		kept += _area(pieces[next])
		var mine: Array = ends[next]
		gap[next] = -1.0
		for i in pieces.size():
			if gap[i] >= 0.0:
				gap[i] = minf(gap[i], ends[i][0].distance_to(mine[0]) + ends[i][1].distance_to(mine[1]))
				if gap[next] < gap[i]:
					next = i
	var wider := minf(total / kept, BROADEST)
	for p in out:
		p.wider = wider
	return out


# ---------------------------------------------------------------- blades as strips

const STOPS := 24

## Slices a piece across at STOPS places from one end to the other. Sets
## p.slices, each [left, right] of [place, normal, texture place], and p.slim.
static func _line(p: Dictionary) -> void:
	# The way along, measured over the surface from the end nearest the ground.
	p.slices = []
	p.slim = false
	var near := _nearby(p)
	var start := 0
	for i in p.at.size():
		if p.at[i].y < p.at[start].y:
			start = i
	var far := _ways(near, start)
	if INF in far:
		return
	var ends := [0, 0]
	for i in far.size():
		if far[i] > far[ends[0]]:
			ends[0] = i
	far = _ways(near, ends[0])
	for i in far.size():
		if far[i] > far[ends[1]]:
			ends[1] = i
	if p.at[ends[1]].y < p.at[ends[0]].y:
		far = _ways(near, ends[1])
		ends.reverse()
	var long: float = far[ends[1]]
	var widest := 0.0
	for k in STOPS:
		var want := long * lerpf(0.01, 0.99, k / (STOPS - 1.0))
		var hits := []
		for t: PackedInt32Array in p.tris:
			for j in 3:
				var a := t[j]
				var b := t[(j + 1) % 3]
				if (far[a] <= want) != (far[b] <= want):
					var f := (want - far[a]) / (far[b] - far[a])
					hits.append([p.at[a].lerp(p.at[b], f), p.normal[a].lerp(p.normal[b], f), p.uv[a].lerp(p.uv[b], f)])
		if hits.size() < 2:
			continue
		# The two outermost, kept on their own sides from slice to slice.
		var pair := [hits[0], hits[0]]
		for round in 2:
			for h: Array in hits:
				if h[2].distance_to(pair[0][2]) > pair[1][2].distance_to(pair[0][2]):
					pair[1] = h
			pair.reverse()
		if not p.slices.is_empty():
			var was: Array = p.slices.back()
			if (pair[1][0] - pair[0][0]).dot(was[1][0] - was[0][0]) < 0.0:
				pair.reverse()
		widest = maxf(widest, pair[0][0].distance_to(pair[1][0]))
		p.slices.append(pair)
	p.slim = p.slices.size() >= 3 and widest < long * SLIM


## A forked piece as single blades. The longest runs from the root to its tip;
## each next one is what the others left, out to its own farthest tip. What has
## no fork (a seed head) comes back whole.
static func _unfork(p: Dictionary) -> Array[Dictionary]:
	var near := _nearby(p)
	var start := 0
	for i in p.at.size():
		if p.at[i].y < p.at[start].y:
			start = i
	var far := _ways(near, start)
	var long := 0.0
	for d in far:
		long = maxf(long, d)
	var branch := PackedInt32Array()
	branch.resize(p.at.size())
	branch.fill(-1)
	var count := 0
	while count < 8:
		var tip := -1
		for i in far.size():
			if branch[i] < 0 and (tip < 0 or far[i] > far[tip]):
				tip = i
		if tip < 0:
			break
		# On the way to this tip: going by here is no detour.
		var back := _ways(near, tip)
		for i in far.size():
			if branch[i] < 0 and far[i] + back[i] < far[tip] + long * 0.04:
				branch[i] = count
		count += 1
	var out: Array[Dictionary] = []
	for b in count:
		var mine := []
		for t: PackedInt32Array in p.tris:
			if int(branch[t[0]] == b) + int(branch[t[1]] == b) + int(branch[t[2]] == b) >= 2:
				mine.append(t)
		if mine.size() < 3:
			continue
		var q := _own_corners(p, mine)
		_line(q)
		if q.slim:
			out.append(q)
	if out.size() < 2:
		out.assign([p])
	return out


## Some of a piece's triangles, with only the corners they use.
static func _own_corners(p: Dictionary, tris: Array) -> Dictionary:
	var own := {}
	var q := {"at": PackedVector3Array(), "normal": PackedVector3Array(), "uv": PackedVector2Array(), "tris": [], "petal": false}
	for t: PackedInt32Array in tris:
		var c := PackedInt32Array()
		for i in t:
			if not own.has(i):
				own[i] = q.at.size()
				q.at.append(p.at[i])
				q.normal.append(p.normal[i])
				q.uv.append(p.uv[i])
			c.append(own[i])
		q.tris.append(c)
	return q


## For every corner, its neighbours and how far they are.
static func _nearby(p: Dictionary) -> Array:
	var near := []
	for i in p.at.size():
		near.append({})
	for e: Vector2i in _edges(p.tris):
		var d: float = p.at[e.x].distance_to(p.at[e.y])
		near[e.x][e.y] = d
		near[e.y][e.x] = d
	return near


static func _ways(near: Array, from: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(near.size())
	out.fill(INF)
	out[from] = 0.0
	var todo := [from]
	while not todo.is_empty():
		var i: int = todo.pop_front()
		for j: int in near[i]:
			if out[i] + near[i][j] < out[j] - 1e-9:
				out[j] = out[i] + near[i][j]
				todo.append(j)
	return out


## Strips from root to tip. All start straight; the joint that mends the worst
## bend of any blade comes next, until the budget is spent.
static func _strips(st: SurfaceTool, blades: Array[Dictionary], budget: int) -> void:
	for p in blades:
		p.stops = [0, p.slices.size() - 1]
		p.worst = _worst(p)
		budget -= 1
	while budget >= 2 and not blades.is_empty():
		var best := blades[0]
		for p in blades:
			if p.worst[0] > best.worst[0]:
				best = p
		if best.worst[1] < 0:
			break
		best.stops.append(best.worst[1])
		best.stops.sort()
		best.worst = _worst(best)
		budget -= 2
	for p in blades:
		var run := _straight_run(p)
		var rows := []
		for k in p.stops.size():
			var f: float = float(p.stops[k]) / (p.slices.size() - 1)
			var pair: Array = p.slices[p.stops[k]]
			var mid: Vector3 = (pair[0][0] + pair[1][0]) * 0.5
			var from: Array = p.slices[run.x]
			var to: Array = p.slices[run.y]
			var mid_uv: Vector2 = (from[0][2] + from[1][2]).lerp(to[0][2] + to[1][2], f) * 0.5
			if k == p.stops.size() - 1:
				rows.append([[mid, (pair[0][1] + pair[1][1]).normalized(), mid_uv]])
				break
			# As broad as the blade is between the joints on either side.
			var widths := []
			for i in range(p.stops[maxi(k - 1, 0)], p.stops[k + 1] + 1):
				widths.append(p.slices[i][0][0].distance_to(p.slices[i][1][0]))
			widths.sort()
			var half: Vector3 = (pair[1][0] - pair[0][0]).normalized() * widths[int(widths.size() * 0.5)] * 0.5 * p.get("wider", 1.0)
			var half_uv: Vector2 = (from[1][2] - from[0][2]).lerp(to[1][2] - to[0][2], f) * 0.5 * INSIDE
			rows.append([[mid - half, pair[0][1].normalized(), mid_uv - half_uv], [mid + half, pair[1][1].normalized(), mid_uv + half_uv]])
		for k in rows.size() - 1:
			_triangle(st, [rows[k][0], rows[k][1], rows[k + 1][0]])
			if rows[k + 1].size() == 2:
				_triangle(st, [rows[k][1], rows[k + 1][1], rows[k + 1][0]])


## The longest stretch of a blade's drawing that is straight enough for a strip
## to lie on without leaving it, as two slices. The strip wears that stretch over
## its whole length, so where the blade bends and where its drawing bends no
## longer have to agree.
static func _straight_run(p: Dictionary) -> Vector2i:
	var mids := PackedVector2Array()
	var halves := PackedFloat32Array()
	for c: Array in p.slices:
		mids.append((c[0][2] + c[1][2]) * 0.5)
		halves.append(c[0][2].distance_to(c[1][2]) * 0.5)
	var out := Vector2i(0, 1)
	var longest := 0.0
	for a in mids.size():
		for b in range(a + 1, mids.size()):
			if mids[a].distance_to(mids[b]) <= longest:
				continue
			var on := true
			for k in range(a + 1, b):
				var f := float(k - a) / (b - a)
				if mids[k].distance_to(Geometry2D.get_closest_point_to_segment(mids[k], mids[a], mids[b])) > halves[k] - lerpf(halves[a], halves[b], f) * INSIDE + halves[k] * 0.1:
					on = false
					break
			if on:
				longest = mids[a].distance_to(mids[b])
				out = Vector2i(a, b)
	return out


## The slice farthest from the straight lines between a blade's stops: [how far, which].
static func _worst(p: Dictionary) -> Array:
	var out := [0.0, -1]
	for s in p.stops.size() - 1:
		var a: Array = p.slices[p.stops[s]]
		var b: Array = p.slices[p.stops[s + 1]]
		for k in range(p.stops[s] + 1, p.stops[s + 1]):
			var c: Array = p.slices[k]
			var f: float = float(k - p.stops[s]) / (p.stops[s + 1] - p.stops[s])
			var off: float = ((a[0][0] + a[1][0]).lerp(b[0][0] + b[1][0], f) - c[0][0] - c[1][0]).length() * 0.5
			if off > out[0]:
				out = [off, k]
	return out


## Corners are [place, normal, texture place]; the front is where the normals are.
static func _triangle(st: SurfaceTool, c: Array) -> void:
	if (c[2][0] - c[0][0]).cross(c[1][0] - c[0][0]).dot(c[0][1] + c[1][1] + c[2][1]) < 0.0:
		c.reverse()
	for v: Array in c:
		st.set_normal(v[1])
		st.set_uv(v[2])
		st.add_vertex(v[0])


# ---------------------------------------------------------------- fewer corners

## Every cut that takes a piece down, in order: {from, to, lost, cost}. A cut
## draws one corner into its neighbour. Its cost is how far that moves the
## surface and its edge, in space and in the texture together (a quadric over
## x, y, z, u, v), so a blade bent in space or in the picture keeps its bend.
static func _cuts(p: Dictionary) -> Array[Dictionary]:
	# Texture lengths in metres, the picture counting for more: beside a
	# drawing lie scraps, black ones too.
	var in_space := 0.0
	var in_uv := 0.0
	for t: PackedInt32Array in p.tris:
		in_space += p.at[t[0]].distance_to(p.at[t[1]])
		in_uv += p.uv[t[0]].distance_to(p.uv[t[1]])
	var s := 3.0 * in_space / maxf(in_uv, 1e-6)
	var pts: Array[PackedFloat64Array] = []
	var quad: Array[PackedFloat64Array] = []
	for i in p.at.size():
		pts.append(PackedFloat64Array([p.at[i].x, p.at[i].y, p.at[i].z, p.uv[i].x * s, p.uv[i].y * s]))
		var q := PackedFloat64Array()
		q.resize(31)
		quad.append(q)
	for t: PackedInt32Array in p.tris:
		var e := _unit(_minus(pts[t[1]], pts[t[0]]))
		var g := _minus(pts[t[2]], pts[t[0]])
		var k := _dot(g, e)
		var h := PackedFloat64Array()
		for i in 5:
			h.append(g[i] - e[i] * k)
		var area := _length(h) * sqrt(_dot(_minus(pts[t[1]], pts[t[0]]), _minus(pts[t[1]], pts[t[0]]))) * 0.5
		for i in t:
			_add_quadric(quad[i], pts[t[0]], [e, _unit(h)], area)
	var tris: Array = p.tris.duplicate()
	for e: Vector2i in _edges(tris):
		if _edges(tris)[e] == 1:
			var d := _minus(pts[e.y], pts[e.x])
			for i: int in [e.x, e.y]:
				_add_quadric(quad[i], pts[e.x], [_unit(d)], _dot(d, d) * 0.5)
	# The piece's two ends stay, or every blade would shrink from its tip.
	var ends := [0, 0]
	for round in 3:
		for i in pts.size():
			if _length(_minus(pts[i], pts[ends[0]])) > _length(_minus(pts[ends[1]], pts[ends[0]])):
				ends[1] = i
		ends.reverse()
	var out: Array[Dictionary] = []
	while tris.size() > 1:
		var edges := _edges(tris)
		var rim := {}
		for e: Vector2i in edges:
			if edges[e] == 1:
				rim[e.x] = true
				rim[e.y] = true
		var best := {}
		for e: Vector2i in edges:
			for way: Array in [[e.x, e.y], [e.y, e.x]]:
				# A corner on the rim may only slide along the rim.
				if way[0] in ends or (rim.has(way[0]) and edges[e] != 1):
					continue
				var cost := _error(quad[way[0]], pts[way[1]]) + _error(quad[way[1]], pts[way[1]])
				if not best.is_empty() and cost >= best.cost:
					continue
				if _holds(p.uv, tris, way[0], way[1]):
					best = {"from": way[0], "to": way[1], "cost": cost}
		if best.is_empty():
			break
		var left := _drawn_in(tris, best.from, best.to)
		if left.is_empty():
			break
		best.lost = tris.size() - left.size()
		best.cost = best.cost / best.lost
		tris = left
		for i in 31:
			quad[best.to][i] += quad[best.from][i]
		out.append(best)
	# A later cut never sorts before the one it follows.
	for i in range(1, out.size()):
		out[i].cost = maxf(out[i].cost, out[i - 1].cost)
	return out


static func _cut(p: Dictionary, count: int) -> Array:
	var tris: Array = p.tris
	for i in count:
		tris = _drawn_in(tris, p.cuts[i].from, p.cuts[i].to)
	return tris


static func _drawn_in(tris: Array, from: int, to: int) -> Array:
	var out := []
	for t: PackedInt32Array in tris:
		if from in t:
			if to in t:
				continue
			t = t.duplicate()
			t[t.find(from)] = to
		out.append(t)
	return out


## Whether the triangles round `from` stay the same way up in the texture.
static func _holds(uv: PackedVector2Array, tris: Array, from: int, to: int) -> bool:
	for t: PackedInt32Array in tris:
		if from in t and not to in t:
			var was := (uv[t[1]] - uv[t[0]]).cross(uv[t[2]] - uv[t[0]])
			var c := [uv[t[0]], uv[t[1]], uv[t[2]]]
			c[t.find(from)] = uv[to]
			var now: float = (c[1] - c[0]).cross(c[2] - c[0])
			if now * signf(was) < 1e-8:
				return false
	return true


static func _edges(tris: Array) -> Dictionary:
	var out := {}
	for t: PackedInt32Array in tris:
		for j in 3:
			var e := Vector2i(mini(t[j], t[(j + 1) % 3]), maxi(t[j], t[(j + 1) % 3]))
			out[e] = out.get(e, 0) + 1
	return out


static func _minus(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([a[0] - b[0], a[1] - b[1], a[2] - b[2], a[3] - b[3], a[4] - b[4]])


static func _dot(a: PackedFloat64Array, b: PackedFloat64Array) -> float:
	return a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4]


static func _length(a: PackedFloat64Array) -> float:
	return sqrt(_dot(a, a))


static func _unit(a: PackedFloat64Array) -> PackedFloat64Array:
	var l := maxf(_length(a), 1e-12)
	return PackedFloat64Array([a[0] / l, a[1] / l, a[2] / l, a[3] / l, a[4] / l])


## Adds the squared distance to the flat through `at` along `dirs`: 25 numbers
## of a matrix, 5 of a vector, one constant.
static func _add_quadric(q: PackedFloat64Array, at: PackedFloat64Array, dirs: Array, weight: float) -> void:
	var m := PackedFloat64Array()
	for i in 5:
		for j in 5:
			var v := 1.0 if i == j else 0.0
			for d: PackedFloat64Array in dirs:
				v -= d[i] * d[j]
			m.append(v)
	for i in 5:
		var b := 0.0
		for j in 5:
			q[i * 5 + j] += m[i * 5 + j] * weight
			b += m[i * 5 + j] * at[j]
		q[25 + i] -= b * weight
		q[30] += b * at[i] * weight


static func _error(q: PackedFloat64Array, x: PackedFloat64Array) -> float:
	var sum := q[30]
	for i in 5:
		var row := 2.0 * q[25 + i]
		for j in 5:
			row += q[i * 5 + j] * x[j]
		sum += row * x[i]
	return maxf(sum, 0.0)


# ---------------------------------------------------------------- flowers

## The petals and stamens, gathered flower by flower.
static func _flowers(parts: Array[Dictionary]) -> Array:
	var mids := PackedVector3Array()
	for p in parts:
		var mid := Vector3.ZERO
		for q: Vector3 in p.at:
			mid += q / p.at.size()
		mids.append(mid)
	var boss := PackedInt32Array(range(parts.size()))
	for i in parts.size():
		for j in i:
			if mids[i].distance_to(mids[j]) < FLOWER_GAP:
				boss[_top_of(boss, i)] = _top_of(boss, j)
	var out := {}
	for i in parts.size():
		out.get_or_add(_top_of(boss, i), []).append(parts[i])
	return out.values()


## Four triangles round a sunken middle, the corners where the petals' tips are.
static func _flower(st: SurfaceTool, parts: Array, picture: Vector3) -> void:
	var at := PackedVector3Array()
	var face := Vector3.ZERO
	for p: Dictionary in parts:
		for i in p.at.size():
			if p.at.size() > 9:   # petals, not stamens
				at.append(p.at[i])
		for t: PackedInt32Array in p.tris:
			if p.at.size() > 9:
				var n: Vector3 = (p.at[t[2]] - p.at[t[0]]).cross(p.at[t[1]] - p.at[t[0]])
				face += n * signf(n.dot(p.normal[t[0]]))
	face = face.normalized()
	var mid := Vector3.ZERO
	for q in at:
		mid += q / at.size()
	var reach := 0.0
	for q in at:
		reach = maxf(reach, (q - mid).slide(face).length())
	# How high the petals stand at the middle and at their tips.
	var inner := Vector2.ZERO
	var outer := Vector2.ZERO
	for q in at:
		var r := (q - mid).slide(face).length() / reach
		if r < 0.35:
			inner += Vector2((q - mid).dot(face), 1.0)
		elif r > 0.7:
			outer += Vector2((q - mid).dot(face), 1.0)
	var low_at := inner.x / maxf(inner.y, 1.0)
	var high_at := outer.x / maxf(outer.y, 1.0)
	var x := face.cross(Vector3(0.31, 0.17, 0.93)).normalized()
	var y := face.cross(x)
	var centre := mid + face * low_at
	var corner := []
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		corner.append([mid + face * lerpf(low_at, high_at, 1.3) + (x * c.x + y * c.y) * reach, Vector2(picture.x, picture.y) + c * picture.z])
	for i in 4:
		var tri := [[centre, Vector2(picture.x, picture.y)], corner[i], corner[(i + 1) % 4]]
		if (tri[2][0] - tri[0][0]).cross(tri[1][0] - tri[0][0]).dot(face) < 0.0:
			tri.reverse()
		for v: Array in tri:
			st.set_normal((face + (v[0] - centre).limit_length(reach) / reach * 0.25).normalized())
			st.set_uv(v[1] / 1024.0)
			st.add_vertex(v[0])
