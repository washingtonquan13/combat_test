extends Node3D
## LAB ONLY: the holy projectile firing on a loop. Caster at the origin,
## target 10 m along +X. Open caster_proj_lab.tscn in the editor.
## Static helpers are shared with caster_proj_stills.gd / caster_proj_video.gd.

const SirenPost := preload("res://tools/water_lab/siren_orb/siren_post.gd")
const ProjFX := preload("res://tools/holy_lab/caster_proj/caster_proj.gd")
## NOT IN SOURCE: lab layout. Projectile bone height ~1.2 m.
const ORIGIN := Vector3(0, 1.2, 0)
const TARGET := Vector3(10, 1.0, 0)
const CYCLE_LEN := 2.5   # s between casts

var _fx: Node3D
var _t := 0.0


func _ready() -> void:
	build_world(self)
	var cam := make_camera(self)
	cam.current = true
	_fx = ProjFX.new()
	add_child(_fx)
	_fx.fire(ORIGIN, TARGET)


func _process(delta: float) -> void:
	_t += delta
	if _t >= CYCLE_LEN:
		_t -= CYCLE_LEN
		_fx.fire(ORIGIN, TARGET)


static func build_world(root: Node) -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.055, 0.07)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.35, 0.37, 0.42)
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 0.8
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.22, 0.21, 0.2)
	ground.material_override = gm
	root.add_child(ground)
	SirenPost.add_occluder(ground)
	for spec in [[Vector3(0, 0.9, 0), Color(0.3, 0.35, 0.6)], [TARGET - Vector3(0, 0.1, 0), Color(0.6, 0.3, 0.25)]]:
		var m := MeshInstance3D.new()
		var c := CapsuleMesh.new()
		c.radius = 0.3
		c.height = 1.8
		m.mesh = c
		var mm := StandardMaterial3D.new()
		mm.albedo_color = spec[1]
		m.material_override = mm
		m.position = Vector3(spec[0].x, 0.9, spec[0].z)
		root.add_child(m)


static func make_camera(root: Node) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 50.0
	root.add_child(cam)
	cam.look_at_from_position(Vector3(5, 4.5, 9), Vector3(5, 1.0, 0))
	SirenPost.attach(root, cam)
	return cam
