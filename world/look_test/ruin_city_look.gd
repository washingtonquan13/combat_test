extends Node3D

## Look bench for the ruined-city overworld map (docs/systems/overworld_kit.md):
## visuals only. Loads every piece scene in pieces_dir at its own origin under
## the map's light and air. Keys 1-8 fly the views; OVERWORLD_STILLS=<folder>
## saves one PNG per view and quits (needs the patched Godot in Forward+).

const PITCH := deg_to_rad(60.0)
## Name, look-at point, camera distance, pitch in degrees (0 = straight down, orthographic).
const VIEWS := [
	["overview", Vector3(0, 0, 60), 1150.0, 42.0],
	["top", Vector3(0, 0, 0), 1250.0, 0.0],
	["plaza_80m", Vector3(0, 8, -40), 80.0, 60.0],
	["plaza_160m", Vector3(0, 8, -40), 160.0, 60.0],
	["town_120m", Vector3(-430, -5, 50), 120.0, 60.0],
	["bleed_160m", Vector3(380, 0, -300), 160.0, 60.0],
	["gap_120m", Vector3(-190, 15, -90), 120.0, 60.0],
	["river_160m", Vector3(60, -4, 215), 160.0, 60.0],
]

@export_dir var pieces_dir := ""

var _camera: Camera3D
var _stills_dir := ""
var _view := 0
var _frames := 0


func _ready() -> void:
	var world := WorldEnvironment.new()
	world.environment = _environment()
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-38.0), deg_to_rad(-52.0), 0.0)
	sun.light_color = Color(1.0, 0.86, 0.70)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 700.0
	add_child(sun)
	_lamp(Vector3(430, 14, -330), Color(1.0, 0.16, 0.55), 14.0, 190.0)
	_lamp(Vector3(-430, 12, 50), Color(1.0, 0.66, 0.32), 5.0, 90.0)
	for file in DirAccess.get_files_at(pieces_dir):
		if file.ends_with(".tscn"):
			$Pieces.add_child((load(pieces_dir.path_join(file)) as PackedScene).instantiate())
	_camera = Camera3D.new()
	_camera.fov = 40.0
	_camera.far = 4000.0
	add_child(_camera)
	_stills_dir = OS.get_environment("OVERWORLD_STILLS")
	_show(0)


func _lamp(at: Vector3, color: Color, energy: float, reach: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.light_color = color
	lamp.light_energy = energy
	lamp.omni_range = reach
	lamp.omni_attenuation = 1.4
	add_child(lamp)


## A dusk the colour of old ash: warm low sun, cold violet shade, air thick
## enough that distance flattens the city into bands.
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
	env.fog_depth_begin = 120.0
	env.fog_depth_end = 2600.0
	env.fog_light_color = Color(0.33, 0.29, 0.36)
	env.fog_density = 0.35
	return env


func _show(index: int) -> void:
	var at: Vector3 = VIEWS[index][1]
	var distance: float = VIEWS[index][2]
	var pitch := deg_to_rad(float(VIEWS[index][3]))
	if pitch <= 0.0:
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		_camera.size = distance
		_camera.position = at + Vector3(0.0, 600.0, 0.0)
		_camera.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
		return
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.position = at + Vector3(0.0, sin(pitch), cos(pitch)) * distance
	_camera.look_at(at)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode < KEY_1 + VIEWS.size():
		_view = event.keycode - KEY_1
		_show(_view)


func _process(_delta: float) -> void:
	if _stills_dir == "":
		return
	_frames += 1
	if _frames < 20:
		return
	_frames = 0
	get_viewport().get_texture().get_image().save_png(_stills_dir.path_join("%s.png" % VIEWS[_view][0]))
	_view += 1
	if _view >= VIEWS.size():
		get_tree().quit()
		return
	_show(_view)
