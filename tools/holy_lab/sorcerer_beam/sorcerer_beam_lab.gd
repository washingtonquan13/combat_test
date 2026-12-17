extends Node3D
## LAB ONLY: the Twilight Order Sorcerer holy fire beam (PoE2 Act 4) cast in
## a loop: SorcererBeam.play(hand, target) runs charge -> beam -> stop (see
## sorcerer_beam.gd for the .ao timeline), then a gap.
## Keys: 1 game camera, 2 close camera (caster), 3 close camera (target), Space pause.

const SirenPost := preload("res://tools/water_lab/siren_orb/siren_post.gd")
const Beam := preload("res://tools/holy_lab/sorcerer_beam/sorcerer_beam.gd")
## NOT IN SOURCE: one cast = charge + channel stand-ins + tail; gap is ours.
const GAP := 1.5
const CYCLE_LEN := Beam.CHARGE + Beam.BEAM + GAP
const CYCLE := [
	[0.0, "play"],
]
## NOT IN SOURCE: caster hand ~1.3 m up at the origin, target ~10 m ahead
## (-Z) at the same height.
const HAND := Vector3(0.0, 1.3, 0.0)
const TARGET := Vector3(0.0, 1.3, -10.0)
## name -> [yaw deg, pitch deg, distance m, look-at]. OURS (NOT IN SOURCE).
const VIEWS := {
	"game": [70.0, 45.0, 17.0, Vector3(0.0, 1.0, -5.0)],
	"close": [55.0, 15.0, 6.0, Vector3(0.0, 1.3, -1.5)],
	"hit": [35.0, 15.0, 6.0, Vector3(0.0, 1.3, -10.0)],
}

var beam: Node3D
var camera: Camera3D
var _t := 0.0
var _next := 0
var _view := "game"


func _ready() -> void:
	build_world(self)
	beam = Beam.new()
	add_child(beam)
	camera = make_camera(self)
	look(camera, _view)


func _process(delta: float) -> void:
	_t += delta
	while _next < CYCLE.size() and _t >= CYCLE[_next][0]:
		run_action(beam, CYCLE[_next][1])
		_next += 1
	if _t >= CYCLE_LEN:
		_t -= CYCLE_LEN
		_next = 0
	look(camera, _view)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.physical_keycode:
		KEY_1:
			_view = "game"
		KEY_2:
			_view = "close"
		KEY_3:
			_view = "hit"
		KEY_SPACE:
			get_tree().paused = not get_tree().paused


## `casts` back-to-back cycles as one list of [absolute time s, action].
static func timeline(casts: int) -> Array:
	var out := []
	for c in casts:
		for ev: Array in CYCLE:
			out.append([c * CYCLE_LEN + float(ev[0]), ev[1]])
	return out


static func run_action(b: Node3D, action: String) -> void:
	match action:
		"play":
			b.play(HAND, TARGET)
		"stop":
			b.stop()


static func look(cam: Camera3D, view: String) -> void:
	var v: Array = VIEWS[view]
	var target: Vector3 = v[3]
	var yaw := deg_to_rad(v[0])
	var pitch := deg_to_rad(v[1])
	cam.position = target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * v[2]
	cam.look_at(target, Vector3.UP)


static func make_camera(root: Node) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 50.0                # OURS (NOT IN SOURCE)
	cam.near = 0.1
	cam.far = 100.0
	root.add_child(cam)
	cam.current = true
	SirenPost.attach(root, cam)   # shim/blur layers -> offset post pass (siren precedent)
	return cam


## Plain lit stage: dark background, ambient, one key light, a 60 x 60 m
## noise ground, caster and target markers. All OURS (NOT IN SOURCE).
static func build_world(root: Node) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.022, 0.028)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.47, 0.55)
	env.ambient_light_energy = 0.25
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	env.glow_enabled = false
	var world := WorldEnvironment.new()
	world.environment = env
	root.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 0.6
	sun.rotation_degrees = Vector3(-55.0, 30.0, 0.0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.02
	noise.fractal_octaves = 4
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.08, 0.075, 0.07))
	ramp.set_color(1, Color(0.2, 0.19, 0.17))
	var albedo := NoiseTexture2D.new()
	albedo.width = 512
	albedo.height = 512
	albedo.seamless = true
	albedo.noise = noise
	albedo.color_ramp = ramp
	var gm := StandardMaterial3D.new()
	gm.albedo_texture = albedo
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3(0.2, 0.2, 0.2)
	gm.roughness = 0.9
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = gm
	root.add_child(ground)
	SirenPost.add_occluder(ground)
	# Caster and target markers (capsules), hand at HAND.
	for spec in [[Vector3(HAND.x, 0.9, HAND.z), Color(0.25, 0.3, 0.45)],
			[Vector3(TARGET.x, 0.9, TARGET.z), Color(0.45, 0.25, 0.22)]]:
		var cap := CapsuleMesh.new()
		cap.radius = 0.3
		cap.height = 1.8
		var mm := StandardMaterial3D.new()
		mm.albedo_color = spec[1]
		var mi := MeshInstance3D.new()
		mi.mesh = cap
		mi.material_override = mm
		mi.position = spec[0]
		root.add_child(mi)
