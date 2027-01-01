## Works out an area's stored light (stored_light_data.gd) from the area as it stands, on a graphics device of its own.
##     var data := Bake.new().bake(world)
## Steps: triangles (scene_triangles.gd) -> a tree of boxes -> which small cubes are solid -> the grid's points and
## what can see them -> the patches those points see -> each point's list of patches. See README.md.
extends RefCounted

const SHADER := "res://tools/light_bake/bake.glsl.txt"
const Scene := preload("res://tools/light_bake/scene_triangles.gd")
const Data := preload("res://addons/stored_light/stored_light_data.gd") # by path: works before the editor has listed the class
const SLOTS := 1 << 20
const SLOT := 13          # numbers in one
const ROOM := 512         # patches a point may see while its list is made
const TOP := 4            # sizes of patches above the smallest, each twice as wide
const STEP_MS := 60.0     # aim for one piece of work on the card

var spacing := 0.0        # 0: 1 m under a roof, 2 m under a sky
var smallest := 0.5       # how wide the smallest patches are, in spacings
var rays := 2048          # from every point
var widest := 0.8         # how wide a patch may look from a point: its side over its distance
var within := AABB()      # only this part of the area; nothing: all of it

var rd: RenderingDevice
var scene: Scene
var under_sky := false
var tris: RID
var boxes: RID
var colours: RID
var first_leaf := 1
var at: RID               # the points in use, where they really lie
var points := 0
var fine := Vector3i.ZERO  # smallest patches each way
var log_lines: PackedStringArray = []
var _pipes := {}
var _shaders := {}
var _since := 0


func open(world: Node3D) -> void:
	rd = RenderingServer.create_local_rendering_device()
	_since = Time.get_ticks_msec()
	scene = Scene.new()
	scene.read(world)
	var env := world.get_world_3d().environment
	under_sky = env != null and env.background_mode == Environment.BG_SKY
	say("%d triangles in %d pieces read" % [scene.triangles, scene.records.size() / 6])
	_build_tree()
	say("tree of %d boxes" % (first_leaf * 2))


func close() -> void:
	rd.free()


func say(what: String) -> void:
	var line := "%6.1f s  %s" % [(Time.get_ticks_msec() - _since) / 1000.0, what]
	log_lines.append(line)
	print("BAKE ", line)


func bake() -> Data:
	var data := Data.new()
	data.version = Data.VERSION
	data.under_sky = under_sky
	data.spacing = spacing if spacing > 0.0 else 2.0 if under_sky else 1.0
	var s := data.spacing
	var box := scene.box if within.size == Vector3.ZERO else scene.box.intersection(within)
	# Half a step off the whole metres, where walls stand, and one cell over the top for who stands on it.
	data.corner = (box.position / s).floor() * s - Vector3.ONE * s * 0.5
	data.size = Vector3i(((box.end - data.corner) / s).ceil()) + Vector3i(1, 2, 1)
	var far := Vector4(data.corner.x, data.corner.y, data.corner.z, s)
	var all := data.size.x * data.size.y * data.size.z

	var blocks := (data.size - Vector3i.ONE) * 2
	var block_count := blocks.x * blocks.y * blocks.z
	var solid := buffer(block_count * 8)
	over(block_count, "SOLID", [solid], blocks, 0, Vector4(far.x, far.y, far.z, s / 8.0))
	say("%d blocks of cubes" % block_count)

	var places := buffer(all * 16)
	over(all, "PLACE", [places], data.size, int(under_sky), far)
	var parts := (data.size - Vector3i.ONE) * 4
	var part_count := parts.x * parts.y * parts.z
	var sides := buffer(part_count * 4)
	var needed := buffer(all * 4)
	say("places")
	over(part_count, "SIDES", [places, sides, needed, solid], data.size, int(under_sky), far)
	say("sides")
	over(part_count, "SIDES_FILL", [places, sides, needed], data.size, int(under_sky), far)
	_keep_cells(data, rd.buffer_get_data(sides), rd.buffer_get_data(solid))
	var used := PackedByteArray()
	var place_bytes := rd.buffer_get_data(places)
	var needed_here := rd.buffer_get_data(needed).to_int32_array()
	data.index.resize(all)
	data.index.fill(-1)
	for i in all:
		if needed_here[i]:
			data.index[i] = used.size() / 16
			used.append_array(place_bytes.slice(i * 16, i * 16 + 16))
	points = used.size() / 16
	data.box = AABB(data.corner, Vector3(data.size) * s)
	at = buffer(0, used)
	for r in [places, sides, needed]:
		rd.free_rid(r)
	say("%d of %d points needed" % [points, all])

	var least := Vector4(far.x, far.y, far.z, s * smallest)
	fine = Vector3i((Vector3(data.size) / smallest).ceil())
	var cells := Vector4(widest, fine.x, fine.y, fine.z)
	var table := buffer(SLOTS * SLOT * 4)
	var sky := buffer(points * 36)
	in_rays("MEET", [at, colours, table, sky], points, rays, func(now: int, before: int) -> Array: return [Vector4i(now, before, rays, SLOTS), least, cells])
	_keep_sky(data, rd.buffer_get_data(sky).to_float32_array())
	var parent := _make_patches(data, table, solid, least)
	say("%d small patches, %d in all" % [data.levels[1], data.levels[-1]])
	_make_lists(data, table, sky, parent, least, cells)
	say("%d entries, %.0f a point" % [data.lists.size() / 4, data.lists.size() / 4.0 / points])
	return data


