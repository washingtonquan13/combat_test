## Dev stills for sky_dev_atmo.gdshader (sky only, no level). Run:
##   godot --path . --script res://world/sky/dev/sky_dev_stills.gd -- [--suffix X] [--per-pixel]
##       [--moods day,dusk,sun3] [--views a,b,c] [--set param=value,param=value]
## Writes reports/sky/atmo_dev_<mood>_<view>[_suffix].png, mood in day, dusk,
## sun3 (dusk light with the sun at 3 deg). Views: a = play pitch -45, b =
## looking up 60, c = horizon pitch +6, all facing the sun's azimuth.
extends SceneTree

const SIZE := Vector2i(1280, 720)
const YAW_DEG := -115.51

var _vp: SubViewport
var _env: WorldEnvironment
var _sun: DirectionalLight3D
var _cam: Camera3D
var _mat: ShaderMaterial
var _luts: Node


func _initialize() -> void:
	_run.call_deferred()


func _arg(name: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""


func _run() -> void:
	var suffix := _arg("--suffix")
	var per_pixel := OS.get_cmdline_user_args().has("--per-pixel")
	_vp = SubViewport.new()
	_vp.size = SIZE
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://world/sky/dev/sky_dev_atmo.gdshader")
	_env = WorldEnvironment.new()
	_vp.add_child(_env)
	_sun = DirectionalLight3D.new()
	_vp.add_child(_sun)
	_cam = Camera3D.new()
	_cam.fov = 70.0
	_cam.position = Vector3(0, 25, 0)
	_vp.add_child(_cam)
	_cam.make_current()
	_luts = load("res://world/sky/sky_atmosphere_luts.gd").new()
	_luts.sky_material = _mat
	_luts.sun = _sun
	root.add_child(_luts)
	_mat.set_shader_parameter("atmo_sky_per_pixel", per_pixel)

	var moods := ["day", "dusk", "sun3"] if _arg("--moods") == "" else Array(_arg("--moods").split(","))
	var views := ["a", "b", "c"] if _arg("--views") == "" else Array(_arg("--views").split(","))
	for mood in moods:
		_set_mood(mood)
		for kv in _arg("--set").split(",", false):
			var pair := kv.split("=")
			_mat.set_shader_parameter(pair[0], float(pair[1]))
		for view in views:
			_set_view(view)
			for i in 6:
				await process_frame
			await RenderingServer.frame_post_draw
			var img := _vp.get_texture().get_image()
			var name := "atmo_dev_%s_%s%s.png" % [mood, view, ("_" + suffix) if suffix != "" else ""]
			img.save_png("res://reports/sky/" + name)
			print("wrote ", name)
		_print_lut_stats(mood)
	quit()


func _set_mood(mood: String) -> void:
	var day := mood == "day"
	var env: Environment = load("res://world/goblin_quarry/%s.tres"
			% ("quarry_environment" if day else "dusk_environment")).duplicate()
	var sky := Sky.new()
	sky.sky_material = _mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky = sky
	env.volumetric_fog_enabled = false
	env.fog_enabled = false
	_env.environment = env
	var elev := 38.0 if day else (11.59 if mood == "dusk" else 3.0)
	var e := deg_to_rad(elev)
	var y := deg_to_rad(YAW_DEG)
	var to_sun := Vector3(sin(y) * cos(e), sin(e), cos(y) * cos(e))
	_sun.basis = Basis.looking_at(-to_sun, Vector3.UP if absf(to_sun.y) < 0.99 else Vector3.FORWARD)
	_sun.light_color = Color(1, 0.93, 0.8) if day else Color(1, 0.86, 0.72)
	_sun.light_energy = 2.3 if day else 4.0
	# Mood values from quarry_{day,dusk}_sky.tres; ground albedo is the
	# sRGB (0.36, 0.4, 0.3) there, linearised.
	_mat.set_shader_parameter("sky_exposure", 5.0 if day else 7.0)
	_mat.set_shader_parameter("light_color_amount", 0.3 if day else 0.6)
	_mat.set_shader_parameter("atmo_ozone_strength", 1.0 if day else 2.0)
	_mat.set_shader_parameter("atmo_density", 1.0 if day else 1.3)
	_mat.set_shader_parameter("atmo_ground_albedo", Vector3(0.106, 0.133, 0.073))
	_mat.set_shader_parameter("sun_disk_intensity", 200.0 if day else 80.0)
	_mat.set_shader_parameter("dither_strength", 0.008 if day else 0.02)


func _set_view(view: String) -> void:
	var y := deg_to_rad(YAW_DEG)
	var yaw_off := 0.0
	var pitch := 0.0
	match view:
		"a":
			pitch = -45.0
		"b":
			pitch = 60.0
			yaw_off = 30.0
		"c":
			pitch = 6.0
	var yy := y + deg_to_rad(yaw_off)
	var p := deg_to_rad(pitch)
	var fwd := Vector3(sin(yy) * cos(p), sin(p), cos(yy) * cos(p))
	_cam.basis = Basis.looking_at(fwd, Vector3.UP)


func _print_lut_stats(mood: String) -> void:
	var sv: Image = _luts.read_lut(3)
	var amb: Image = _luts.read_lut(2)
	if sv == null or amb == null:
		print("no LUTs")
		return
	var mu_s := sin(deg_to_rad(38.0 if mood == "day" else (11.59 if mood == "dusk" else 3.0)))
	var x := clampi(int(round((mu_s * 0.5 + 0.5) * 31.0)), 0, 31)
	var zen := sv.get_pixel(96, 0)
	var a0 := amb.get_pixel(x, 0)
	var a1 := amb.get_pixel(x, 1)
	print("%s zenith L=%s  2piL=%s  ambient(h~0)=%s ambient(h~3km)=%s" % [mood,
			_c(zen), _c(zen * TAU), _c(a0), _c(a1)])


func _c(c: Color) -> String:
	return "(%.4f %.4f %.4f)" % [c.r, c.g, c.b]
