extends Node3D
## LAB ONLY: the Siren water orb (PoE2 water_dump_01) playing the boss's
## real cast (tracking_slam, 4.0 s, D:\poe2_study\notes\siren_exact_ability.md
## section 2 / 5) in a loop on a dark cave stage:
##   0.000 start (2.0 s) -> 2.000 idle + track -> 3.000 end (0.5 s) ->
##   3.475 contact: AoE under the orb + shake -> 3.500 orb removed -> gap.
## --end02 (user arg): the "goes away without slamming" ending instead
## (end_02 at 3.0, no AoE); not part of a normal cast, trigger NOT ON DISK.
## Keys: 1 game camera (high three-quarter), 2 close camera, Space pause.

const SirenOrb := preload("res://tools/water_lab/siren_orb/siren_orb.gd")
const SirenPost := preload("res://tools/water_lab/siren_orb/siren_post.gd")
## One cast: grantedeffects row 8398 cast time 4000 ms (V).
const CAST_LEN := 4.0
## Lab choice: the real re-cast gap is >= the 26 s cooldown and the AI
## cadence is NOT ON DISK.
const GAP := 1.5
const CYCLE_LEN := CAST_LEN + GAP
## [cast time s, action]. Event times V (sirenmonsterbase.ao create_effect /
## start_tracking / slam / contact); which orb anim plays on each is I.
const CYCLE := [
	[0.0, "start"],     # create_effect: orb spawns, plays start (2.0 s)
	[2.0, "idle"],      # start_tracking: idle loop, orb follows the target
	[3.0, "end"],       # slam: tracking stops, end (0.5 s)
	[3.475, "aoe"],     # contact: water_dump_01_aoe under the orb, shake 150/20/0.15
	[3.5, "stop"],      # end finished: orb removed
]
## --end02 demo: same cast, end_02 instead of end, no impact.
const CYCLE_END02 := [
	[0.0, "start"], [2.0, "idle"], [3.0, "end_02"], [3.5, "stop"],
]
## name -> [yaw deg, pitch deg, distance m, look-at]. OURS: the real gameplay
## camera pitch / yaw / FOV / distance are NOT ON DISK.
const VIEWS := {
	"game": [20.0, 45.0, 15.0, Vector3(0.0, 1.2, 0.0)],
	"close": [30.0, 12.0, 7.5, Vector3(0.0, 1.7, 0.0)],
}
## The orb follows this point between start_tracking and slam. Kept still.
const TARGET := Vector3.ZERO
## NOT ON DISK: tracking speed (no tracking stat in stats.datc64, ServerEffect
## has no movement_speed). 0 keeps the orb where it spawned.
static var track_speed := 0.0

var orb: Node3D
var camera: Camera3D
var _t := 0.0
var _next := 0
var _view := "game"
var _cycle: Array = schedule()


func _ready() -> void:
	build_world(self)
	orb = SirenOrb.new()
	add_child(orb)
	camera = make_camera(self)
	look(camera, _view, Vector3.ZERO)


func _process(delta: float) -> void:
	_t += delta
	while _next < _cycle.size() and _t >= _cycle[_next][0]:
		run_action(orb, _cycle[_next][1])
		_next += 1
	if _t >= CYCLE_LEN:
		_t -= CYCLE_LEN
		_next = 0
	track(orb, delta)
	look(camera, _view, shake_jitter(orb))


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.physical_keycode:
		KEY_1:
			_view = "game"
		KEY_2:
			_view = "close"
		KEY_SPACE:
			get_tree().paused = not get_tree().paused


## The cast schedule for this run: CYCLE, or CYCLE_END02 under --end02.
static func schedule() -> Array:
	return CYCLE_END02 if OS.get_cmdline_user_args().has("--end02") else CYCLE


## `casts` back-to-back cycles as one list of [absolute time s, action].
static func timeline(casts: int) -> Array:
	var out := []
	for c in casts:
		for ev: Array in schedule():
			out.append([c * CYCLE_LEN + float(ev[0]), ev[1]])
	return out


static func run_action(o: Node3D, action: String) -> void:
	match action:
		"aoe":
			# Under the orb: its ground point.
			var p: Vector3 = o.global_position
			o.spawn_aoe(Vector3(p.x, 0.0, p.z))
		"stop":
			o.stop()
		_:
			o.play(action)