# --- The scene -------------------------------------------------------------

func _build_tree() -> void:
	var n := scene.triangles
	var leaves := ceili(n / 4.0)
	first_leaf = nearest_po2(maxi(leaves, 2))
	tris = buffer(n * 48)
	boxes = buffer(first_leaf * 2 * 32)
	var c := PackedFloat32Array()
	for colour in scene.colours:
		c.append_array([minf(colour.r, 1.0), minf(colour.g, 1.0), minf(colour.b, 1.0), 0.0])
	colours = buffer(0, c.to_byte_array())
	var from := [buffer(0, scene.points.to_byte_array()), buffer(0, scene.index.to_byte_array()), buffer(0, scene.cover.to_byte_array())]
	var r := scene.records
	var first := 0
	var ints := PackedByteArray()
	ints.resize(8)
	for i in range(0, r.size(), 6):
		ints.encode_s32(0, r[i])
		ints.encode_s32(4, r[i + 2])
		send("EXPAND", from, 0, r[i + 1], Vector4i(r[i + 3], r[i + 4], r[i + 5], first), Vector4(ints.decode_float(0), ints.decode_float(4), 0, 0))
		first += r[i + 1]
		if i % 6000 == 0:
			flush()
	flush()
	for b: RID in from:
		rd.free_rid(b)
	var keys := buffer(n * 8)
	var side := maxf(scene.box.size.x, maxf(scene.box.size.y, scene.box.size.z))
	var p := scene.box.position
	over(n, "KEYS", [keys], Vector3i.ZERO, 0, Vector4(p.x, p.y, p.z, side), false)
	var order := rd.buffer_get_data(keys).to_int64_array()
	order.sort()
	rd.buffer_update(keys, 0, n * 8, order.to_byte_array())
	var sorted := buffer(n * 48)
	over(n, "REORDER", [keys, sorted], Vector3i.ZERO, 0, Vector4.ZERO, false)
	rd.free_rid(keys)
	rd.free_rid(tris)
	tris = sorted
	var row := first_leaf
	while row >= 1:
		for done in range(0, row, 1 << 20):
			send("BOXES", [], 0, mini(row - done, 1 << 20), Vector4i(row + done, 0, 0, 0))
			flush()
		row >>= 1


# --- To check against --------------------------------------------------------

## Exact light, by following many ways through the real triangles. spots: [place, normal] as floats, 8 a spot; lights: as StoredLight.lamps;
## sun: toward it, or nothing. Returns [spot][sky of 1 all round, the sun of 1, each lamp of 1][rgb], direct light of lamps and sun left out.
func exact(spots: PackedFloat32Array, lights: Array, sun: Vector3, ways: int) -> PackedFloat32Array:
	var f := PackedFloat32Array()
	f.resize(12)
	f.append_array([0, 0, 0, 0, sun.x, sun.y, sun.z, 0, 0, 0, 0, 1])
	for l: Array in lights:
		f.append_array([l[0].x, l[0].y, l[0].z, 1.0 / l[1], 0, 0, 0, l[3], 0, 0, 0, 2])
	var n := f.size() / 12
	var count := spots.size() / 8
	var in_ := [buffer(0, spots.to_byte_array()), buffer(0, f.to_byte_array()), colours, buffer(count * n * 27 * 4)]
	in_rays("CHECK", in_, count, ways, func(now: int, before: int) -> Array: return [Vector4i(n, now, before, 0), Vector4(10, 0, 0, 0), Vector4.ZERO])
	var sums := rd.buffer_get_data(in_[3]).to_float32_array()
	var out := PackedFloat32Array()
	for i in count:
		for s in n:
			for c in 3:
				out.append(sums[(i * n + s) * 27 + c] / ways)
	return out


