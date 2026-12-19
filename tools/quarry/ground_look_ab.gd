extends SceneTree

# A/B for the quarry's Terrain3D ground look: the shader's uniforms and the
# texture sets, rendered side by side from the same cameras, and their cost.
#
#   godot --path . -s tools/quarry/ground_look_ab.gd -- --stills <out dir> --variant base --variant cliffs slope_rock=1 relief_steep_fade=1 --variant cc0 assets=res://world/goblin_quarry/terrain3d/quarry_t3d_assets_cc0.tres slope_rock=1
#   godot --path . --headless -s tools/quarry/ground_look_ab.gd -- --set slope_rock=1 detile_rotation=0.5 [assets=<path>]
#   godot --path . --headless -s tools/quarry/ground_look_ab.gd -- --get
#
# --stills (windowed: Forward+): every variant from every view, as
# <out>/<variant>_<view>.png, then each variant's GPU time at the 25 m view
# (the SubViewport's own measure, as build_terrain3d.gd --stills). A variant
# is a name and the uniforms it sets (value: a number, a;b for a vec2, or
# r;g;b for a colour), and assets=<path> for another Terrain3DAssets. Changes are made in
# memory only. Besides uniforms, a variant takes:
#   material=<path>  another Terrain3DMaterial (its own parameters then apply)
#   data=<dir>       region files from another directory (repaint_native.gd --out)
#   node.<p>=        a Terrain3D property (node.tessellation_level=4)
#   mat.<p>=         a Terrain3DMaterial property (mat.displacement_scale=1)
#   tex.<slot>.<p>=  a texture asset's property by its name (tex.gravel.uv_scale=1)
# --set writes uniforms (and assets) into the quarry's saved material and
# scene: the kept result of an A/B. --get lists the material's uniforms.
# Out dirs belong in the scratchpad, not reports/.

const DIR := "res://world/goblin_quarry/terrain3d/"
const SCENE := DIR + "quarry_terrain3d.tscn"
const MATERIAL := DIR + "quarry_t3d_material.tres"
const ENV := "res://world/goblin_quarry/quarry_environment.tres"
const SIZE := Vector2i(1920, 1080)
const BENCH_WARM := 3.0
const BENCH_TIME := 4.0
# [name, focus xz, distance, pitch (deg)]: the quarry camera's framing
# (looking toward -Z, focus 1 m over the ground) at its 25 m and 8 m pitches.
const VIEWS := [
	["field25", Vector2(65.6, 22.4), 25.0, 65.0],
	["field8", Vector2(65.6, 22.4), 8.0, 35.25],
	["pit25", Vector2(0.0, -48.0), 25.0, 65.0],
	["pitwall", Vector2(0.0, -52.0), 14.0, 30.0],
	["stream25", Vector2(-14.0, -25.5), 25.0, 65.0],
	["camp25", Vector2(66.0, -18.0), 25.0, 65.0],
	["cave", Vector2(-14.0, -72.0), 14.0, 30.0],
	["stream8", Vector2(-14.0, -25.5), 8.0, 35.25],
	["fire8", Vector2(66.0, -8.0), 9.0, 45.0],
	["road8", Vector2(13.0, -20.0), 10.0, 45.0],
]
const ROCK_CAM := Vector3(76.21589, 6.777644, 22.40775)
const ROCK_AT := Vector3(81.6, 3.777644, 32.0)
# m5's cliff_top camera (4 m in front of the rock view's rim), pinned at the
# pre-sculpt values so before and after match.
const CLIFF_CAM := Vector3(79.64214, 11.93189, 28.51191)
const CLIFF_AT := Vector3(86.00518, 12.93189, 39.84821)

var _only: Array = []
var _dress := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ok := false
	if args.size() > 1 and args[0] == "--stills":
		var variants := []
		for a: String in args.slice(2):
			if a.begins_with("--views="):
				_only = Array(a.trim_prefix("--views=").split(","))
			elif a.begins_with("--dress="):
				_dress = a.trim_prefix("--dress=")
			elif a == "--variant":
				variants.append({"name": "v%d" % variants.size(), "vals": {}})
			elif variants.is_empty():
				continue
			elif not a.contains("="):
				variants[-1].name = a
			else:
				var kv := a.split("=", false, 1)
				variants[-1].vals[kv[0]] = kv[1]
		if variants.is_empty():
			variants.append({"name": "base", "vals": {}})
		ok = await _stills(args[1], variants)
	elif args.size() > 1 and args[0] == "--set":
		ok = await _write_material(args.slice(1))
	elif args.size() > 0 and args[0] == "--get":
		var mat := load(MATERIAL) as Terrain3DMaterial
		var ps: Dictionary = mat._get_shader_parameters()
		for k in ps.keys():
			print("%s = %s" % [k, str(ps[k])])
		ok = true
	else:
		push_error("usage: -- --stills <dir> --variant <name> k=v ... | --set k=v ... | --get")
	quit(0 if ok else 1)


