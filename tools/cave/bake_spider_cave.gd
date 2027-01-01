extends SceneTree

# Bakes the spider cave from tools/cave/cave_volume.py: the rock (walls, roof,
# bridge, fallen blocks) into world/spider_cave/rock.scn, and the floor into
# Terrain3D regions under world/spider_cave/ground/, with their textures,
# material and loose stones.
#
#   godot --path . --headless -s tools/cave/bake_spider_cave.gd
#   ... -- --from=<dir>    use what cave_volume.py already wrote there
#
# It OVERWRITES the region files, and any painting done on them by hand.
#
# The rock's collision is the same triangles as the mesh, one-sided, so the
# nav grid reads walls and roof exactly and a ray from the camera above the
# roof passes through it.

const OUT := "res://world/spider_cave/"
const GROUND := OUT + "ground/"
const TEX := "res://world/goblin_quarry/terrain3d/textures_native/"
const STONES := "res://world/goblin_quarry/meshes/"
const N := 512 # GROUND_N, GROUND_LO in cave_volume.py
const LO := -64.0
const MOUTH_Z := 29.6
const TILE := 12.0 # the rock is cut into pieces this big, so the camera and the lamps can leave some out

# The order is the texture id cave_volume.py paints with. tile: metres a
# repeat covers. Tints are colder and darker than the quarry's: no sun here.
const SLOTS := [
	{"name": "rock", "tex": "cliff_rock", "tile": 4.0, "depth": 1.3, "ao": 0.8, "disp": 0.6, "tint": Color(1.02, 1.32, 1.72)},
	{"name": "earth", "tex": "packed_earth", "tile": 3.0, "depth": 1.0, "disp": 0.3, "detile": 0.15, "tint": Color(0.78, 0.98, 1.28)},
	{"name": "gravel", "tex": "gravel", "tile": 2.5, "depth": 1.2, "ao": 0.8, "disp": 0.5, "detile": 0.2, "tint": Color(1.3, 1.26, 1.32)},
	{"name": "stones", "tex": "loose_stones", "tile": 3.0, "depth": 1.3, "ao": 0.8, "disp": 0.5, "detile": 0.2, "tint": Color(1.2, 1.35, 1.6)},
	{"name": "scree", "tex": "scree", "tile": 3.0, "depth": 1.3, "ao": 0.9, "disp": 0.6, "detile": 0.2, "tint": Color(1.05, 1.07, 1.12)},
	{"name": "mud", "tex": "mud", "tile": 3.0, "rough": -0.1, "disp": 0.3, "detile": 0.15, "tint": Color(1.35, 1.36, 1.44)},
	{"name": "pebbles", "tex": "riverbed", "tile": 2.5, "depth": 1.3, "ao": 0.8, "disp": 0.7, "detile": 0.2, "tint": Color(0.8, 0.86, 0.95)},
]
# The quarry's low pebbles and stones: tools/quarry/make_pebbles.gd.
const PEBBLES := "res://world/goblin_quarry/terrain3d/litter/"
# Loose stones, drawn with the walls' own rock: cave_volume.py's LITTER.
const LITTER := [
	{"name": "chip", "mesh": PEBBLES + "pebble_0", "far": 40.0, "shadow": false},
	{"name": "stone", "mesh": PEBBLES + "stone_0", "far": 70.0},
	{"name": "slab_a", "mesh": STONES + "rock_moss_set_02_1", "far": 100.0},
	{"name": "slab_b", "mesh": STONES + "rock_moss_set_02_2", "far": 100.0},
	{"name": "lump_a", "mesh": STONES + "rock_moss_set_01_4", "far": 100.0},
]
const MATERIAL := {"auto_shader_enabled": false, "dual_scaling_enabled": false, "macro_variation_enabled": true, "projection_enabled": true}
const PARAMS := {"blend_sharpness": 0.28, "macro_variation1": Color(1.0, 0.98, 0.95), "macro_variation2": Color(0.86, 0.87, 0.9), "macro_variation_slope": 0.333}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var dir := OS.get_user_data_dir().path_join("cave_bake")
	var given := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--from="):
			dir = a.trim_prefix("--from=")
			given = true
	if not given:
		var out: Array = []
		var code := OS.execute("python", ["-I", ProjectSettings.globalize_path("res://tools/cave/cave_volume.py"), dir], out, true)
		print("".join(out))
		if code != 0:
			push_error("cave_volume.py failed: %d" % code)
			quit(1)
			return
	var ok := _materials() and _rock(dir) and await _floor(dir) and _webs(dir) and _outside(dir)
	print("%s, %d ms" % ["done" if ok else "FAILED", Time.get_ticks_msec() - t0])
	quit(0 if ok else 1)