## Moves the orb toward TARGET while it idles (start_tracking .. slam).
static func track(o: Node3D, delta: float) -> void:
	if o.anim != "idle" or track_speed <= 0.0:
		return
	var to := Vector3(TARGET.x, o.position.y, TARGET.z)
	o.position = o.position.move_toward(to, track_speed * delta)


## Camera shake from the AoE: freq 150 Hz, amp 20 cm, 0.15 s, LinearDown (V).
static func shake_jitter(o: Node3D) -> Vector3:
	var s: float = o.shake
	return Vector3(sin(o.clock * TAU * 150.0), cos(o.clock * TAU * 131.0), 0.0) * s


static func look(cam: Camera3D, view: String, jitter: Vector3) -> void:
	var v: Array = VIEWS[view]
	var target: Vector3 = v[3]
	var yaw := deg_to_rad(v[0])
	var pitch := deg_to_rad(v[1])
	cam.position = target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * v[2]
	cam.look_at(target, Vector3.UP)
	cam.position += cam.global_transform.basis * jitter


## The lab camera under `root`, made current, with the post pass attached.
static func make_camera(root: Node) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 50.0                # OURS (NOT ON DISK)
	cam.near = 2.0                # 4_3_2.env camera near_plane 200 cm (V)
	cam.far = 55.0                # 4_3_2.env camera far_plane 5500 cm (V)
	root.add_child(cam)
	cam.current = true
	SirenPost.attach(root, cam)
	return cam


## Cave stage after area 4_3_2 (Singing Caverns): no sun (4_3_2.env
## directional light multiplier 0, V), the cold player light, a dark
## background and our own wet rock floor (no PoE textures).
static func build_world(root: Node) -> void:
	var env := Environment.new()
	# INFERRED: the cave's ambient / background are not in the notes; dark.
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.006, 0.008, 0.011)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.38, 0.48)
	env.ambient_light_energy = 0.12
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	# INFERRED: PoE2 scales by max(1, exposure) (4_3_2.env exposure 1.0) and
	# then applies a grading LUT that is not on disk; linear, exposure 1.
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	# No glow: 4_3_2.env (and every other extracted .env) has no bloom or glow
	# setting; the earlier 0.3 glow was our invention.
	env.glow_enabled = false
	var world := WorldEnvironment.new()
	world.environment = env
	root.add_child(world)
	# Player light: 4_3_2.env colour (0.875, 0.915, 1.0), intensity 1.6, no
	# shadows (V). Placement and range INFERRED: above a player standing on
	# the camera side of the orb.
	var player_light := OmniLight3D.new()
	player_light.light_color = Color(0.875, 0.915, 1.0)
	player_light.light_energy = 1.6
	player_light.shadow_enabled = false
	player_light.omni_range = 12.0
	player_light.omni_attenuation = 1.0
	var yaw := deg_to_rad(25.0)
	player_light.position = Vector3(sin(yaw) * 4.0, 3.0, cos(yaw) * 4.0)
	root.add_child(player_light)
	# Our own ground: dark wet rock from Godot noise. Triplanar in world
	# metres at 0.4 / m = one tile per 2.5 m (4_3_2.env ground_scale 0.004, I).
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.008
	noise.fractal_octaves = 5
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.05, 0.05, 0.05))
	ramp.set_color(1, Color(0.17, 0.165, 0.155))
	var albedo := NoiseTexture2D.new()
	albedo.width = 512
	albedo.height = 512
	albedo.seamless = true
	albedo.noise = noise
	albedo.color_ramp = ramp
	var bump := NoiseTexture2D.new()
	bump.width = 512
	bump.height = 512
	bump.seamless = true
	bump.noise = noise
	bump.as_normal_map = true
	bump.bump_strength = 6.0
	var rock := StandardMaterial3D.new()
	rock.albedo_texture = albedo
	rock.albedo_color = Color(0.8, 0.85, 0.92)
	rock.normal_enabled = true
	rock.normal_texture = bump
	rock.normal_scale = 0.8
	rock.roughness = 0.35        # wet
	rock.metallic_specular = 0.5
	rock.uv1_triplanar = true
	rock.uv1_world_triplanar = true
	rock.uv1_scale = Vector3.ONE * 0.4
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	plane.material = rock
	ground.mesh = plane
	root.add_child(ground)
	SirenPost.add_occluder(ground)
