extends SceneTree
## DEV ONLY: renders stills of world/sky/dev/sky_dev_clouds.gdshader.
## Run with the patched Forward+ exe, windowed (not headless):
##   godot.console.exe --path . --resolution 320x180 --position 20,20 \
##       -s res://world/sky/dev/render_cloud_stills.gd -- [prefix] [only=shot,shot] [k=v ...]
## Writes reports/sky/<prefix>_<shot>.png (default prefix clouds_dev).
## Extra k=v args override shader parameters (floats) for tuning runs.

const SIZE := Vector2i(960, 540)
const FOV := 60.0

var _vp: SubViewport
var _cam: Camera3D
var _light: DirectionalLight3D
var _mat: ShaderMaterial


func _dir(yaw_deg: float, elev_deg: float) -> Vector3:
	var y := deg_to_rad(yaw_deg)
	var e := deg_to_rad(elev_deg)
	return Vector3(sin(y) * cos(e), sin(e), cos(y) * cos(e))


## blue_noise_64.tres says "format": "L8", which Godot does not know (it wants
## "Lum8"), so it loads as an empty texture. Rebuild it from the same bytes.
func _blue_noise() -> Texture2D:
	var tex = load("res://world/sky/blue_noise_64.tres")
	if tex is Texture2D and tex.get_width() == 64:
		return tex
	var text := FileAccess.get_file_as_string("res://world/sky/blue_noise_64.tres")
	var a := text.find("PackedByteArray(") + 16
	var b := text.find(")", a)
	var bytes := PackedByteArray()
	for v in text.substr(a, b - a).split(","):
		bytes.append(int(v))
	var img := Image.create_from_data(64, 64, false, Image.FORMAT_L8, bytes)
	print("blue noise rebuilt from bytes (tres is broken)")
	return ImageTexture.create_from_image(img)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var prefix := "clouds_dev"
	var only: PackedStringArray = []
	var overrides := {}
	for a in args:
		if a.begins_with("only="):
			only = a.substr(5).split(",")
		elif "=" in a:
			var kv := a.split("=")
			overrides[kv[0]] = float(kv[1])
		else:
			prefix = a

	DisplayServer.window_set_size(Vector2i(320, 180))
	DisplayServer.window_set_position(Vector2i(20, 20))

	_mat = ShaderMaterial.new()
	_mat.shader = load("res://world/sky/dev/sky_dev_clouds.gdshader")
	_mat.set_shader_parameter("cloud_shape_noise", load("res://world/sky/noise/cloud_shape_128.png"))
	_mat.set_shader_parameter("cloud_detail_noise", load("res://world/sky/noise/cloud_detail_32.png"))
	_mat.set_shader_parameter("cloud_weather_map", load("res://world/sky/cloud_weather_noise.tres"))
	_mat.set_shader_parameter("cloud_blue_noise", _blue_noise())
	# Mode 1 body / erosion billows (missing here before round 14: flat terraces).
	_mat.set_shader_parameter("cloud_billow_noise", load("res://world/sky/cloud_billow_noise.tres"))
	# Shader defaults are not the sky .tres values: match quarry_day_sky.tres.
	_mat.set_shader_parameter("cloud_thickness_km", 3.2)
	_mat.set_shader_parameter("cloud_pixel_angle", deg_to_rad(FOV) / (SIZE.y * 0.5))
	for k in overrides:
		_mat.set_shader_parameter(k, overrides[k])

	var sky := Sky.new()
	sky.sky_material = _mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.04
	var world := World3D.new()
	world.environment = env

	_vp = SubViewport.new()
	_vp.size = SIZE
	_vp.own_world_3d = true
	_vp.world_3d = world
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)
	_cam = Camera3D.new()
	_cam.fov = FOV
	_cam.position = Vector3(0, 2, 0)
	_vp.add_child(_cam)
	_cam.current = true
	_light = DirectionalLight3D.new()
	_vp.add_child(_light)

	_run(prefix, only)


func _set_preset(p: String) -> Vector3:
	var to_sun: Vector3
	if p == "day":
		to_sun = Vector3(-0.695772, 0.615662, 0.369949).normalized()
		_light.light_color = Color(1, 0.93, 0.8)
		_light.light_energy = 2.3
		_mat.set_shader_parameter("sky_exposure", 5.0)
		_mat.set_shader_parameter("light_color_amount", 0.3)
		_mat.set_shader_parameter("ozone_strength", 1.0)
		_mat.set_shader_parameter("atmosphere_density", 1.0)
	else:
		to_sun = _dir(-115.51, 3.0 if p == "sun3" else 11.59)
		_light.light_color = Color(1, 0.86, 0.72)
		_light.light_energy = 4.0
		_mat.set_shader_parameter("sky_exposure", 7.0)
		_mat.set_shader_parameter("light_color_amount", 0.6)
		_mat.set_shader_parameter("ozone_strength", 2.0)
		_mat.set_shader_parameter("atmosphere_density", 1.3)
	_mat.set_shader_parameter("ground_albedo", Color(0.36, 0.4, 0.3))
	_mat.set_shader_parameter("camera_altitude_m", 300.0)
	_light.transform = Transform3D.IDENTITY.looking_at(-to_sun, Vector3.UP)
	return to_sun


func _aim(sun_yaw: float, rel_yaw: float, pitch: float) -> void:
	var f := _dir(sun_yaw + rel_yaw, pitch)
	_cam.transform = Transform3D(Basis.IDENTITY, _cam.position).looking_at(_cam.position + f, Vector3.UP)


func _run(prefix: String, only: PackedStringArray) -> void:
	# shot name, preset, yaw from sun azimuth, pitch
	var shots := [
		["day_a", "day", 180.0, 65.0],
		["day_b", "day", 60.0, 25.0],
		["day_c", "day", 90.0, 4.0],
		["dusk_a", "dusk", 180.0, 65.0],
		["dusk_b", "dusk", 60.0, 25.0],
		["dusk_c", "dusk", 30.0, 4.0],
		["dusk_b_sun3", "sun3", 60.0, 25.0],
		["dusk_c_sun3", "sun3", 30.0, 4.0],
	]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://reports/sky"))
	for s in shots:
		if not only.is_empty() and not (s[0] in only):
			continue
		var to_sun := _set_preset(s[1])
		var sun_yaw := rad_to_deg(atan2(to_sun.x, to_sun.z))
		_aim(sun_yaw, s[2], s[3])
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := _vp.get_texture().get_image()
		var path := "res://reports/sky/%s_%s.png" % [prefix, s[0]]
		img.save_png(path)
		print("saved ", path)
	quit()