func _save(res: Resource, path: String, flags := 0) -> bool:
	var err := ResourceSaver.save(res, path, flags)
	if err != OK:
		push_error("can't save %s: %d" % [path, err])
	else:
		res.take_over_path(path)
	return err == OK


# The walls' material and the loose stones', from the same slots as the floor.
func _materials() -> bool:
	for loose: bool in [false, true]:
		var mat := ShaderMaterial.new()
		mat.shader = load(OUT + "cave_wall.gdshader")
		for i: int in [0, 1, 3]:
			var s: Dictionary = SLOTS[i]
			mat.set_shader_parameter(s.name + "_albedo", load(TEX + s.tex + "_albedo_height.res"))
			mat.set_shader_parameter(s.name + "_normal", load(TEX + s.tex + "_normal_rough.res"))
			mat.set_shader_parameter(s.name + "_tile", 1.0 / s.tile)
			var t: Color = s.tint
			# The floor is multiplied by its painted colour too (0.84 there).
			mat.set_shader_parameter(s.name + "_tint", Vector3(t.r, t.g, t.b) * (0.7 if i else 0.95))
		mat.set_shader_parameter("loose", loose)
		if not _save(mat, OUT + ("cave_stone.tres" if loose else "cave_wall.tres")):
			return false
	return true


func _floats(path: String) -> PackedFloat32Array:
	return FileAccess.get_file_as_bytes(path).to_float32_array()


func _rock(dir: String) -> bool:
	var verts := _floats(dir.path_join("verts.bin"))
	var normals := _floats(dir.path_join("normals.bin"))
	var ao := _floats(dir.path_join("ao.bin"))
	var masks := _floats(dir.path_join("masks.bin"))
	var index := FileAccess.get_file_as_bytes(dir.path_join("index.bin")).to_int32_array()
	var piece := FileAccess.get_file_as_bytes(dir.path_join("piece.bin"))
	var tiles := {} # Vector2i, or a column's number -> the indices of its triangles
	for t in range(0, index.size(), 3):
		var k := index[t] * 3
		var key: Variant = Vector2i(floori(verts[k] / TILE), floori(verts[k + 2] / TILE))
		@warning_ignore("integer_division")
		var part := piece[t / 3]
		if part > 0 and part < 255:
			key = int(part)
		if not tiles.has(key):
			tiles[key] = []
		tiles[key].append(t)
	var root := Node3D.new()
	root.name = "CaveRock"
	var body := StaticBody3D.new()
	body.name = "RockBody"
	root.add_child(body)
	body.owner = root
	var wall: Material = load(OUT + "cave_wall.tres")
	for key: Variant in tiles:
		var known := {}
		var v := PackedVector3Array()
		var nrm := PackedVector3Array()
		var col := PackedColorArray()
		var uv := PackedVector2Array()
		var ind := PackedInt32Array()
		var faces := PackedVector3Array()
		for t: int in tiles[key]:
			for c in 3:
				var i := index[t + c]
				if not known.has(i):
					known[i] = v.size()
					v.append(Vector3(verts[i * 3], verts[i * 3 + 1], verts[i * 3 + 2]))
					nrm.append(Vector3(normals[i * 3], normals[i * 3 + 1], normals[i * 3 + 2]))
					# Openness close by, hollow or crest, runoff, openness far out.
					col.append(Color(ao[i], masks[i * 4], masks[i * 4 + 1], masks[i * 4 + 2]))
					uv.append(Vector2(masks[i * 4 + 3], 0.0))
				ind.append(known[i])
				if piece[t / 3] < 255:
					faces.append(v[known[i]])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = nrm
		arrays[Mesh.ARRAY_COLOR] = col
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = ind
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, wall)
		var mi := MeshInstance3D.new()
		mi.name = "Rock_%d_%d" % [key.x, key.y] if key is Vector2i else "Rock"
		mi.mesh = mesh
		# Daylight falls on the roof's outside; its back faces have to block it.
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		# A column is a body with its own mesh under it, so WallCutaway fades it
		# when it hides someone. The walls' meshes stand beside their body: they
		# never fade.
		var solid := body
		if not key is Vector2i:
			solid = StaticBody3D.new()
			solid.name = "Column%d" % key
			root.add_child(solid)
			solid.owner = root
			solid.add_child(mi)
		else:
			root.add_child(mi)
		mi.owner = root
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.name = "Collision_%d_%d" % [key.x, key.y] if key is Vector2i else "Collision"
		cs.shape = shape
		solid.add_child(cs)
		cs.owner = root
	var packed := PackedScene.new()
	packed.pack(root)
	root.free()
	print("rock: %d triangles in %d pieces" % [index.size() / 3, tiles.size()])
	return _save(packed, OUT + "rock.scn", ResourceSaver.FLAG_COMPRESS)


