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
## Seconds over which the head's movement is evened out, because animation may move it in fewer steps than there are ticks.
const EVEN := 0.03
## The most the head's own movement can pull, in times the hair's weight.
const MOST_THROWN := 4.0
const Strands := preload("res://systems/unit_system/hair_strands_wind.gd")
const HairBody := preload("res://systems/unit_system/hair_body.gd")

var springs: SpringBoneSimulator3D
## The body's skeleton. The hair hangs on a small one of its own, on the head.
var body: Skeleton3D
## 1 for loose hair, less for heavy twists.
var catches := 1.0
## Hair whose bones run along its locks was shaped hanging: its own weight is in the shape already, and only what comes on top bends it.
var groomed := false
## Share of the wind that is lost on hair it presses straight against the head; the hair's shader has the same number.
var pressed := 0.0
## Short hair does not fold over as long hair does: the most push a lock takes, for each metre it is long. 0: MOST for all.
var most_a_metre := 0.0

var _noise := FastNoiseLite.new()
var _still := true
var _strands: Strands # only for hair whose shader moves single strands
var _asked := false
var _own_joints := false
var _fire := Vector3.ZERO
var _fire_felt := Vector3.ZERO
var _ask := randf() * FIRE_EVERY
## How much of the head's movement the hair feels, from the momentum in hair_swing.json. The springs reckon in the hair's own space, which
## turns with the head, so by themselves they feel none.
var _momentum := 0.0
var _ends: Array[PackedVector3Array] = [] # for each lock the far end of every piece, in the hair's space
var _last := Transform3D.IDENTITY
var _seen := false
var _going := Vector3.ZERO
var _turning := Vector3.ZERO
var _thrown := Vector3.ZERO # against the head's gathering speed, metres a second squared, in the hair's space
var _twisted := Vector3.ZERO # and its gathering turn
var _spin := Vector3.ZERO
var _down := Vector3.DOWN
var _middles := PackedVector3Array() # halfway down every lock when it hangs still, for hair the wind goes round the head in
var _homes := PackedVector3Array() # where on the head each lock grows
var _most := PackedFloat32Array() # what each lock takes at most, see most_a_metre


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
			var wearer: Node = body
			while wearer and not wearer is Unit:
				wearer = wearer.get_parent()
			_fire = Wind.fire_at(WorldManager.context_for(body), feet, head.y - feet.y, wearer as Unit)
		_fire_felt = _fire_felt.move_toward(_fire, delta * 14.0)
		wind = Wind.at(body.get_world_3d(), head) + _fire_felt
	feel(delta)
	blow(wind, Wind.now())
	if not _asked:
		_find_strands()
	if _strands:
		_strands.blow(springs.get_skeleton(), wind, catches, delta)


## For hair swung by guides (hair.gd): the material that swings them. `seen` is a part of the hair. Call before this enters the world.
func guide(guides: ShaderMaterial, seen: GeometryInstance3D) -> void:
	_asked = true
	_strands = Strands.new()
	_strands.guides = guides
	_strands.parts.append(seen)


## Springs know their skeleton only once they are in the world.
func _ready() -> void:
	if _strands and _strands.guides:
		_strands.body = body
		_strands.under_head = HairBody.under_head(springs.get_skeleton())
		_strands.follow(springs.get_meta(&"stands"))
		_find_sides()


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
		_find_sides()


## Puts a wind on the springs, a little different and later for each lock.
func blow(wind: Vector3, time: float) -> void:
	var speed := wind.length()
	if speed < 0.05 and _calm():
		if not _still:
			_still = true
			for i in springs.setting_count:
				_pull(i, _down)
		return
	if not _own_joints:
		_take_joints()
	_still = false
	# The springs reckon in the hair's own space, which turns with the head.
	var turned := springs.get_skeleton().global_basis.orthonormalized().inverse()
	var push := Vector3.ZERO if speed < 0.05 else turned * wind / speed * minf(MOST, CATCH * speed * speed) * catches
	for i in springs.setting_count:
		var stiff := 1.0 + PER_STIFFNESS * maxf(0.0, springs.get_stiffness(i) - 0.25)
		# Air tumbles past each lock, faster in a stronger wind.
		var tumble := 1.0 + 0.55 * _noise.get_noise_1d(time * (1.2 + speed * 0.12) + i * 0.35)
		var felt := push
		if not _middles.is_empty() and speed >= 0.05:
			felt = Strands.round_head(push, _homes[i], _middles[i], pressed)
		if not _most.is_empty():
			felt *= _most[i] / (_most[i] + felt.length())
		_pull(i, _down + felt * stiff * tumble)


