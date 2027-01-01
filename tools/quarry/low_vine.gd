extends SceneTree

# The quarry's ivy with few triangles. plant_gen.gd's vine() lays cards of
# about half a metre along each strand, each a length of stem with its leaves
# (vine_atlas.py), as nine points and eight triangles: a shallow V. Many lie
# wholly behind others, where strands crowd. Here
#   - a card goes if the leaves of the cards kept cover nearly all it covers,
#   - each card kept is two triangles, cut to the part of the picture that has
#     leaves, and leans a little its own way, so that two cards on one spot
#     don't flicker through each other.
# Place, size, picture, colour, light and wind are the old card's.
#
# The bake calls low() on every tile (bake_goblin_quarry.gd, _vines()). Run
# by itself it does the same to the vines of a terrain.scn already baked and
# changes nothing else in it. A tile that is low already is left alone.
#
#   godot --path . -s tools/quarry/low_vine.gd
#
# Run it windowed: headless Godot saves every MultiMesh transform as zero.

const TERRAIN := "res://world/goblin_quarry/terrain.scn"
const ATLAS := "res://assets/level/quarry/foliage/vine_runs.png"
## Cards across the atlas, and points looked at across a card.
const CELLS := 4
const LOOK := 16
## Leaves that fall into one cube of this size (m) cover the same spot.
const SPOT := 0.05
## A card goes if it alone covers no more than this share of its spots.
const ALONE := 0.15