func _value(v: String) -> Variant:
	if v.contains(";"):
		var p := v.split(";")
		if p.size() == 2:
			return Vector2(float(p[0]), float(p[1]))
		return Color(float(p[0]), float(p[1]), float(p[2]))
	if v == "true" or v == "false":
		return v == "true"
	return float(v)


func _shader_default(code: String, k: String) -> Variant:
	var m := RegEx.create_from_string("uniform\\s+(\\w+)\\s+%s\\b[^=;]*=\\s*([^;]+);" % k).search(code)
	if m == null:
		push_error("no default for uniform %s" % k)
		return null
	var v := m.get_string(2).strip_edges()
	if m.get_string(1) == "bool":
		return v == "true"
	if v.begins_with("vec3("):
		var p := v.trim_prefix("vec3(").trim_suffix(")").split(",")
		return Vector3(float(p[0]), float(p[1]), float(p[2]))
	if v.begins_with("vec2("):
		var p := v.trim_prefix("vec2(").trim_suffix(")").split(",")
		return Vector2(float(p[0]), float(p[1]))
	return float(v)


## terrain.scn and grass.scn from `--dress=<dir>` (reseat_dressing.gd writes
## them), so the stills show the level and not its bare ground.
func _add_dressing(sv: SubViewport) -> void:
	for f in ["terrain.scn", "grass.scn"]:
		var n: Node = (load(_dress.path_join(f)) as PackedScene).instantiate()
		for c in ["Ground", "GroundBody", "Obstacles", "Grass"]:
			if f == "terrain.scn" and n.has_node(c):
				var gone := n.get_node(c)
				n.remove_child(gone)
				gone.free()
		sv.add_child(n)


func _apply(t: Terrain3D, vals: Dictionary) -> bool:
	# The resources first: the other keys change what they bring.
	if vals.has("data"):
		t.data_directory = vals.data
	for k: String in ["assets", "material"]:
		if not vals.has(k):
			continue
		# A fresh copy, so one variant's changes don't reach the next.
		var res := ResourceLoader.load(vals[k], "", ResourceLoader.CACHE_MODE_IGNORE)
		if res == null:
			push_error("can't load %s %s" % [k, vals[k]])
			return false
		t.set(k, res)
	for i in 2:
		await process_frame
	t.material.get_property_list()  # fills the list of parameters it accepts
	for k: String in vals.keys():
		if k in ["data", "assets", "material"]:
			continue
		var v: Variant = _value(vals[k])
		if k.begins_with("node."):
			t.set(k.trim_prefix("node."), v)
		elif k.begins_with("mat."):
			t.material.set(k.trim_prefix("mat."), v)
			t.material.update(Terrain3DMaterial.FULL_REBUILD)
			t.material.get_property_list()
		elif k.begins_with("tex."):
			var p := k.split(".")
			var hit := false
			for i in t.assets.get_texture_count():
				var ta := t.assets.get_texture_asset(i)
				if ta != null and (p[1] == "all" or ta.name == p[1]):
					ta.set(p[2], v)
					hit = true
			if not hit:
				push_error("no texture asset %s" % p[1])
				return false
		else:
			t.material.set_shader_param(k, v)
	return true


func _write_material(kvs: Array) -> bool:
	var vals := {}
	for a: String in kvs:
		var kv := a.split("=", false, 1)
		vals[kv[0]] = kv[1]
	# A Terrain3DMaterial keeps a uniform only once it is live on a terrain,
	# so set them through the quarry's own Terrain3D, then save its material.
	var t := (load(SCENE) as PackedScene).instantiate() as Terrain3D
	root.add_child(t)
	for i in 3:
		await process_frame
	var mat := t.material
	# The shader's own uniforms (the material lists only those set on it).
	var code := FileAccess.get_file_as_string(DIR + "quarry_t3d_ground.gdshader")
	for k: String in vals.keys():
		if k == "assets":
			continue
		if RegEx.create_from_string("uniform\\s+\\w+\\s+%s\\b" % k).search(code) == null:
			push_error("no uniform %s in the ground shader" % k)
			return false
		mat.set_shader_param(k, _value(vals[k]))
		print("set: %s = %s" % [k, vals[k]])
	if ResourceSaver.save(mat, MATERIAL) != OK:
		push_error("can't save %s" % MATERIAL)
		return false
	if vals.has("assets"):
		# Repoint the scene's Terrain3DAssets ext_resource in its text, so
		# nothing else in the scene is re-saved.
		if load(vals.assets) as Terrain3DAssets == null:
			push_error("can't load assets %s" % vals.assets)
			return false
		var text := FileAccess.get_file_as_string(SCENE)
		var re := RegEx.create_from_string("(\\[ext_resource type=\"Terrain3DAssets\"[^\\]]*?)( uid=\"[^\"]*\")?( path=\")[^\"]*\"")
		if re.search(text) == null:
			push_error("no Terrain3DAssets ext_resource in %s" % SCENE)
			return false
		text = re.sub(text, "$1$3%s\"" % vals.assets)
		var f := FileAccess.open(SCENE, FileAccess.WRITE)
		if f == null:
			push_error("can't save %s" % SCENE)
			return false
		f.store_string(text)
		f.close()
		print("set: assets = %s" % vals.assets)
	return true