## Places on surfaces that the points of `data` see: [place, normal] each, 8 floats.
func spots_of(data: Data, count: int) -> PackedFloat32Array:
	var all_places := data.index.size()
	var places := buffer(all_places * 16)
	over(all_places, "PLACE", [places], data.size, int(under_sky), Vector4(data.corner.x, data.corner.y, data.corner.z, data.spacing))
	var lie := rd.buffer_get_data(places).to_float32_array()
	var pool: Array[int] = []
	for i in all_places:
		if data.index[i] >= 0:
			pool.append(i)
	var from := PackedFloat32Array()
	var dice := RandomNumberGenerator.new()
	dice.seed = 7
	for k in count:
		var i := pool[dice.randi() % pool.size()] * 4
		from.append_array(lie.slice(i, i + 4))
	var found := buffer(count * 32)
	send("SPOTS", [buffer(0, from.to_byte_array()), found], 0, count, Vector4i(0, 0, 0, int(under_sky)))
	flush()
	var all := rd.buffer_get_data(found).to_float32_array()
	var good := PackedFloat32Array()
	for k in count:
		if all[k * 8 + 3] > 0.0:
			good.append_array(all.slice(k * 8, k * 8 + 8))
	return good


# --- What is kept ----------------------------------------------------------

## Cell by cell, 64 bytes of each kind; cells that are alike share them.
func _keep_cells(data: Data, sides: PackedByteArray, solid: PackedByteArray) -> void:
	var n := data.size - Vector3i.ONE
	var of_sides := {}
	var of_solid := {}
	var none := PackedByteArray()
	none.resize(64)
	of_solid[none] = 0
	data.solid = none.duplicate()
	for i in n.x * n.y * n.z:
		var c := Vector3i(i % n.x, i / n.x % n.y, i / (n.x * n.y)) * 2
		var here := PackedByteArray()
		for k in 8:
			var b := c + Vector3i(k & 1, k >> 1 & 1, k >> 2)
			var o := (b.x + n.x * 2 * (b.y + n.y * 2 * b.z)) * 8
			here.append_array(solid.slice(o, o + 8))
		var sees := PackedByteArray()
		sees.resize(64)
		for row in 16:
			var o := (c.x * 2 + n.x * 4 * (c.y * 2 + row % 4 + n.y * 4 * (c.z * 2 + row / 4))) * 4
			for k in 4:
				sees[row * 4 + k] = sides[o + k * 4]
		if not of_sides.has(sees):
			of_sides[sees] = of_sides.size()
			data.sides.append_array(sees)
		if not of_solid.has(here):
			of_solid[here] = of_solid.size()
			data.solid.append_array(here)
		data.cells.append_array([of_sides[sees], of_solid[here]])
	say("%d cells, %d kinds of sides, %d of solid" % [data.cells.size() / 2, of_sides.size(), of_solid.size()])


func _keep_sky(data: Data, sums: PackedFloat32Array) -> void:
	# In units that make light = sum of value * (1, x, y, z, xy, yz, zx, xx - zz, 3yy - 1).
	const SCALE := [1.0, 3.0, 3.0, 3.0, 15.0, 15.0, 15.0, 3.75, 1.25]
	data.sky.resize(points * 20)
	for i in points:
		for k in 9:
			data.sky.encode_half(i * 20 + k * 2, sums[i * 9 + k] * SCALE[k] / rays)


