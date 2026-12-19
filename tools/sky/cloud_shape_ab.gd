extends SceneTree
## Cloud shape A/B: sky only (real LUTs), every config matched to the shipped
## sky's cover, then stills from fixed views at two cloud clocks. Windowed
## Forward+ like sky_stills.gd (needs RenderingDevice for the LUTs):
##   godot.console.exe --path . --resolution 320x180 --position 20,20 \
##       -s res://tools/sky/cloud_shape_ab.gd -- --out <dir> [--mood day|dusk]
##       [--sun-elev <deg>] [--configs <json>] [--only name,name]
## --out <dir>   output dir (a bare first argument works too).
## --mood        day (default) or dusk = dusk_environment.tres + the sun that
##               the old goblin_quarry.gd _go_dusk() set (3 deg, yaw -115.51, (1,0.5,0.28), 2.5).
## --sun-elev    sun elevation in degrees, keeping the mood's yaw.
## --configs     JSON list of {"name", "uniforms": {k: v}, optional "match":
##               uniform to bisect to the target cover, "match_dir": +1 if
##               raising it adds cloud (-1 otherwise, default +1),
##               "match_range": [lo, hi]}. Default: the built-in set below.
## --only        comma list of config names. The target cover is always the
##               shipped material (no overrides) in the same mood and sun.
## Writes <config>_<view>_t<clock>.png, clear_<view>.png (cloudless sky, for
## tools/sky/make_sheet.py metrics), settings.json (matched uniforms) and
## meta.json (mood, sun, target and per-config cover).

const DAY_SUN := Vector3(-0.695772, 0.615662, 0.369949)
const MEASURE_VIEWS := [[0.0, 22.0], [90.0, 22.0], [180.0, 22.0], [270.0, 22.0]]
const MEASURE_CLOCKS := [0.0, 1800.0]
const SHOT_VIEWS := {"a": [30.0, 12.0], "b": [60.0, 25.0], "c": [90.0, 4.0], "up": [90.0, 45.0]}
const SHOT_CLOCKS := [0.0, 1800.0]
const DUSK_ELEV := 3.0  # goblin_quarry.gd DUSK_SUN_ELEVATION_DEG
const DUSK_YAW := -115.51  # DUSK_SUN_YAW_DEG
const DUSK_COLOR := Color(1.0, 0.5, 0.28)  # DUSK_SUN_COLOR
const DUSK_ENERGY := 2.5  # DUSK_SUN_ENERGY
const DAY_COLOR := Color(1, 0.93, 0.8)
const DAY_ENERGY := 2.3

# name: [settings, match key or "", match direction (+1 = raising the key adds cloud)]
var CONFIGS := {
	"m1_base": [{}, "", 0],
	"m1_passA_literal": [{"cloud_proc_scale_km": 42.0, "cloud_proc_weather_km": 120.0, "cloud_proc_body_km": 4.5,
		"cloud_proc_body_strength": 0.55, "cloud_proc_detail_km": 1.2, "cloud_proc_detail_strength": 0.2,
		"cloud_proc_smoothness": 0.06}, "", 0],
	"m1_A1_scales": [{"cloud_proc_scale_km": 42.0, "cloud_proc_weather_km": 120.0}, "cloud_proc_density", 1],
	"m1_A2_body": [{"cloud_proc_scale_km": 42.0, "cloud_proc_weather_km": 120.0, "cloud_proc_body_km": 4.5,
		"cloud_proc_body_strength": 0.55}, "cloud_proc_density", 1],
	"m1_A3_detail": [{"cloud_proc_scale_km": 42.0, "cloud_proc_weather_km": 120.0, "cloud_proc_body_km": 4.5,
		"cloud_proc_body_strength": 0.55, "cloud_proc_detail_km": 1.2, "cloud_proc_detail_strength": 0.2},
		"cloud_proc_density", 1],
	"m1_A4_far": [{"cloud_proc_scale_km": 42.0, "cloud_proc_weather_km": 120.0, "cloud_proc_body_km": 4.5,
		"cloud_proc_body_strength": 0.55, "cloud_proc_detail_km": 1.2, "cloud_proc_detail_strength": 0.2,
		"cloud_proc_far_smooth_start_km": 20.0, "cloud_proc_far_smooth_end_km": 60.0, "cloud_proc_weather_lod": 1.0},
		"cloud_proc_density", 1],
	"m2_base": [{"cloud_shape_mode": 2}, "cloud_cu_threshold", -1],
	"m2_passB_literal": [{"cloud_shape_mode": 2, "cloud_cu_cell_km": 24.0, "cloud_cu_cluster_km": 160.0,
		"cloud_cu_mass_km": 8.0, "cloud_cu_mass_erosion": 0.55, "cloud_cu_mid_km": 3.5, "cloud_cu_mid_erosion": 0.45,
		"cloud_cu_fine_km": 1.0, "cloud_cu_fine_erosion": 0.2}, "", 0],
	"m2_B1_scales": [{"cloud_shape_mode": 2, "cloud_cu_cell_km": 24.0, "cloud_cu_cluster_km": 160.0,
		"cloud_cu_mass_km": 8.0, "cloud_cu_mid_km": 3.5, "cloud_cu_fine_km": 1.0}, "cloud_cu_threshold", -1],
	"m2_B2_half_erosion": [{"cloud_shape_mode": 2, "cloud_cu_cell_km": 24.0, "cloud_cu_cluster_km": 160.0,
		"cloud_cu_mass_km": 8.0, "cloud_cu_mid_km": 3.5, "cloud_cu_fine_km": 1.0, "cloud_cu_mass_erosion": 0.72,
		"cloud_cu_mid_erosion": 0.62, "cloud_cu_fine_erosion": 0.35}, "cloud_cu_threshold", -1],
	"m2_B3_passB": [{"cloud_shape_mode": 2, "cloud_cu_cell_km": 24.0, "cloud_cu_cluster_km": 160.0,
		"cloud_cu_mass_km": 8.0, "cloud_cu_mass_erosion": 0.55, "cloud_cu_mid_km": 3.5, "cloud_cu_mid_erosion": 0.45,
		"cloud_cu_fine_km": 1.0, "cloud_cu_fine_erosion": 0.2}, "cloud_cu_threshold", -1],
}

