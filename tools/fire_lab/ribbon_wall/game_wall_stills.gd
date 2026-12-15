extends Node3D
## LAB ONLY: casts Wall of Fire the game's way (SurfaceManager.spawn_wall
## with data/abilities/wall_of_fire.tres, burning ground and all) on a
## stage with real collision, and saves stills of each case:
##   godot.console.exe --path . --position 1960,40 --resolution 1280x720 \
##       res://tools/fire_lab/ribbon_wall/game_wall_stills.tscn -- <out_dir> [--time]
## --time only measures GPU frame time of a 12 m wall at the game view,
## the ribbon wall and then the old volume wall (fire_wall.tscn).

const ABILITY := "res://data/abilities/wall_of_fire.tres"
const OLD_WALL := "res://systems/surface_system/fire_wall.tscn"
## name -> [yaw deg, pitch deg, distance m, look-at height m], as the lab.
const VIEWS := {
	"game": [20.0, 45.0, 15.0, 1.2], "low": [-25.0, 30.0, 8.5, 1.6],
	"end": [84.0, 32.0, 12.0, 1.4], "side": [0.0, 12.0, 11.0, 1.6],
}

var _camera: Camera3D
var _caster: Node3D
var _props: Array[Node] = []
var _out: String


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_out = args[0] if args.size() > 0 else "res://reports/fire_ribbon_wall/g1"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_stage()
	await _physics()
	var surface: Surface = load(ABILITY).effects[0].surface
	if args.has("--time"):
		await get_tree().create_timer(1.0).timeout
		var old: Surface = surface.duplicate()
		old.ambient_scene = load(OLD_WALL)
		for arg in args:
			if arg.begins_with("--size="):
				var wh := arg.trim_prefix("--size=").split("x")
				get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		await get_tree().create_timer(0.5).timeout
		var size := get_viewport().get_texture().get_size()
		# The ribbon wall twice: its lights as they are, then unshadowed, to
		# see what the shadows cost.
		for run: Array in [["ribbons", surface, true], ["ribbons_no_shadows", surface, false], ["volume", old, true]]:
			var patch := SurfaceManager.spawn_wall(run[1], Vector3(-6, 0, 0), Vector3(6, 0, 0), _caster)
			if not run[2]:
				for light in patch.visual.find_children("", "OmniLight3D", true, false):
					light.shadow_enabled = false
			await _time_gpu(run[0], patch.visual, size)
			await _clear()
		get_tree().quit()
		return

	# Straight 12 m: catching, burning from several sides, part receded,
	# dissipating.
	var patch := SurfaceManager.spawn_wall(surface, Vector3(-6, 0, 0), Vector3(6, 0, 0), _caster)
	_look("game", Vector3.ZERO)
	await _shoot("catch", 0.2)
	await _shoot("full_game", 2.5)
	for view: String in ["low", "end", "side"]:
		_look(view, Vector3.ZERO)
		await _shoot("full_" + view, 0.4)
	_look("game", Vector3.ZERO)
	var east: Array[CloudCell] = []
	for cell: CloudCell in patch.cells:
		if cell.centre().x > 2.0:
			east.append(cell)
	SurfaceManager.expire_cloud_cells(SurfaceManager._clouds_for(null), patch, east)
	await _shoot("receding", 0.5)
	await _shoot("receded", 1.5)
	SurfaceManager.expire_cloud_cells(SurfaceManager._clouds_for(null), patch, patch.cells.duplicate())
	await _shoot("dissipating", 0.5)
	await _shoot("dissipated", 2.5)
	await _clear()

	# Diagonal.
	SurfaceManager.spawn_wall(surface, Vector3(-4.2, 0, -4.2), Vector3(4.2, 0, 4.2), _caster)
	_look("game", Vector3.ZERO)
	await _shoot("diagonal", 2.0)
	await _clear()

	# Cut in two by a level wall across it.
	_box(Vector3(2.5, 1.5, 0), Vector3(0.6, 3.0, 4.0))
	await _physics()
	SurfaceManager.spawn_wall(surface, Vector3(-6, 0, 0), Vector3(6, 0, 0), _caster)
	_look("game", Vector3.ZERO)
	await _shoot("cut_game", 2.0)
	_look("low", Vector3.ZERO)
	await _shoot("cut_low", 0.4)
	await _clear()

	# Up a stair: three steps, the wall cast from its foot to its top.
	for i in 3:
		_box(Vector3(1.0 + i * 2.0, (i + 1) * 0.25, 0), Vector3(2.0, (i + 1) * 0.5, 4.0))
	await _physics()
	SurfaceManager.spawn_wall(surface, Vector3(-6, 0, 0), Vector3(6, 1.5, 0), _caster)
	_look("side", Vector3(0, 0.75, 0))
	await _shoot("stairs_side", 2.0)
	_look("game", Vector3(0, 0.75, 0))
	await _shoot("stairs_game", 0.4)
	await _clear()

	# In the air, 3 m up.
	SurfaceManager.spawn_wall(surface, Vector3(-6, 3, 0), Vector3(6, 3, 0), _caster)
	_look("low", Vector3(0, 2.0, 0))
	await _shoot("air", 2.0)
	await _clear()
	print("STILLS RESULT: done")
	get_tree().quit()