func _stills(out_dir: String, variants: Array) -> bool:
	if DisplayServer.get_name() == "headless":
		push_error("stills need a window (Forward+)")
		return false
	var out := ProjectSettings.globalize_path(out_dir) if out_dir.begins_with("res://") else out_dir
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(320, 180)
	var sv := SubViewport.new()
	sv.size = SIZE
	sv.own_world_3d = true
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.use_taa = ProjectSettings.get_setting("rendering/anti_aliasing/quality/use_taa", false)
	sv.msaa_3d = ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)
	sv.screen_space_aa = ProjectSettings.get_setting("rendering/anti_aliasing/quality/screen_space_aa", 0)
	root.add_child(sv)
	preload("res://tools/render_preview.gd").attach(sv)
	var we := WorldEnvironment.new()
	we.environment = load(ENV)
	sv.add_child(we)
	# The quarry scene's sun, as build_terrain3d.gd --stills sets it.
	var sun := DirectionalLight3D.new()
	sun.transform = Transform3D(Basis(Vector3(0.469472, 0, 0.882948), Vector3(0.543597, 0.788011, -0.289036), Vector3(-0.695772, 0.615662, 0.369949)), Vector3(0, 10, 0))
	sun.light_color = Color(1, 0.93, 0.8)
	sun.light_energy = 2.3
	sun.light_volumetric_fog_energy = 1.4
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.92
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 75.0
	sv.add_child(sun)
	# The game's day/night rig bakes the sky's tables and sets the light. Without
	# it the sky lights everything far too bright and flat.
	var driver := SkyDriver.new()
	driver.world_environment = we
	driver.sun = sun
	driver.profile = load("res://world/sky/profiles/temperate.tres")
	driver.pinned_hour = preload("res://world/sky/celestial.gd").DAY_HOUR
	sv.add_child(driver)
	var cam := Camera3D.new()
	cam.fov = 75.0
	cam.far = 400.0
	sv.add_child(cam)
	cam.current = true
	var t: Terrain3D = (load(SCENE) as PackedScene).instantiate()
	sv.add_child(t)
	t.set_camera(cam)
	if _dress != "":
		_add_dressing(sv)
	# Each variant starts from the saved material, assets, data and node.
	var material0 := t.material
	var mat0: Dictionary = material0._get_shader_parameters().duplicate()
	var assets0 := t.assets
	var data0 := t.data_directory
	var node0 := {}

	var views := []
	for v: Array in VIEWS:
		var p: Vector2 = v[1]
		var focus := Vector3(p.x, t.data.get_surface_height(Vector3(p.x, 0.0, p.y)) + 1.0, p.y)
		var pitch := deg_to_rad(v[3])
		views.append([v[0], focus + Vector3(0.0, sin(pitch), cos(pitch)) * float(v[2]), focus])
	views.append(["rock", ROCK_CAM, ROCK_AT])
	views.append(["cliff_top", CLIFF_CAM, CLIFF_AT])
	if not _only.is_empty():
		views = views.filter(func(v: Array) -> bool: return _only.has(v[0]))
	var cost := {}
	# A uniform the material doesn't list is at the shader's default: put it
	# back there after a variant, or variants would pile up.
	var code := FileAccess.get_file_as_string(DIR + "quarry_t3d_ground.gdshader")
	for vr: Dictionary in variants:
		for k: String in vr.vals.keys():
			if k.begins_with("node."):
				node0[k.trim_prefix("node.")] = t.get(k.trim_prefix("node."))
			elif not vr.vals.has("material") and not k.contains(".") and not k in ["assets", "data"] and mat0.get(k) == null:
				mat0[k] = _shader_default(code, k)
	for vr: Dictionary in variants:
		t.material = material0
		for k: String in node0:
			t.set(k, node0[k])
		if t.data_directory != data0:
			t.data_directory = data0
		for k in mat0.keys():
			if mat0[k] != null:
				t.material.set_shader_param(k, mat0[k])
		t.assets = assets0
		if not await _apply(t, vr.vals):
			return false
		for view: Array in views:
			cam.position = view[1]
			cam.look_at(view[2], Vector3.UP)
			for i in 60:
				await process_frame
			var path := out.path_join("%s_%s.png" % [vr.name, view[0]])
			sv.get_texture().get_image().save_png(path)
			print("stills: %s" % path)
		cam.position = views[0][1]
		cam.look_at(views[0][2], Vector3.UP)
		cost[vr.name] = await _bench(sv)
	for k in cost.keys():
		print("bench: %s, ground alone, 25 m view %s: GPU %.3f ms" % [k, SIZE, cost[k]])
	return true


func _bench(sv: SubViewport) -> float:
	var rid := sv.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var start := Time.get_ticks_usec()
	while Time.get_ticks_usec() - start < BENCH_WARM * 1e6:
		await process_frame
	var gpu := 0.0
	var frames := 0
	start = Time.get_ticks_usec()
	while Time.get_ticks_usec() - start < BENCH_TIME * 1e6:
		await process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		frames += 1
	return gpu / maxf(frames, 1)