## Setting a lock's own gravity starts its simulation over, and done every
## tick that leaves no momentum: hair is posed, never swung. A joint's own
## gravity does not, and can only be set once the joints are taken over.
func _take_joints() -> void:
	_own_joints = true
	for i in springs.setting_count:
		springs.set_individual_config(i, true)
		var hair := springs.get_skeleton()
		var ends := PackedVector3Array()
		for joint in springs.get_joint_count(i):
			ends.append(hair.get_bone_global_rest(springs.get_joint_bone(i, mini(joint + 1, springs.get_joint_count(i) - 1))).origin)
		_ends.append(ends)


## How the head moves against the body, once a tick, before blow().
func feel(delta: float) -> void:
	_momentum = springs.get_meta(&"momentum", 0.0)
	if _momentum <= 0.0:
		return
	var now := body.global_transform.affine_inverse() * springs.get_skeleton().global_transform
	now.basis = now.basis.orthonormalized()
	if not _seen:
		_seen = true
		_last = now
	var back := now.basis.inverse()
	var turn := (now.basis * _last.basis.inverse()).get_rotation_quaternion()
	var spin := turn.get_axis() * turn.get_angle() / delta if turn.get_angle() > 1e-5 else Vector3.ZERO
	var share := 1.0 - exp(-delta / EVEN)
	var going := _going.lerp((now.origin - _last.origin) / delta, share)
	var turning := _turning.lerp(spin, share)
	_thrown = back * (going - _going) / delta * -_momentum
	_twisted = back * (turning - _turning) / delta * -_momentum
	_spin = back * turning * sqrt(_momentum)
	_going = going
	_turning = turning
	_last = now
	_down = Vector3.DOWN.lerp(springs.get_skeleton().global_basis.orthonormalized().inverse() * Vector3.DOWN, minf(_momentum, 1.0))


func _calm() -> bool:
	return _thrown.length_squared() + _twisted.length_squared() * 0.01 + _spin.length_squared() < 0.0004


## Turns a lock's pull, given in times its weight.
func _pull(lock: int, pull: Vector3) -> void:
	if groomed:
		pull -= Vector3.DOWN
	var hard := pull.length()
	if hard < 0.001 and not groomed:
		return
	if _momentum > 0.0 and _own_joints: # what lies farther out is thrown harder
		for joint in springs.get_joint_count(lock):
			var at := _ends[lock][joint]
			var all := pull + ((_thrown + _twisted.cross(at) - _spin.cross(_spin.cross(at))) / WEIGHT).limit_length(MOST_THROWN)
			springs.set_joint_gravity(lock, joint, all.length() * WEIGHT / Engine.physics_ticks_per_second)
			springs.set_joint_gravity_direction(lock, joint, all.normalized())
		return
	for joint in springs.get_joint_count(lock):
		springs.set_joint_gravity(lock, joint, hard * WEIGHT / Engine.physics_ticks_per_second)
		springs.set_joint_gravity_direction(lock, joint, pull / hard if hard >= 0.001 else Vector3.DOWN)


## Where every lock grows and hangs.
func _find_sides() -> void:
	var hair := springs.get_skeleton()
	for part: MeshInstance3D in _strands.parts: # braids and twists are too heavy for it
		if part.material_override is ShaderMaterial and part.material_override.shader.resource_path.contains("rope"):
			return
	for i in springs.setting_count:
		_middles.append(hair.get_bone_global_pose(springs.get_joint_bone(i, (springs.get_joint_count(i) + 1) / 2)).origin)
		_homes.append(hair.get_bone_global_rest(springs.get_root_bone(i)).origin)
		if most_a_metre > 0.0:
			_most.append(_homes[i].distance_to(hair.get_bone_global_rest(springs.get_end_bone(i)).origin) * most_a_metre)
