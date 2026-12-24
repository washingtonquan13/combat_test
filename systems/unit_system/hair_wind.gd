extends Node
## Blows wind through swinging hair. Each physics tick it turns the pull on
## the hair's springs from straight down to down plus what the air pushes.
## Made by VitruvianBody next to the springs.

## Push of a one metre a second wind, in times the hair's weight; it grows
## with the square of the speed, as on anything light.
const CATCH := 0.05
## The most it can push, however hard it blows.
const MOST := 9.0
## The springs' stiffness works against the push, so stiff hair would hang
## as if of wire: this much more push for each step of stiffness.
const PER_STIFFNESS := 1.1
## Beyond this many metres from the camera nobody sees it.
const SEEN := 18.0
const FIRE_EVERY := 0.2
const WEIGHT := 9.8

var springs: SpringBoneSimulator3D
## The body's skeleton. The hair hangs on a small one of its own, on the head.
var body: Skeleton3D
## 1 for loose hair, less for heavy twists.
var catches := 1.0

var _noise := FastNoiseLite.new()
var _still := true
var _fire := Vector3.ZERO
var _fire_felt := Vector3.ZERO
var _ask := randf() * FIRE_EVERY


func _init() -> void:
	_noise.frequency = 1.0


func _physics_process(delta: float) -> void:
	if not springs or not springs.is_inside_tree() or not springs.active:
		return
	var head := springs.get_skeleton().global_position
	var camera := body.get_viewport().get_camera_3d()
	var wind := Vector3.ZERO
	if camera and camera.global_position.distance_squared_to(head) < SEEN * SEEN:
		_ask -= delta
		if _ask <= 0.0:
			_ask = FIRE_EVERY
			var feet := body.global_position
			_fire = Wind.fire_at(WorldManager.context_for(body), feet, head.y - feet.y)
		_fire_felt = _fire_felt.move_toward(_fire, delta * 14.0)
		wind = Wind.at(body.get_world_3d(), head) + _fire_felt
	blow(wind, Wind.now())


## Puts a wind on the springs, a little different and later for each lock.
func blow(wind: Vector3, time: float) -> void:
	var speed := wind.length()
	if speed < 0.05:
		if not _still:
			_still = true
			for i in springs.setting_count:
				springs.set_gravity(i, WEIGHT / Engine.physics_ticks_per_second)
				springs.set_gravity_direction(i, Vector3.DOWN)
		return
	_still = false
	# The springs reckon in the hair's own space, which turns with the head.
	var turned := springs.get_skeleton().global_basis.orthonormalized().inverse()
	var push := turned * wind / speed * minf(MOST, CATCH * speed * speed) * catches
	for i in springs.setting_count:
		var stiff := 1.0 + PER_STIFFNESS * maxf(0.0, springs.get_stiffness(i) - 0.25)
		# Air tumbles past each lock, faster in a stronger wind.
		var tumble := 1.0 + 0.55 * _noise.get_noise_1d(time * (1.2 + speed * 0.12) + i * 0.35)
		var pull := Vector3.DOWN + push * stiff * tumble
		var hard := pull.length()
		springs.set_gravity(i, hard * WEIGHT / Engine.physics_ticks_per_second)
		if hard > 0.001:
			springs.set_gravity_direction(i, pull / hard)