## Small patches out of the table of what the ways met, and wider ones of up to eight each, all in the order of a
## curve, so that a patch's children follow one another. Returns each patch's parent.
func _make_patches(data: Data, table: RID, solid: RID, least: Vector4) -> PackedInt32Array:
	var t := rd.buffer_get_data(table).to_int32_array()
	var slot_of := {}
	for slot in SLOTS:
		var key := t[slot * SLOT] & 0xffffffff
		if key == 0:
			continue
		key -= 1
		var cell := _cell_of(key)
		var code := key / 9 % 6
		for b in range(9, -1, -1):
			code = code << 3 | (cell.x >> b & 1) | (cell.y >> b & 1) << 1 | (cell.z >> b & 1) << 2
		if cell[cell.max_axis_index()] >= 1024:
			push_error("light bake: area too wide")
		slot_of[code << 4 | key % 9] = slot
	var codes := PackedInt64Array(slot_of.keys())
	codes.sort()
	var count := codes.size()
	var place := PackedVector3Array()
	var normal := PackedVector3Array()
	var around := PackedByteArray()
	around.resize(count * 32)
	place.resize(count)
	normal.resize(count)
	for i in count:
		var o: int = slot_of[codes[i]] * SLOT
		var key := (t[o] & 0xffffffff) - 1
		var n := float(t[o + 1])
		var cell := Vector3(_cell_of(key))
		place[i] = Vector3(least.x, least.y, least.z) + (cell + Vector3(t[o + 2], t[o + 3], t[o + 4]) / (500.0 * n) - Vector3.ONE * 0.5) * least.w
		for k in 3: # as it will be kept
			place[i][k] = data.box.position[k] + roundi(clampf((place[i][k] - data.box.position[k]) / data.box.size[k], 0.0, 1.0) * 65535.0) / 65535.0 * data.box.size[k]
		normal[i] = (Vector3(t[o + 5], t[o + 6], t[o + 7]) / (500.0 * n) - Vector3.ONE).normalized()
		t[o + 11] = i
		for k in 3:
			around.encode_float(i * 32 + k * 4, place[i][k])
			around.encode_float(i * 32 + 16 + k * 4, normal[i][k])
	rd.buffer_update(table, 0, t.size() * 4, t.to_byte_array())
	var small := buffer(0, around)
	var found := buffer(count * 16)
	var s := data.corner
	over(count, "BEGIN", [small, solid, found], (data.size - Vector3i.ONE) * 2, 0, Vector4(s.x, s.y, s.z, data.spacing / 8.0))
	var begin := rd.buffer_get_data(found).to_int32_array()
	rd.free_rid(found)
	var shut_in := 0
	# How open each is to the sky.
	var open := PackedFloat32Array()
	open.resize(count * 4)
	const OPEN_RAYS := 256
	if under_sky:
		var out := buffer(count * 16)
		for turn in OPEN_RAYS / 32:
			for done in range(0, count, 16384):
				send("PATCH_SKY", [small, out], done, mini(16384, count - done), Vector4i(32, turn, 0, 0))
				flush()
		open = rd.buffer_get_data(out).to_float32_array()
		rd.free_rid(out)
	data.places.resize(count * 8)
	data.looks.resize(count * 8)
	for i in count:
		var o: int = slot_of[codes[i]] * SLOT
		_put_place(data.places, i * 8, data.box, place[i])
		for k in 3:
			data.looks[i * 8 + k] = roundi(sqrt(minf(t[o + 8 + k] / (1000.0 * t[o + 1]), 1.0)) * 255.0)
		_put_direction(data.places, i * 8 + 6, normal[i])
		var way := Vector3(open[i * 4], open[i * 4 + 1], open[i * 4 + 2])
		data.looks[i * 8 + 3] = roundi(open[i * 4 + 3] / OPEN_RAYS * 255.0)
		_put_direction(data.looks, i * 8 + 4, way.normalized() if way.length() > 0.0 else normal[i])
		var b := i * 4
		if begin[b + 3]:
			data.looks.encode_u16(i * 8 + 6, begin[b] + 8 | begin[b + 1] + 8 << 4 | begin[b + 2] + 8 << 8 | 1 << 12)
		else:
			shut_in += 1
	say("%d patches no lamp can light: nothing free before them" % shut_in)
	# The wider ones. Only patches that see one another go together: the floor on both sides of a wall stays two.
	var parent := PackedInt32Array()
	var area := PackedFloat32Array()
	var chief := PackedInt32Array(range(count)) # the small patch that stands for each when asking who sees whom
	for i in count:
		area.append(maxf(t[slot_of[codes[i]] * SLOT + 12], 1.0))
	data.levels = PackedInt32Array([0, count])
	for level in TOP:
		var first := data.levels[level]
		var next := data.levels[level + 1]
		var groups: Array[PackedInt32Array] = []
		var above := PackedInt64Array()
		var pairs := PackedInt32Array()
		for i in codes.size():
			var code := codes[i] >> (7 if level == 0 else 3)
			if above.is_empty() or above[-1] != code:
				above.append(code)
				groups.append(PackedInt32Array())
			for other in groups[-1]:
				pairs.append_array([chief[other], chief[i]])
			groups[-1].append(i)
		var sees := buffer(pairs.size() * 4, pairs.to_byte_array())
		over(pairs.size() / 2, "PAIRS", [small, sees], Vector3i.ZERO, 0, Vector4(minf(least.w * 0.25 * (1 << level), 1.5), 0, 0, 0))
		pairs = rd.buffer_get_data(sees).to_int32_array()
		rd.free_rid(sees)
		var wider := PackedInt64Array()
		var wider_area := PackedFloat32Array()
		var wider_chief := PackedInt32Array()
		var up := PackedInt32Array()
		up.resize(codes.size())
		var pair := 0
		for g in groups.size():
			var those := groups[g]
			var heads := PackedInt32Array() # the first of each wider patch
			var of := PackedInt32Array()    # the wider patch of each
			for i in those.size():
				of.append(-1)
				for h in heads.size():
					if of[i] < 0 and pairs[(pair + heads[h]) * 2]:
						of[i] = h
				pair += i
				if of[i] < 0:
					of[i] = heads.size()
					heads.append(i)
			for h in heads.size():
				var from := data.kids.size()
				var sum := 0.0
				for i in those.size():
					if of[i] == h:
						data.kids.append(first + those[i])
						up[those[i]] = wider.size()
						sum += area[those[i]]
				data.children.append(from | (data.kids.size() - from) << 24)
				wider.append(above[g])
				wider_area.append(sum)
				wider_chief.append(chief[those[heads[h]]])
		for i in codes.size():
			parent.append(next + up[i])
			data.shares.append(clampi(roundi(area[i] / wider_area[up[i]] * 255.0), 1, 255))
		codes = wider
		area = wider_area
		chief = wider_chief
		data.levels.append(next + wider.size())
	for i in codes.size():
		parent.append(-1)
	rd.free_rid(small)
	return parent


