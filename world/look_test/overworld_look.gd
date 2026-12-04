extends Node3D

## Look bench for overworld kit pieces: visuals only. A 60 m slab under the
## overworld's sun and camera angle, with the pieces under test as children of
## Pieces (place them in the editor). Run the scene to fly the four views with
## keys 1-4, or set OVERWORLD_STILLS=<folder> to save one PNG per view and quit
## (needs a rendering driver: the patched Godot in Forward+, not headless).

const PITCH := deg_to_rad(60.0)
## Name, and the camera's distance from the point it looks at. The overworld
## camera runs 40-160 m at 60 degrees; tactical is straight down.
const VIEWS := [["near_40m", 40.0], ["default_80m", 80.0], ["far_160m", 160.0], ["tactical", 0.0]]

## A folder of piece scenes to load under Pieces at their own origin (a slice
## built as one glTF, like assets/level/overworld_kit/city_slice).
@export_dir var pieces_dir := ""
## Metres the straight-down view covers top to bottom.
@export var tactical_size := 64.0

var _camera: Camera3D
var _stills_dir := ""
var _view := 1
var _frames := 0


func _ready() -> void:
	var world := WorldEnvironment.new()
	world.environment = _environment()
	add_child(world)
	var sun := DirectionalLight3D.new()
	# The overworld's sun (tools/blockout/morrow_overworld.py).
	sun.transform = Transform3D(Basis(Vector3(0.766044, 0.0, 0.642788), Vector3(0.492404, 0.642788, -0.586824),
			Vector3(-0.413176, 0.766044, 0.492404)), Vector3.ZERO)
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 300.0
	add_child(sun)
	if pieces_dir != "":
		for file in DirAccess.get_files_at(pieces_dir):
			if file.ends_with(".tscn"):
				$Pieces.add_child((load(pieces_dir.path_join(file)) as PackedScene).instantiate())
	_camera = Camera3D.new()
	_camera.fov = 40.0
	_camera.far = 600.0
	add_child(_camera)
	_show(_view)
	_stills_dir = OS.get_environment("OVERWORLD_STILLS")
	if _stills_dir != "":
		_view = 0
		_show(0)


## The overworld's air (tools/blockout/morrow_overworld.py), with a clearer
## sky fill so shadowed faces keep their colour.
func _environment() -> Environment:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.32, 0.46, 0.66)
	sky_material.sky_horizon_color = Color(0.70, 0.74, 0.76)
	sky_material.ground_horizon_color = Color(0.62, 0.62, 0.58)
	sky_material.ground_bottom_color = Color(0.30, 0.27, 0.22)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.84, 0.95)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.ssao_enabled = true
	env.ssao_radius = 2.5
	env.ssao_intensity = 2.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 350.0
	env.fog_depth_end = 1400.0
	env.fog_light_color = Color(0.62, 0.68, 0.72)
	return env


func _show(index: int) -> void:
	var distance: float = VIEWS[index][1]
	if distance <= 0.0:
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		_camera.size = tactical_size
		_camera.position = Vector3(0.0, 200.0, 0.0)
		_camera.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
		return
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.position = Vector3(0.0, sin(PITCH), cos(PITCH)) * distance
	_camera.look_at(Vector3.ZERO)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_4:
		_view = event.keycode - KEY_1
		_show(_view)


func _process(_delta: float) -> void:
	if _stills_dir == "":
		return
	# A few frames per view, so shadows and fog have settled before the grab.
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
