extends SceneTree
## Dresses the overworld map with the goblin quarry's ground, water and trees,
## from the numbers the generator writes (write_dressing in
## tools/overworld_kit/build_tile_world.py, tile_world/dressing.bin):
##   land.scn   the ground in chunks, each a StaticBody3D with its mesh and a
##              trimesh collision; the quarry's ground shader with the roads
##              over it (assets/level/overworld_kit/tile_ground.gdshader)
##   river.scn  the quarry's water over every wet cell, and the river past
##              the map's edge as a ribbon that meets it there
##   trees.scn  the quarry's far tree models, in chunks, at three distances:
##              the whole model near, the lowest leaf LOD further out, a cone
##              of the tree's colour furthest (visibility ranges, fade self)
## Run after make_pieces.gd (docs/systems/overworld_kit.md), windowed:
## headless Godot saves every MultiMesh transform as zero.
##   godot --path . --script res://tools/overworld_kit/make_tile_dressing.gd

const DIR := "res://assets/level/overworld_kit/tile_world/"
const T := "res://assets/level/quarry/textures/"
const F := "res://assets/level/forest/textures/"
const MESHES := "res://world/goblin_quarry/meshes/"
## Tree kind, how many shapes it has, share of the wood, whether its bark
## shows past the near range (a fir's and a firm's hide under the needles).
const KINDS := [["oak", 2, 0.18, true], ["firm", 3, 0.34, false], ["isle", 4, 0.22, true], ["fir", 4, 0.10, false], ["bush", 5, 0.16, true]]
## The far cone's colour per kind.
const CONE := {"oak": Color(0.20, 0.25, 0.12), "firm": Color(0.13, 0.19, 0.11), "isle": Color(0.22, 0.26, 0.13), "fir": Color(0.10, 0.16, 0.10), "bush": Color(0.21, 0.24, 0.12)}
## Ground chunk, in cells; tree chunk, in metres.
const LAND_CHUNK := 50
const TREE_CHUNK := 60.0
## Where each tree tier ends, from the camera to the chunk's centre: the
## full model, the bark's first LOD, its lowest (or none), then cones.
const NEAR_END := 120.0
const CLOSE_END := 240.0
const MID_END := 360.0
const FAR_END := 3000.0
const NO_SHADOW := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
const SHADOW_ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
## Plants that never hide a unit (tools/quarry/bake_goblin_quarry.gd SEE_THROUGH).
const SEE_THROUGH := 1 << (19 - 1)

var rows: int
var cols: int
var x0: float
var y0: float
var cell: float
var level: float
var grid: PackedFloat32Array


func _init() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Run the tile dressing windowed: headless Godot saves every MultiMesh transform as zero.")
		quit(1)
		return
	var file := FileAccess.open(DIR + "dressing.bin", FileAccess.READ)
	var head := file.get_buffer(32).to_float32_array()
	rows = int(head[0])
	cols = int(head[1])
	x0 = head[2]
	y0 = head[3]
	cell = head[4]
	level = head[5]
	grid = file.get_buffer(rows * cols * 11 * 4).to_float32_array()
	var trees := file.get_buffer(int(head[6]) * 12).to_float32_array()
	var segs := file.get_buffer(int(head[7]) * 40).to_float32_array()
	_save(_land(), "land")
	_save(_river(segs), "river")
	_save(_trees(trees), "trees")
	quit()


func _save(root: Node3D, name: String) -> void:
	for n in root.find_children("*", "", true, false):
		n.owner = root
	var ps := PackedScene.new()
	ps.pack(root)
	ResourceSaver.save(ps, DIR + name + ".scn", ResourceSaver.FLAG_COMPRESS)
	print("wrote ", DIR + name + ".scn")
	root.free()


func _g(i: int, j: int, k: int) -> float:
	return grid[(i * cols + j) * 11 + k]


func _at(i: int, j: int) -> Vector3:
	return Vector3(x0 + j * cell, _g(i, j, 0), -(y0 + i * cell))


# --------------------------------------------------------------------- land