static func _put_place(into: PackedByteArray, o: int, box: AABB, p: Vector3) -> void:
	var q := (p - box.position) / box.size
	for k in 3:
		into.encode_u16(o + k * 2, roundi(clampf(q[k], 0.0, 1.0) * 65535.0))


func _cell_of(key: int) -> Vector3i:
	var i := key / 54
	return Vector3i(i % fine.x, i / fine.x % fine.y, i / (fine.x * fine.y))


static func _put_direction(into: PackedByteArray, o: int, d: Vector3) -> void:
	var e := Vector2(d.x, d.z) / (absf(d.x) + absf(d.y) + absf(d.z))
	if d.y < 0.0:
		e = Vector2((1.0 - absf(e.y)) * (1.0 if e.x >= 0.0 else -1.0), (1.0 - absf(e.x)) * (1.0 if e.y >= 0.0 else -1.0))
	into[o] = roundi((e.x * 0.5 + 0.5) * 255.0)
	into[o + 1] = roundi((e.y * 0.5 + 0.5) * 255.0)


func _make_lists(data: Data, table: RID, sky: RID, parent: PackedInt32Array, least: Vector4, cells: Vector4) -> void:
	const BATCH := 2048
	var parents := buffer(0, parent.to_byte_array())
	var seen := buffer(BATCH * ROOM * 16)
	var seen_n := buffer(BATCH * ROOM * 4)
	var packed := buffer(BATCH * ROOM * 8)
	var counts := buffer(points * 4)
	var entries := PackedInt32Array()
	for from in range(0, points, BATCH):
		rd.buffer_clear(seen, 0, BATCH * ROOM * 16)
		rd.buffer_clear(seen_n, 0, BATCH * ROOM * 4)
		var n := mini(BATCH, points - from)
		in_rays("LISTS", [at, colours, table, sky, parents, seen, seen_n], n, rays, func(now: int, before: int) -> Array: return [Vector4i(now, before, rays, SLOTS), least, cells], from)
		_bind_from = 5
		send("LISTS_PACK", [seen, seen_n, packed, counts], from, n, Vector4i(0, 0, rays, 0))
		_bind_from = 0
		flush()
		var got := rd.buffer_get_data(packed, 0, n * ROOM * 8).to_int32_array()
		var many := rd.buffer_get_data(counts, from * 4, n * 4).to_int32_array()
		for i in n:
			data.starts.append(entries.size())
			for k in range(i * ROOM * 2, (i * ROOM + many[i]) * 2, 2):
				entries.append(got[k])
				data.weights.append(got[k + 1])
	data.starts.append(entries.size())
	data.lists = entries.to_byte_array()


