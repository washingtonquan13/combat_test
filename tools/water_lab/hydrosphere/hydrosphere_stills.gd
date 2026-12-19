extends Node
## LAB ONLY: renders the Hydrosphere recreation (hydrosphere.gd) through a SubViewport.
## Stills at key lifecycle moments from the game and close cameras, then one full cycle
## as numbered frames (every 2nd frame at 60 fps = 30 fps) from the game camera:
##   godot.console.exe --path . --position 1960,40 --resolution 320x180 --fixed-fps 60 \
##       res://tools/water_lab/hydrosphere/hydrosphere_stills.tscn -- <stills_dir> [<frames_dir>]

const VIEWS := {
	"game": [20.0, 45.0, 15.0, Vector3(-1.0, 1.0, 0.0)],
	"close": [32.0, 14.0, 7.0, Vector3(0.0, 1.0, 0.0)],
}
const MOMENTS := [0.25, 0.6, 1.2, 1.6, 1.85, 3.0, 4.75, 5.4]
const STEP := 1.0 / 60.0

var _viewport: SubViewport
var _camera: Camera3D
var _orb: Node3D
var _out: String
var _frames_out := ""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_out = args[0] if args.size() > 0 else "res://reports/water_orbs/hydrosphere"
	if args.size() > 1:
		_frames_out = args[1]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_build()
	await _frames(4)
	# Warm-up: one whole cycle off the record so every shader is compiled.
	_look("game")
	_orb.call("restart_cycle")
	await _until(6.5)
	await _frames(30)
	_orb.call("restart_cycle")
	for t: float in MOMENTS:
		await _until(t)
		for view: String in VIEWS:
			await _shoot("still_%.2f_%s" % [t, view], view)
	if _frames_out != "":
		DirAccess.make_dir_recursive_absolute(_frames_out)
		await _until(6.5)
		await _frames(30)
		_look("game")
		_orb.call("restart_cycle")
		var i := 0
		var n := 0
		while _orb.get("clock") < 6.5:
			_orb.call("advance", STEP)
			await RenderingServer.frame_post_draw
			if i % 2 == 0:
				_viewport.get_texture().get_image().save_png("%s/f_%04d.png" % [_frames_out, n])
				n += 1
			i += 1
		print("HYDRO STILLS: %d video frames" % n)
	print("HYDRO STILLS: done")
	get_tree().quit()


## Frames run (1/60 s each under --fixed-fps) until the orb's clock reaches t.
func _until(t: float) -> void:
	while float(_orb.get("clock")) + 0.5 * STEP < t:
		_orb.call("advance", STEP)
		await get_tree().process_frame


func _frames(n: int) -> void:
	for i in n:
		_orb.call("advance", STEP)
		await get_tree().process_frame


## Time stopped, the camera moved, the trail re-faced to it, a still saved, time going again.
func _shoot(name: String, view: String) -> void:
	Engine.time_scale = 0.0
	_look(view)
	_orb.call("advance", 0.0)
	for i in 3:
		await RenderingServer.frame_post_draw
	_viewport.get_texture().get_image().save_png("%s/%s.png" % [_out, name])
	print("HYDRO STILLS: ", name)
	_look("game")
	_orb.call("advance", 0.0)
	Engine.time_scale = 1.0


func _look(view: String) -> void:
	var v: Array = VIEWS[view]
	var target: Vector3 = v[3]
	var yaw := deg_to_rad(v[0])
	var pitch := deg_to_rad(v[1])
	_camera.position = target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * v[2]
	_camera.look_at(target, Vector3.UP)


func _build() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(1280, 720)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_3d = Viewport.MSAA_2X
	add_child(_viewport)
	preload("res://tools/render_preview.gd").attach(_viewport)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.55, 0.7)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.75)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = 4
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	var world := WorldEnvironment.new()
	world.environment = env
	_viewport.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.light_energy = 1.1
	_viewport.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.27, 0.22)
	gm.roughness = 0.95
	ground.material_override = gm
	_viewport.add_child(ground)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	_viewport.add_child(_camera)
	_camera.current = true
	_orb = (load("res://tools/water_lab/hydrosphere/hydrosphere.gd") as GDScript).new()
	_orb.set("playing", false)
	_orb.set("loop", false)
	_viewport.add_child(_orb)