static var _cells: Array = []


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Run low_vine.gd windowed: headless Godot saves every MultiMesh transform as zero.")
		quit(1)
		return
	# The scene is saved as loaded, not built and packed again: only the
	# vines' meshes, which it holds, are written anew.
	var packed: PackedScene = load(TERRAIN)
	var scene: Node = packed.instantiate()
	var before := 0
	var after := 0
	for mi: MeshInstance3D in scene.get_node("Vines").get_children():
		var mesh: ArrayMesh = mi.mesh
		var old := mesh.surface_get_arrays(0)
		var new := low(old)
		before += (old[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		after += (new[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		if new == old:
			continue
		var mat := mesh.surface_get_material(0)
		mesh.clear_surfaces()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, new)
		mesh.surface_set_material(0, mat)
	scene.free()
	print("vines: %d triangles, were %d" % [after, before])
	var err := OK
	if after != before:
		err = ResourceSaver.save(packed, TERRAIN, ResourceSaver.FLAG_COMPRESS)
		print("saved ", TERRAIN, " err ", err)
	quit(0 if err == OK else 1)


## A tile's arrays as plant_gen.gd's Surf gives them, with few triangles.
static func low(arrays: Array, alone := ALONE) -> Array:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	if (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() * 9 != v.size() * 24:
		return arrays
	if _cells.is_empty():
		_read_atlas()
	var count := v.size() / 9
	# The spots each card's leaves cover, on the flat of the wall.
	var spots: Array[PackedInt64Array] = []
	var over := {}
	for c in count:
		var at := c * 9
		var right := (v[at + 2] - v[at]) / 2.0
		var up := (v[at + 7] - v[at + 1]) / 2.0
		var flip := uv[at].x > uv[at + 2].x
		var mine := {}
		for p: Vector2 in _cell(uv, at).leaves:
			var q := v[at + 4] + right * (-p.x if flip else p.x) + up * p.y
			var k := Vector3i((q / SPOT).floor()) + Vector3i(32768, 32768, 32768)
			mine[k.x << 32 | k.y << 16 | k.z] = true
		var keys := PackedInt64Array(mine.keys())
		spots.append(keys)
		for k in keys:
			over[k] = int(over.get(k, 0)) + 1
	# Out with the least missed first.
	var gone := PackedByteArray()
	gone.resize(count)
	for step in 5:
		var most := alone * step / 4.0
		for c in count:
			if gone[c]:
				continue
			var only := 0
			for k in spots[c]:
				if over[k] == 1:
					only += 1
			if only <= most * spots[c].size():
				gone[c] = 1
				for k in spots[c]:
					over[k] -= 1
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var tex := PackedVector2Array()
	var tex2 := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	for c in count:
		if gone[c]:
			continue
		var at := c * 9
		rng.seed = hash(v[at + 4])
		var right := (v[at + 2] - v[at]) / 2.0
		var up := (v[at + 7] - v[at + 1]) / 2.0
		var off := right.cross(up).normalized()
		if off.dot(arrays[Mesh.ARRAY_NORMAL][at]) < 0.0:
			off = -off
		# The V stood 0 at the stem to a tenth of the length at the edges.
		var stand := up.length() * 0.2
		var mid := v[at + 4] + off * stand * rng.randf_range(0.1, 0.9)
		var lean := rng.randf_range(-0.5, 0.5) * stand
		var tip := rng.randf_range(0.0, 0.4) * stand
		var box: Rect2 = _cell(uv, at).box
		var flip := uv[at].x > uv[at + 2].x
		var first := pos.size()
		for y in 2:
			for x in 2:
				var p := box.position + box.size * Vector2(x, y)
				if flip:
					p.x = -p.x
				pos.append(mid + right * p.x + up * p.y + off * (lean * p.x + tip * p.y))
				# The old card's corner on this side: its light, wind, tint.
				var near := at + (2 if p.x > 0.0 else 0) + (6 if y else 0)
				nrm.append(arrays[Mesh.ARRAY_NORMAL][near])
				tex2.append(arrays[Mesh.ARRAY_TEX_UV2][near])
				col.append(arrays[Mesh.ARRAY_COLOR][near])
				tex.append(uv[at + 4] + (uv[at + 5] - uv[at + 4]) * p.x + (uv[at + 7] - uv[at + 4]) * p.y)
		# Wound as the old card, whichever way the picture is turned.
		for i: int in ([0, 1, 2, 1, 3, 2] if flip else [0, 2, 1, 1, 2, 3]):
			idx.append(first + i)
	out[Mesh.ARRAY_VERTEX] = pos
	out[Mesh.ARRAY_NORMAL] = nrm
	out[Mesh.ARRAY_TEX_UV] = tex
	out[Mesh.ARRAY_TEX_UV2] = tex2
	out[Mesh.ARRAY_COLOR] = col
	out[Mesh.ARRAY_INDEX] = idx
	return out


static func _cell(uv: PackedVector2Array, at: int) -> Dictionary:
	var c := Vector2i(uv[at + 4] * CELLS)
	return _cells[c.y * CELLS + c.x]


## Of each cell of the atlas: where its leaves are, and the box round them, in
## -1..1 from the card's middle, x to the right and y up.
static func _read_atlas() -> void:
	var img := Image.load_from_file(ProjectSettings.globalize_path(ATLAS))
	var size := img.get_width() / CELLS
	for c in CELLS * CELLS:
		var corner := Vector2i(c % CELLS, c / CELLS) * size
		var used := Rect2()
		var leaves: Array[Vector2] = []
		for y in range(4, size - 4, 4):
			for x in range(4, size - 4, 4):
				if img.get_pixelv(corner + Vector2i(x, y)).a < 0.5:
					continue
				# _vine_card() in plant_gen.gd shows 0.242 of the atlas's 0.25
				# from 0.004 in.
				var p := (Vector2(x, y) / size - Vector2(0.016, 0.016)) / 0.968 * 2.0 - Vector2.ONE
				p.y = -p.y
				used = Rect2(p, Vector2.ZERO) if used == Rect2() else used.expand(p)
		for y in LOOK:
			for x in LOOK:
				var p := (Vector2(x, y) + Vector2(0.5, 0.5)) / LOOK
				if img.get_pixelv(corner + Vector2i(p * size)).a >= 0.5:
					leaves.append(Vector2(p.x * 2.0 - 1.0, 1.0 - p.y * 2.0))
		used = used.grow(0.02).intersection(Rect2(-1, -1, 2, 2))
		_cells.append({"leaves": leaves, "box": used})