var sv: SubViewport
var cam: Camera3D
var mat: ShaderMaterial
var defaults := {}
var clear_cache := {}
var to_sun := DAY_SUN.normalized()


func _initialize() -> void:
	_run.call_deferred()


func _arg(name: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""


## [{name, uniforms, match, dir, range}] from --configs, else CONFIGS.
func _load_configs() -> Array:
	var list := []
	if _arg("--configs") != "":
		var path := _arg("--configs")
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		assert(parsed is Array, "--configs must be a JSON list: " + path)
		for c: Dictionary in parsed:
			list.append({"name": c["name"], "uniforms": c.get("uniforms", {}), "match": c.get("match", ""),
					"dir": int(c.get("match_dir", 1)), "range": c.get("match_range", [])})
	else:
		for n in CONFIGS:
			list.append({"name": n, "uniforms": CONFIGS[n][0], "match": CONFIGS[n][1], "dir": CONFIGS[n][2],
					"range": []})
	return list


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := _arg("--out")
	if out_dir == "":
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	var only := []
	if _arg("--only") != "":
		only = Array(_arg("--only").split(","))
	var mood := _arg("--mood") if _arg("--mood") != "" else "day"
	var day := mood == "day"
	if not day:
		var e := deg_to_rad(DUSK_ELEV)
		var y := deg_to_rad(DUSK_YAW)
		to_sun = Vector3(sin(y) * cos(e), sin(e), cos(y) * cos(e))
	if _arg("--sun-elev") != "":
		var e2 := deg_to_rad(float(_arg("--sun-elev")))
		var y2 := atan2(to_sun.x, to_sun.z)
		to_sun = Vector3(sin(y2) * cos(e2), sin(e2), cos(y2) * cos(e2))
	var configs := _load_configs()
	root.size = Vector2i(320, 180)
	sv = SubViewport.new()
	sv.own_world_3d = true
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(sv)
	preload("res://tools/render_preview.gd").attach(sv)
	var env: Environment = load("res://world/goblin_quarry/%s.tres"
			% ("quarry_environment" if day else "dusk_environment")).duplicate()
	env.volumetric_fog_enabled = false
	env.fog_enabled = false
	var sky := Sky.new()
	mat = (env.sky.sky_material as ShaderMaterial).duplicate()
	sky.sky_material = mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky = sky
	var we := WorldEnvironment.new()
	we.environment = env
	sv.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.basis = Basis.looking_at(-to_sun, Vector3.UP)
	sun.light_color = DAY_COLOR if day else DUSK_COLOR
	sun.light_energy = DAY_ENERGY if day else DUSK_ENERGY
	sv.add_child(sun)
	var luts: Node = load("res://world/sky/sky_atmosphere_luts.gd").new()
	luts.sky_material = mat
	luts.sun = sun
	root.add_child(luts)
	cam = Camera3D.new()
	cam.far = 4000.0
	sv.add_child(cam)
	cam.position = Vector3(0, 25, 0)
	cam.current = true
	# Defaults of every key any config touches.
	var keys := {"cloud_shape_mode": 0, "cloud_coverage": 0, "cloud_proc_density": 0, "cloud_cu_threshold": 0}
	for c in configs:
		for k in c["uniforms"]:
			keys[k] = 0
		if c["match"] != "":
			keys[c["match"]] = 0
	for k in keys:
		defaults[k] = mat.get_shader_parameter(k)
	for i in 10:
		await process_frame

	# Target: the shipped sky's cover.
	var target := await _coverage({})
	print("TARGET shipped cover=%.4f" % target)
	var results := {}
	var covers := {}
	for cfg: Dictionary in configs:
		var name: String = cfg["name"]
		if not only.is_empty() and not only.has(name):
			continue
		var settings: Dictionary = cfg["uniforms"].duplicate()
		if cfg["match"] != "":
			var key: String = cfg["match"]
			var dir: int = cfg["dir"]
			var lo := 0.2
			var hi := 0.9 if key == "cloud_cu_threshold" else 0.8
			if cfg["range"].size() == 2:
				lo = float(cfg["range"][0])
				hi = float(cfg["range"][1])
			for it in 9:
				var mid := (lo + hi) * 0.5
				settings[key] = mid
				var cv := await _coverage(settings)
				if (cv < target) == (dir > 0):
					lo = mid
				else:
					hi = mid
			settings[key] = (lo + hi) * 0.5
		var cover := await _coverage(settings)
		results[name] = settings
		covers[name] = cover
		print("CONFIG %s cover=%.4f settings=%s" % [name, cover, JSON.stringify(settings)])
		cam.fov = 75.0
		sv.size = Vector2i(960, 540)
		for v in SHOT_VIEWS:
			for t in SHOT_CLOCKS:
				var img := await _shot(settings, SHOT_VIEWS[v], t)
				img.save_png("%s/%s_%s_t%d.png" % [out_dir, name, v, int(t)])
	for v in SHOT_VIEWS:
		(await _shot({"cloud_shape_mode": 0, "cloud_coverage": 0.0}, SHOT_VIEWS[v], 0.0)).save_png(
				"%s/clear_%s.png" % [out_dir, v])
	var f := FileAccess.open(out_dir + "/settings.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(results, "  "))
	f.close()
	var m := FileAccess.open(out_dir + "/meta.json", FileAccess.WRITE)
	m.store_string(JSON.stringify({"mood": mood, "to_sun": [to_sun.x, to_sun.y, to_sun.z], "target_cover": target,
			"cover": covers}, "  "))
	m.close()
	quit()


func _apply(settings: Dictionary) -> void:
	for k in defaults:
		mat.set_shader_parameter(k, defaults[k])
	for k in settings:
		mat.set_shader_parameter(k, settings[k])


func _shot(settings: Dictionary, view: Array, clock: float) -> Image:
	_apply(settings)
	RenderingServer.global_shader_parameter_set(&"sky_cloud_clock", clock)
	mat.set_shader_parameter("cloud_time", clock)
	var yy := atan2(to_sun.x, to_sun.z) + deg_to_rad(view[0])
	var p := deg_to_rad(view[1])
	cam.basis = Basis.looking_at(Vector3(sin(yy) * cos(p), sin(p), cos(yy) * cos(p)), Vector3.UP)
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	return sv.get_texture().get_image()


## Fraction of pixels in the measure views that differ from the cloudless sky.
func _coverage(settings: Dictionary) -> float:
	cam.fov = 90.0
	sv.size = Vector2i(320, 180)
	var total := 0.0
	var n := 0
	for v in MEASURE_VIEWS:
		var key := str(v)
		if not clear_cache.has(key):
			clear_cache[key] = await _shot({"cloud_shape_mode": 0, "cloud_coverage": 0.0}, v, 0.0)
		var clear: Image = clear_cache[key]
		for t in MEASURE_CLOCKS:
			var img := await _shot(settings, v, t)
			var hit := 0
			var cnt := 0
			for y in range(0, img.get_height(), 2):
				for x in range(0, img.get_width(), 2):
					var a := img.get_pixel(x, y)
					var b := clear.get_pixel(x, y)
					cnt += 1
					if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.06:
						hit += 1
			total += float(hit) / cnt
			n += 1
	return total / n
