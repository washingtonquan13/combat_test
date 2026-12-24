extends Node
## Blows wind through swinging hair. Each physics tick it turns the pull on
## the hair's springs from straight down to down plus what the air pushes.
## Made by VitruvianBody next to the springs.

## Push of a one metre a second wind, in times the hair's weight; it grows
## with the square of the speed, as on anything light.
const CATCH := 0.02
## The most it can push, however hard it blows.
const MOST := 3.0
## The springs' stiffness works against the push, so stiff hair would hang
## as if of wire: this much more push for each step of stiffness.
const PER_STIFFNESS := 1.1
## Beyond this many metres from the camera nobody sees it.
const SEEN := 18.0
const FIRE_EVERY := 0.2
const WEIGHT := 9.8
const Strands := preload("res://systems/unit_system/hair_strands_wind.gd")
const HairBody := preload("res://systems/unit_system/hair_body.gd")

var springs: SpringBoneSimulator3D
## The body's skeleton. The hair hangs on a small one of its own, on the head.
var body: Skeleton3D
## 1 for loose hair, less for heavy twists.
var catches := 1.0

var _noise := FastNoiseLite.new()
var _still := true
var _strands: Strands # only for hair whose shader moves single strands
var _asked := false
var _own_joints := false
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
	if not _asked:
		_find_strands()
	if _strands:
		_strands.blow(springs.get_skeleton(), wind, catches, delta)


## bake_person.gd marks the parts whose strands feel the wind by themselves.
func _find_strands() -> void:
	_asked = true
	for part in springs.get_skeleton().get_children():
		if part.has_meta(&"strands"):
			if not _strands:
				_strands = Strands.new()
			_strands.parts.append(part)
	if _strands and springs.has_meta(&"stands"): # and are kept out of the body
		_strands.body = body
		_strands.under_head = HairBody.under_head(springs.get_skeleton())
		_strands.follow(springs.get_meta(&"stands"))


## Puts a wind on the springs, a little different and later for each lock.
func blow(wind: Vector3, time: float) -> void:
	var speed := wind.length()
	if speed < 0.05:
		if not _still:
			_still = true
			for i in springs.setting_count:
				_pull(i, Vector3.DOWN)
		return
	if not _own_joints:
		_take_joints()
	_still = false
	# The springs reckon in the hair's own space, which turns with the head.
	var turned := springs.get_skeleton().global_basis.orthonormalized().inverse()
	var push := turned * wind / speed * minf(MOST, CATCH * speed * speed) * catches
	for i in springs.setting_count:
		var stiff := 1.0 + PER_STIFFNESS * maxf(0.0, springs.get_stiffness(i) - 0.25)
		# Air tumbles past each lock, faster in a stronger wind.
		var tumble := 1.0 + 0.55 * _noise.get_noise_1d(time * (1.2 + speed * 0.12) + i * 0.35)
		_pull(i, Vector3.DOWN + push * stiff * tumble)


## Setting a lock's own gravity starts its simulation over, and done every
## tick that leaves no momentum: hair is posed, never swung. A joint's own
## gravity does not, and can only be set once the joints are taken over.
func _take_joints() -> void:
	_own_joints = true
	for i in springs.setting_count:
		springs.set_individual_config(i, true)


## Turns a lock's pull, given in times its weight.
func _pull(lock: int, pull: Vector3) -> void:
	var hard := pull.length()
	if hard < 0.001:
		return
	for joint in springs.get_joint_count(lock):
		springs.set_joint_gravity(lock, joint, hard * WEIGHT / Engine.physics_ticks_per_second)
		springs.set_joint_gravity_direction(lock, joint, pull / hard)