# --- The card --------------------------------------------------------------

func buffer(bytes: int, with := PackedByteArray()) -> RID:
	if with.is_empty():
		var b := rd.storage_buffer_create(maxi(bytes, 16))
		rd.buffer_clear(b, 0, maxi(bytes, 16))
		return b
	return rd.storage_buffer_create(with.size(), with)


var _bind_from := 0
func send(pass_: String, buffers: Array, from: int, count: int, b := Vector4i.ZERO, c := Vector4.ZERO, d := Vector4.ZERO) -> void:
	if not _pipes.has(pass_):
		var source := RDShaderSource.new()
		source.source_compute = "#version 450\n#define %s\n" % pass_ + FileAccess.get_file_as_string(SHADER)
		var spirv := rd.shader_compile_spirv_from_source(source)
		if spirv.compile_error_compute != "":
			push_error("light bake, %s: %s" % [pass_, spirv.compile_error_compute])
		_shaders[pass_] = rd.shader_create_from_spirv(spirv)
		_pipes[pass_] = rd.compute_pipeline_create(_shaders[pass_])
	var pc := PackedInt32Array([first_leaf, scene.triangles, from, count, b.x, b.y, b.z, b.w]).to_byte_array()
	pc.append_array(PackedFloat32Array([c.x, c.y, c.z, c.w, d.x, d.y, d.z, d.w]).to_byte_array())
	var l := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(l, _pipes[pass_])
	for s in 2:
		var uniforms: Array[RDUniform] = []
		for r: RID in [tris, boxes] if s == 0 else buffers:
			var u := RDUniform.new()
			u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
			u.binding = uniforms.size() + (_bind_from if s == 1 else 0)
			u.add_id(r)
			uniforms.append(u)
		if uniforms:
			rd.compute_list_bind_uniform_set(l, rd.uniform_set_create(uniforms, _shaders[pass_], s), s)
	rd.compute_list_set_push_constant(l, pc, pc.size())
	rd.compute_list_dispatch(l, ceili(count / 64.0), 1, 1)
	rd.compute_list_end()


func flush() -> float:
	var t := Time.get_ticks_usec()
	rd.submit()
	rd.sync()
	return (Time.get_ticks_usec() - t) / 1000.0


## All of `count` in pieces, each as large as the card does in about STEP_MS: a longer one could make Windows
## take the card for dead.
func over(count: int, pass_: String, buffers: Array, size: Vector3i, flag: int, c: Vector4, in_pieces := true) -> void:
	var piece := 4096 if in_pieces else 1 << 21
	var from := 0
	while from < count:
		var n := mini(piece, count - from)
		send(pass_, buffers, from, n, Vector4i(size.x, size.y, size.z, flag), c)
		var ms := flush()
		from += n
		if in_pieces:
			# Never small pieces: one ray after the other takes its time, however few are on their way at once.
			piece = clampi(int(piece * clampf(STEP_MS / maxf(ms, 0.1), 0.5, 4.0)) / 64 * 64, 16384, 1 << 21)


## Some rays from each of `count` things at a time. with(rays now, rays before) gives the numbers it is sent with.
func in_rays(pass_: String, buffers: Array, count: int, rays_in_all: int, with: Callable, from := 0) -> void:
	var now := 1
	var before := 0
	while before < rays_in_all:
		now = mini(now, rays_in_all - before)
		var worst := 0.0
		for done in range(0, count, 4096):
			var v: Array = with.call(now, before)
			send(pass_, buffers, from + done, mini(4096, count - done), v[0], v[1], v[2])
			worst = maxf(worst, flush())
		before += now
		now = clampi(int(now * clampf(STEP_MS / maxf(worst, 0.1), 0.25, 4.0)), 1, 256)
