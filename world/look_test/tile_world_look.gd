extends Node3D

## Look bench for the tile-built overworld (docs/systems/overworld_kit.md):
## visuals only. Loads every piece scene in pieces_dir at its own origin under
## the map's light and air, and flies the views the generator wrote beside
## them (views.json). Number keys pick a view; OVERWORLD_STILLS=<folder>
## saves one PNG per view and quits (needs the patched Godot in Forward+).
## OVERWORLD_AT="x,y,z" flies only that spot, from 80 m and 160 m, and
## OVERWORLD_COST=1 prints what a frame costs at each view instead of saving.

@export_dir var pieces_dir := ""

## Each: name, look-at x y z, camera distance, pitch in degrees (0 = straight down, orthographic).
var _views: Array = []
var _camera: Camera3D
var _sun: DirectionalLight3D
var _air: Environment
var _stills_dir := ""
var _view := 0
var _frames := 0
var _cost := false
var _spent := 0.0
var _gpu := 0.0


func _ready() -> void:
	var world := WorldEnvironment.new()
	_air = _environment()
	world.environment = _air
	add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.rotation = Vector3(deg_to_rad(-38.0), deg_to_rad(-52.0), 0.0)
	_sun.light_color = Color(1.0, 0.86, 0.70)
	_sun.light_energy = 1.35
	_sun.shadow_enabled = true
	_sun.shadow_blur = 1.5
	_sun.directional_shadow_blend_splits = true
	add_child(_sun)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(pieces_dir.path_join("views.json")))
	_views = data["views"]
	for lamp: Array in data["lamps"]:
		var light := OmniLight3D.new()
		light.position = Vector3(lamp[0], lamp[1], lamp[2])
		light.light_color = Color(lamp[3], lamp[4], lamp[5])
		light.light_energy = lamp[6]
		light.omni_range = lamp[7]
		light.omni_attenuation = 1.4
		add_child(light)
	for file in DirAccess.get_files_at(pieces_dir):
		if file.ends_with(".tscn") or file.ends_with(".scn"):
			$Pieces.add_child((load(pieces_dir.path_join(file)) as PackedScene).instantiate())
	# OVERWORLD_HIDE=_near,_mid hides every tree layer whose name ends so,
	# to see what each tier costs.
	var hide := OS.get_environment("OVERWORLD_HIDE")
	if hide != "":
		for node in $Pieces.find_children("*", "MultiMeshInstance3D", true, false):
			for tail in hide.split(","):
				if node.name.ends_with(tail):
					node.visible = false
	var at := OS.get_environment("OVERWORLD_AT")
	var spot := at.split_floats(",") if at != "" else PackedFloat64Array()
	if spot.size() == 3:
		_views = [["at_80m", spot[0], spot[1], spot[2], 80.0, 60.0], ["at_160m", spot[0], spot[1], spot[2], 160.0, 60.0]]
	_cost = OS.get_environment("OVERWORLD_COST") != ""
	if _cost:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_camera = Camera3D.new()
	_camera.fov = 40.0
	_camera.far = 12000.0
	add_child(_camera)
	_stills_dir = OS.get_environment("OVERWORLD_STILLS")
	_show(0)


## A dusk the colour of old ash: warm low sun, cold violet shade, air thick
## enough that distance flattens the land into bands.
func _environment() -> Environment:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.20, 0.21, 0.33)
	sky_material.sky_horizon_color = Color(0.62, 0.42, 0.40)
	sky_material.ground_horizon_color = Color(0.36, 0.30, 0.36)
	sky_material.ground_bottom_color = Color(0.20, 0.17, 0.18)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.50, 0.52, 0.74)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.ssao_enabled = true
	env.ssao_radius = 4.0
	env.ssao_intensity = 2.0
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 200.0
	env.fog_depth_end = 7000.0
	env.fog_light_color = Color(0.33, 0.29, 0.36)
	env.fog_density = 0.6
	return env


func _show(index: int) -> void:
	var view: Array = _views[index]
	var at := Vector3(view[1], view[2], view[3])
	var distance: float = view[4]
	var pitch := deg_to_rad(float(view[5]))
	_sun.directional_shadow_max_distance = clampf(distance * 2.2, 250.0, 4000.0)
	# Close views get their own haze, so the far edge of the frame falls back.
	var near := distance < 500.0
	_air.fog_depth_begin = distance * 0.85 if near else 200.0
	_air.fog_depth_end = distance * 3.2 if near else 7000.0
	_air.fog_density = 0.85 if near else 0.6
	_sun.shadow_enabled = pitch > 0.0
	if pitch <= 0.0:
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		_camera.size = distance
		_camera.position = at + Vector3(0.0, 1500.0, 0.0)
		_camera.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
		return
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.position = at + Vector3(0.0, sin(pitch), cos(pitch)) * distance
	_camera.look_at(at)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode < KEY_1 + mini(_views.size(), 9):
		_view = event.keycode - KEY_1
		_show(_view)


func _process(_delta: float) -> void:
	if _stills_dir == "" and not _cost:
		return
	_frames += 1
	if _cost:
		if _frames > 120:
			var port := get_viewport().get_viewport_rid()
			_gpu += RenderingServer.viewport_get_measured_render_time_gpu(port)
			_spent += RenderingServer.viewport_get_measured_render_time_cpu(port) + RenderingServer.viewport_get_measured_render_time_gpu(port) + RenderingServer.get_frame_setup_time_cpu()
		if _frames < 520:
			return
		print("COST %s %.2f ms  gpu %.2f  tris %d  draws %d" % [_views[_view][0], _spent / 400.0, _gpu / 400.0, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
		_spent = 0.0
		_gpu = 0.0
	elif _frames < 20:
		return
	else:
		get_viewport().get_texture().get_image().save_png(_stills_dir.path_join("%s.png" % _views[_view][0]))
	_frames = 0
	_view += 1
	if _view >= _views.size():
		get_tree().quit()
		return
	_show(_view)