func _shoot(name: String, wait: float) -> void:
	await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out, name])


## Every wall and burning ground gone, and the props with them.
func _clear() -> void:
	SurfaceManager.expire_all_clouds(null)
	SurfaceManager.expire_all_ground(null)
	for prop in _props:
		prop.queue_free()
	_props.clear()
	await get_tree().create_timer(3.0).timeout


func _physics() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame


## GPU time per frame at the game view with the wall shown and hidden,
## eight times each in turn (the card's clocks drift), medians of the means.
func _time_gpu(label: String, wall: Node3D, size: Vector2i) -> void:
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	_look("game", Vector3.ZERO)
	await get_tree().create_timer(2.0).timeout
	var shown: Array[float] = []
	var hidden: Array[float] = []
	for i in 16:
		wall.visible = i % 2 == 0
		for f in 20:
			await RenderingServer.frame_post_draw
		var sum := 0.0
		for f in 90:
			await RenderingServer.frame_post_draw
			sum += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		(shown if wall.visible else hidden).append(sum / 90.0)
	wall.visible = true
	shown.sort()
	hidden.sort()
	var with_wall := (shown[3] + shown[4]) * 0.5
	var without := (hidden[3] + hidden[4]) * 0.5
	print("STILLS GPU ms %s %dx%d: with %.3f, without %.3f, wall %.3f" % [label, size.x, size.y, with_wall, without, with_wall - without])


func _look(view: String, at: Vector3) -> void:
	var v: Array = VIEWS[view]
	var target := at + Vector3(0, v[3], 0)
	var yaw := deg_to_rad(v[0])
	var pitch := deg_to_rad(v[1])
	_camera.position = target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * v[2]
	_camera.look_at(target, Vector3.UP)


func _box(centre: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = size
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.42, 0.4, 0.38)
	cube.material = stone
	mesh.mesh = cube
	body.add_child(mesh)
	body.position = centre
	add_child(body)
	_props.append(body)


## The lab's night stage, with a floor the fill and the burning ground find.
func _stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.035, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.12, 0.14, 0.22)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = 4
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.1
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.light_energy = 0.12
	sun.light_color = Color(0.6, 0.7, 1.0)
	sun.shadow_enabled = true
	add_child(sun)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	shape.position = Vector3(0, -0.5, 0)
	floor_body.add_child(shape)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	var dirt := StandardMaterial3D.new()
	dirt.albedo_color = Color(0.3, 0.27, 0.22)
	dirt.roughness = 0.95
	plane.material = dirt
	ground.mesh = plane
	floor_body.add_child(ground)
	add_child(floor_body)
	# People 1.8 m tall either side, to judge size and the light on them.
	for spot: Vector3 in [Vector3(-1.5, 0.9, 2.2), Vector3(2.0, 0.9, -2.5)]:
		var body := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.28
		capsule.height = 1.8
		body.mesh = capsule
		body.position = spot
		add_child(body)
	_caster = Node3D.new()
	_caster.position = Vector3(0, 0, 8)
	add_child(_caster)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	add_child(_camera)
