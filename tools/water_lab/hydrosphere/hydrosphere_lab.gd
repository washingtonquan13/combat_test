extends Node3D
## LAB ONLY: the PoE2 Hydrosphere water orb recreation (hydrosphere.gd) looping on a plain
## ground plane in daylight.  Keys: C = game / close camera, Space = pause, R = restart cycle.

const VIEWS := {
	"game": [20.0, 45.0, 15.0, Vector3(-1.0, 1.0, 0.0)],
	"close": [32.0, 14.0, 7.0, Vector3(0.0, 1.0, 0.0)],
}

var _orb: Node3D
var _camera: Camera3D
var _label: Label
var _view := "game"


func _ready() -> void:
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
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.light_energy = 1.1
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.27, 0.22)
	gm.roughness = 0.95
	ground.material_override = gm
	add_child(ground)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	add_child(_camera)
	_camera.current = true
	_orb = (load("res://tools/water_lab/hydrosphere/hydrosphere.gd") as GDScript).new()
	_orb.name = "Hydrosphere"
	add_child(_orb)
	var ui := CanvasLayer.new()
	add_child(ui)
	_label = Label.new()
	_label.position = Vector2(12, 8)
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 4)
	ui.add_child(_label)
	_look()


func _process(_delta: float) -> void:
	_label.text = "Hydrosphere (PoE2 method)   t = %.2f s   [%s camera]\nC camera   Space pause   R restart" % [
		_orb.get("clock"), _view]


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_C:
			_view = "close" if _view == "game" else "game"
			_look()
		KEY_SPACE:
			var p: bool = not _orb.get("playing")
			_orb.set("playing", p)
			get_tree().paused = false
			Engine.time_scale = 1.0 if p else 0.0
		KEY_R:
			_orb.call("restart_cycle")


func _look() -> void:
	var v: Array = VIEWS[_view]
	var target: Vector3 = v[3]
	var yaw := deg_to_rad(v[0])
	var pitch := deg_to_rad(v[1])
	_camera.position = target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * v[2]
	_camera.look_at(target, Vector3.UP)