func _land() -> Node3D:
	var root := Node3D.new()
	root.name = "Land"
	var mat := _ground_material()
	ResourceSaver.save(mat, DIR + "land_material.tres")
	mat = load(DIR + "land_material.tres")
	var tris := 0
	for ci in range(0, rows - 1, LAND_CHUNK):
		for cj in range(0, cols - 1, LAND_CHUNK):
			var mesh := _land_chunk(ci, mini(ci + LAND_CHUNK, rows - 1), cj, mini(cj + LAND_CHUNK, cols - 1))
			mesh.surface_set_material(0, mat)
			var body := StaticBody3D.new()
			body.name = "Land_%d_%d" % [ci / LAND_CHUNK, cj / LAND_CHUNK]
			var m := MeshInstance3D.new()
			m.name = "Mesh"
			m.mesh = mesh
			body.add_child(m)
			var cs := CollisionShape3D.new()
			cs.name = "Collision"
			cs.shape = mesh.create_trimesh_shape()
			body.add_child(cs)
			root.add_child(body)
			tris += mesh.surface_get_array_index_len(0) / 3
	print("land: %d chunks, %d triangles" % [root.get_child_count(), tris])
	return root


func _land_chunk(i0: int, i1: int, j0: int, j1: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	var w := j1 - j0 + 1
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			verts.append(_at(i, j))
			var east := _g(i, mini(j + 1, cols - 1), 0) - _g(i, maxi(j - 1, 0), 0)
			var north := _g(mini(i + 1, rows - 1), j, 0) - _g(maxi(i - 1, 0), j, 0)
			normals.append(Vector3(-east, 2.0 * cell, north).normalized())
			colors.append(Color(_g(i, j, 1), _g(i, j, 2), _g(i, j, 3), _g(i, j, 4)))
			uvs.append(Vector2(_g(i, j, 5), _g(i, j, 6)))
			uv2s.append(Vector2(_g(i, j, 10), 0.0))
	for i in i1 - i0:
		for j in j1 - j0:
			var a := i * w + j
			indices.append_array([a, a + w, a + 1, a + 1, a + w, a + w + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The quarry's ground, as tools/quarry/bake_goblin_quarry.gd sets it up,
## without the valley's relief maps, and the generator's road map.
func _ground_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/level/overworld_kit/tile_ground.gdshader")
	for layer: Array in [["rock", "rock_face_03"], ["soil", "forest_ground_04"], ["grass", "grass_path_2"], ["dirt", "dirt_floor"]]:
		mat.set_shader_parameter(layer[0] + "_albedo", load(T + layer[1] + "_diff_2k.jpg"))
		mat.set_shader_parameter(layer[0] + "_normal", load(T + layer[1] + "_nor_gl_2k.jpg"))
		mat.set_shader_parameter(layer[0] + "_arm", load(T + layer[1] + "_armh_2k.png"))
	mat.set_shader_parameter("bed_albedo", load(F + "river_small_rocks_diff_2k.jpg"))
	mat.set_shader_parameter("bed_normal", load(F + "river_small_rocks_nor_gl_2k.jpg"))
	mat.set_shader_parameter("bed_arm", load(F + "river_small_rocks_armh_2k.png"))
	mat.set_shader_parameter("road_map", load(DIR + "road_map.png"))
	mat.set_shader_parameter("map_half", -x0)
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 3
	noise.seed = 71
	var variation := NoiseTexture2D.new()
	variation.width = 256
	variation.height = 256
	variation.seamless = true
	variation.generate_mipmaps = true
	variation.normalize = true
	variation.noise = noise
	mat.set_shader_parameter("variation", variation)
	return mat


# -------------------------------------------------------------------- river

func _river(segs: PackedFloat32Array) -> Node3D:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	for i in rows - 1:
		for j in cols - 1:
			var corners := [[i, j], [i + 1, j], [i, j + 1], [i, j + 1], [i + 1, j], [i + 1, j + 1]]
			var wet := false
			for c: Array in corners:
				wet = wet or _g(c[0], c[1], 0) < level
			if not wet:
				continue
			for c: Array in corners:
				verts.append(Vector3(x0 + c[1] * cell, level, -(y0 + c[0] * cell)))
				colors.append(_flow(_g(c[0], c[1], 7), _g(c[0], c[1], 8), _g(c[0], c[1], 9), clampf((level - _g(c[0], c[1], 0)) / 4.0, 0.0, 1.0)))
	# Past the edge: each segment a strip three points across, the depth
	# falling to nothing at its banks. Both ends of a segment carry their own
	# point's tangent and width, so neighbouring segments meet exactly.
	for s in segs.size() / 10:
		var ends := []
		for e in 2:
			var b := s * 10 + e * 5
			var p := Vector3(segs[b], level, -segs[b + 1])
			var t := Vector3(segs[b + 3], 0.0, -segs[b + 4])
			var side := Vector3(-t.z, 0.0, t.x) * segs[b + 2]
			ends.append([p - side, p, p + side, t])
		for k in 2:
			var a0: Vector3 = ends[0][k]
			var a1: Vector3 = ends[0][k + 1]
			var b0: Vector3 = ends[1][k]
			var b1: Vector3 = ends[1][k + 1]
			var d0 := 0.0 if k == 0 else 1.0
			var d1 := 1.0 if k == 0 else 0.0
			var ta: Vector3 = ends[0][3]
			var tb: Vector3 = ends[1][3]
			for q: Array in [[a0, ta, d0], [b0, tb, d0], [a1, ta, d1], [a1, ta, d1], [b0, tb, d0], [b1, tb, d1]]:
				verts.append(q[0])
				colors.append(_flow(q[1].x, q[1].z, 0.8 * q[2], 0.8 * q[2]))
	# Face up whatever way a strip turned.
	for f in verts.size() / 3:
		var n := (verts[f * 3 + 1] - verts[f * 3]).cross(verts[f * 3 + 2] - verts[f * 3])
		if n.y > 0.0:
			var v := verts[f * 3 + 1]
			verts[f * 3 + 1] = verts[f * 3 + 2]
			verts[f * 3 + 2] = v
			var c := colors[f * 3 + 1]
			colors[f * 3 + 1] = colors[f * 3 + 2]
			colors[f * 3 + 2] = c
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# The quarry's water, set for a wide river seen from the map camera: its
	# ripples and bed are too small to see from there, so the flow is shown
	# by foam streaks, a faster drift and bigger ripples.
	var mat := ShaderMaterial.new()
	mat.shader = load("res://world/goblin_quarry/quarry_water.gdshader")
	mat.set_shader_parameter("deep_color", Color(0.04, 0.15, 0.19))
	mat.set_shader_parameter("murk_color", Color(0.20, 0.36, 0.33))
	mat.set_shader_parameter("flow_max", 5.0)
	mat.set_shader_parameter("flow_cycle", 5.0)
	mat.set_shader_parameter("ripple_size", 2.5)
	mat.set_shader_parameter("ripple_height", 0.3)
	mat.set_shader_parameter("foam_amount", 0.42)
	ResourceSaver.save(mat, DIR + "river_material.tres")
	mesh.surface_set_material(0, load(DIR + "river_material.tres"))
	var water := MeshInstance3D.new()
	water.name = "River"
	water.mesh = mesh
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	print("river: %d triangles" % (verts.size() / 3))
	return water


## quarry_water.gdshader's vertex colour: flow x, z, speed over 0.8, depth.
func _flow(fx: float, fz: float, speed: float, depth: float) -> Color:
	return Color(fx * 0.5 + 0.5, fz * 0.5 + 0.5, speed / 0.8, depth)


# -------------------------------------------------------------------- trees

func _trees(trees: PackedFloat32Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Trees"
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# chunk -> shape -> transforms; chunk -> [transforms, colours] for cones.
	var places := {}
	var cones := {}
	for t in trees.size() / 3:
		var roll := rng.randf()
		var kind: Array = KINDS[-1]
		for k: Array in KINDS:
			roll -= k[2]
			if roll < 0.0:
				kind = k
				break
		var shape := "gen_%s_%d" % [kind[0], rng.randi() % int(kind[1])]
		var size := rng.randf_range(0.8, 1.2)
		var at := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size), Vector3(trees[t * 3], trees[t * 3 + 2] - 0.2, -trees[t * 3 + 1]))
		var chunk := Vector2i(floori(at.origin.x / TREE_CHUNK), floori(at.origin.z / TREE_CHUNK))
		if not places.has(chunk):
			places[chunk] = {}
			cones[chunk] = [[], []]
		if not places[chunk].has(shape):
			places[chunk][shape] = []
		places[chunk][shape].append(at)
		cones[chunk][0].append(at)
		cones[chunk][1].append(CONE[kind[0]] * rng.randf_range(0.85, 1.15))
	var near := {}
	var close := {}
	var mid := {}
	var shade := {}
	var cone_size := {}
	for k: Array in KINDS:
		for n in int(k[1]):
			var shape := "gen_%s_%d" % [k[0], n]
			near[shape] = load(MESHES + shape + "_far.res")
			close[shape] = _lod(near[shape], k[3], 0)
			mid[shape] = _lod(near[shape], k[3], -1)
			shade[shape] = mid[shape]
	var cone := _cone()
	var count := [0, 0, 0]
	for chunk: Vector2i in places:
		var node := Node3D.new()
		node.name = "Trees_%d_%d" % [chunk.x, chunk.y]
		root.add_child(node)
		for shape: String in places[chunk]:
			var at: Array = places[chunk][shape]
			var see := shape.begins_with("gen_bush")
			# Only the lowest LOD casts shadows, out to the close tier's end:
			# full models in the shadow pass cost more than on screen.
			_batch(node, shape + "_near", near[shape], at, [], 0.0, NEAR_END, NO_SHADOW, see)
			_batch(node, shape + "_close", close[shape], at, [], NEAR_END, CLOSE_END, NO_SHADOW, see)
			_batch(node, shape + "_shade", shade[shape], at, [], 0.0, CLOSE_END, SHADOW_ONLY, see)
			_batch(node, shape + "_mid", mid[shape], at, [], CLOSE_END, MID_END, NO_SHADOW, see)
			count[0] += at.size()
		_batch(node, "cones", cone, cones[chunk][0], cones[chunk][1], MID_END, FAR_END, NO_SHADOW, false)
	print("trees: %d in %d chunks" % [count[0], places.size()])
	return root


func _batch(parent: Node3D, name: String, mesh: Mesh, at: Array, colours: Array, begin: float, end: float, shadow: int, see: bool) -> void:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = not colours.is_empty()
	many.mesh = mesh
	many.instance_count = at.size()
	for n in at.size():
		many.set_instance_transform(n, at[n])
		if many.use_colors:
			many.set_instance_color(n, colours[n])
	var inst := MultiMeshInstance3D.new()
	inst.name = name
	inst.multimesh = many
	inst.visibility_range_begin = begin
	inst.visibility_range_end = end
	# No fade: a fading instance draws in the transparent pass, past the depth
	# prepass, so every leaf card behind it shades too. In a dense wood that
	# cost 11 ms of 19. And no margin: without a fade Godot reads the margin
	# as hysteresis, so a chunk not drawn last frame (after a load or a door)
	# only shows inside [begin + margin, end - margin], and the tiers leave a
	# band of shadows with no trees.
	inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	inst.cast_shadow = shadow as GeometryInstance3D.ShadowCastingSetting
	if see:
		inst.layers = SEE_THROUGH
	parent.add_child(inst)


## The model with its bark at one of its LODs (0 the first reduced one, -1
## the lowest), or without bark, and its leaf cards as they are (they carry
## no LODs). A MultiMesh picks one LOD for its whole box, so it would keep a
## chunk of trees at the near one.
func _lod(src: ArrayMesh, bark: bool, which: int) -> ArrayMesh:
	var dst := ArrayMesh.new()
	var surfaces: Array = src.get("_surfaces")
	for s in src.get_surface_count():
		var material := src.surface_get_material(s) as ShaderMaterial
		var is_bark := material != null and material.shader.resource_path.ends_with("tree_bark.gdshader")
		if is_bark and not bark:
			continue
		var arrays := src.surface_get_arrays(s)
		# "lods" runs distance, indices, distance, indices: keep the indices.
		var lods: Array = surfaces[s].get("lods", []).filter(func(l: Variant) -> bool: return l is PackedByteArray)
		if not lods.is_empty():
			var raw: PackedByteArray = lods[which]
			var wide := int(surfaces[s]["vertex_count"]) > 65535
			var idx := PackedInt32Array()
			if wide:
				idx = raw.to_int32_array()
			else:
				idx.resize(raw.size() / 2)
				for n in idx.size():
					idx[n] = raw.decode_u16(n * 2)
			arrays[Mesh.ARRAY_INDEX] = idx
		dst.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		dst.surface_set_material(dst.get_surface_count() - 1, src.surface_get_material(s))
	return dst


## A cone 10 m tall and 3.5 m round, coloured by its instance.
func _cone() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 7
	for n in sides:
		var a := TAU * n / sides
		var b := TAU * (n + 1) / sides
		var pa := Vector3(cos(a) * 3.5, 1.5, sin(a) * 3.5)
		var pb := Vector3(cos(b) * 3.5, 1.5, sin(b) * 3.5)
		st.add_vertex(Vector3(0, 10.0, 0))
		st.add_vertex(pb)
		st.add_vertex(pa)
		st.add_vertex(Vector3(0, 1.5, 0))
		st.add_vertex(pa)
		st.add_vertex(pb)
	st.generate_normals()
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.albedo_color = Color.WHITE
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	return mesh