# The way out: the sheet across the gap, in the gap's own shape, and what is
# seen on it. The scene's Outside node holds the script and the lamps.
func _outside(dir: String) -> bool:
	var f := _floats(dir.path_join("mouth.bin"))
	var outline := PackedVector2Array()
	for i in range(0, f.size(), 2):
		outline.append(Vector2(f[i], f[i + 1]))
	# Its edge goes a little way into the rock.
	outline = Geometry2D.offset_polygon(outline, 0.12)[0]
	var points := PackedVector3Array()
	for p in outline:
		points.append(Vector3(p.x, p.y, MOUTH_Z))
	var index := Geometry2D.triangulate_polygon(outline)
	var a := points[index[0]]
	if (points[index[1]] - a).cross(points[index[2]] - a).z < 0.0:
		index.reverse() # clockwise from inside the cave
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = load(OUT + "outside_view.gdshader")
	mat.set_shader_parameter("pictures", load(OUT + "outside_pictures.jpg"))
	mat.set_shader_parameter("eye", Vector3(0.0, 1.6, MOUTH_Z))
	mesh.surface_set_material(0, mat)
	return _save(mesh, OUT + "outside_sheet.res")


# Written as text: FixedSurfaceLayer's script needs the game's autoloads, which
# a tool run hasn't got.
func _webs(dir: String) -> bool:
	var f := _floats(dir.path_join("webs.bin"))
	var cells := PackedStringArray()
	for i in range(0, f.size(), 3):
		cells.append("%d, %.3f, %d" % [f[i], f[i + 1], f[i + 2]])
	var scene := FileAccess.open(OUT + "webs.tscn", FileAccess.WRITE)
	if scene == null:
		push_error("can't write webs.tscn")
		return false
	scene.store_string("""[gd_scene load_steps=3 format=3]

[ext_resource type="Script" path="res://systems/surface_system/fixed_surface_layer.gd" id="1_layer"]
[ext_resource type="Resource" path="res://data/surfaces/spider_web.tres" id="2_web"]

[node name="Webs" type="Node3D"]
script = ExtResource("1_layer")
surface = ExtResource("2_web")
cells = PackedVector3Array(%s)
""" % ", ".join(cells))
	scene.close()
	return true


func _assets() -> Terrain3DAssets:
	var assets := Terrain3DAssets.new()
	for i in SLOTS.size():
		var s: Dictionary = SLOTS[i]
		var ta := Terrain3DTextureAsset.new()
		ta.name = s.name
		ta.id = i
		ta.albedo_color = (s.tint as Color).linear_to_srgb()
		ta.albedo_texture = load(TEX + s.tex + "_albedo_height.res")
		ta.normal_texture = load(TEX + s.tex + "_normal_rough.res")
		ta.uv_scale = 2.0 / float(s.tile) # as native_ground.gd
		ta.normal_depth = s.get("depth", 1.0)
		ta.ao_strength = s.get("ao", 0.6)
		ta.roughness = s.get("rough", 0.0)
		ta.displacement_scale = s.get("disp", 0.0)
		ta.detiling_rotation = s.get("detile", 0.0)
		ta.detiling_shift = s.get("detile", 0.0)
		assets.set_texture_asset(i, ta)
	for i in LITTER.size():
		var l: Dictionary = LITTER[i]
		var mi := MeshInstance3D.new()
		mi.name = l.name
		mi.mesh = load(l.mesh + ".res")
		var scene := PackedScene.new()
		scene.pack(mi)
		mi.free()
		if not _save(scene, GROUND + l.name + ".tscn"):
			return null
		var ma := Terrain3DMeshAsset.new()
		ma.name = l.name
		ma.id = i
		ma.scene_file = load(GROUND + l.name + ".tscn")
		ma.cast_shadows = RenderingServer.SHADOW_CASTING_SETTING_ON if l.get("shadow", true) else RenderingServer.SHADOW_CASTING_SETTING_OFF
		ma.lod0_range = l.far
		ma.fade_margin = 4.0
		ma.material_override = load(OUT + "cave_stone.tres")
		assets.set_mesh_asset(i, ma)
	return assets if _save(assets, GROUND + "cave_t3d_assets.tres") else null


func _floor(dir: String) -> bool:
	for f in DirAccess.get_files_at(GROUND):
		if f.begins_with("terrain3d") and f.ends_with(".res"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(GROUND + f))
	var assets := _assets()
	if assets == null:
		return false
	var cam := Camera3D.new()
	root.add_child(cam)
	var t := Terrain3D.new()
	t.name = "CaveGround"
	t.vertex_spacing = 0.25
	var mat := Terrain3DMaterial.new()
	t.material = mat
	t.assets = assets
	t.collision_mode = 0
	t.tessellation_level = 4
	t.displacement_scale = 1.0
	t.free_editor_textures = false
	root.add_child(t)
	t.set_camera(cam)
	for i in 3:
		await process_frame
	# A Terrain3DMaterial keeps a parameter only once it is live on a terrain.
	for k: String in MATERIAL:
		mat.set(k, MATERIAL[k])
	mat.update(Terrain3DMaterial.FULL_REBUILD)
	await process_frame
	mat.get_property_list()
	for k: String in PARAMS:
		mat.set_shader_param(k, PARAMS[k])
	# Outside the regions there is nothing, not an endless plain.
	mat.world_background = Terrain3DMaterial.NONE
	if not _save(mat, GROUND + "cave_t3d_material.tres"):
		return false

	var high := Image.create_from_data(N, N, false, Image.FORMAT_RF, FileAccess.get_file_as_bytes(dir.path_join("height.bin")))
	var control := Image.create_from_data(N, N, false, Image.FORMAT_RF, FileAccess.get_file_as_bytes(dir.path_join("control.bin")))
	var color := Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes(dir.path_join("color.bin")))
	t.data.import_images([high, control, color], Vector3(LO, 0.0, LO), 0.0, 1.0)
	for i in LITTER.size():
		var f := _floats(dir.path_join("litter_%s.bin" % LITTER[i].name))
		var xforms: Array[Transform3D] = []
		var colors := PackedColorArray()
		for k in range(0, f.size(), 12):
			xforms.append(Transform3D(
				Vector3(f[k], f[k + 4], f[k + 8]), Vector3(f[k + 1], f[k + 5], f[k + 9]),
				Vector3(f[k + 2], f[k + 6], f[k + 10]), Vector3(f[k + 3], f[k + 7], f[k + 11])))
			colors.append(Color.WHITE)
		t.instancer.add_transforms(i, xforms, colors, false)
	for loc: Vector2i in t.data.get_region_locations():
		t.data.get_region(loc).set_modified(true)
	t.data.save_directory(GROUND.trim_suffix("/"))
	var wrong := 0
	var want := high.get_data().to_float32_array()
	for z in range(0, N, 7):
		for x in range(0, N, 7):
			if absf(t.data.get_height(Vector3(LO + x * 0.25, 0, LO + z * 0.25)) - want[z * N + x]) > 0.001:
				wrong += 1
	print("floor: regions %s, %d heights off" % [t.data.get_region_locations(), wrong])
	root.remove_child(t)
	t.free()

	var scene := FileAccess.open(GROUND + "cave_ground.tscn", FileAccess.WRITE)
	scene.store_string("""[gd_scene load_steps=4 format=3]

[ext_resource type="Terrain3DMaterial" path="%scave_t3d_material.tres" id="1_mat"]
[ext_resource type="Terrain3DAssets" path="%scave_t3d_assets.tres" id="2_assets"]
[ext_resource type="Script" path="%scave_ground.gd" id="3_ground"]

[node name="CaveGround" type="Terrain3D"]
data_directory = "%s"
material = ExtResource("1_mat")
assets = ExtResource("2_assets")
collision_mode = 0
tessellation_level = 4
displacement_scale = 1.0
free_editor_textures = false
vertex_spacing = 0.25
script = ExtResource("3_ground")

[node name="GroundBody" type="StaticBody3D" parent="."]
""" % [GROUND, GROUND, GROUND, GROUND.trim_suffix("/")])
	scene.close()
	return wrong == 0
