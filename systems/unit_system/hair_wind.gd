extends Node
## Blows wind through swinging hair. Each physics tick it turns the pull on
## the hair's springs (addons/hair_springs, which spreads it over the locks)
## from straight down to down plus what the air pushes.
## Made by VitruvianBody next to the springs.

## Push of a one metre a second wind, in times the hair's weight; it grows
## with the square of the speed, as on anything light.
const CATCH := 0.02
## The most it can push, however hard it blows.
const MOST := 3.0
## Beyond this many metres from the camera nobody sees it.
const SEEN := 18.0
const FIRE_EVERY := 0.2
## Seconds over which the head's movement is evened out, because animation may move it in fewer steps than there are ticks.
const EVEN := 0.03
const Strands := preload("res://systems/unit_system/hair_strands_wind.gd")
const HairBody := preload("res://systems/unit_system/hair_body.gd")

var springs: HairSprings
## The body's skeleton. The hair hangs on a small one of its own, on the head.
var body: Skeleton3D
## 1 for loose hair, less for heavy twists.
var catches := 1.0
## Share of the wind that is lost on hair it presses straight against the head; the hair's shader has the same number.
var pressed := 0.0
## Short hair does not fold over as long hair does: the most push a lock takes, for each metre it is long. 0: MOST for all.
var most_a_metre := 0.0

var _still := true
var _strands: Strands # only for hair whose shader moves single strands
var _asked := false
var _fire := Vector3.ZERO
var _fire_felt := Vector3.ZERO
var _ask := randf() * FIRE_EVERY
## How much of the head's movement the hair feels, from the momentum in hair_swing.json. The springs reckon in the hair's own space, which
## turns with the head, so by themselves they feel none.
var _momentum := 0.0
var _last := Transform3D.IDENTITY
var _seen := false
var _going := Vector3.ZERO
var _turning := Vector3.ZERO
var _thrown := Vector3.ZERO # against the head's gathering speed, metres a second squared, in the hair's space
var _twisted := Vector3.ZERO # and its gathering turn
var _spin := Vector3.ZERO
var _down := Vector3.DOWN


func _physics_process(delta: float) -> void:
	if not springs or not springs.is_inside_tree():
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
			springs.blow(Vector3.ZERO, 0.0, time, _down, _thrown, _twisted, _spin, _momentum > 0.0)
		return
	_still = false
	# The springs reckon in the hair's own space, which turns with the head.
	var turned := springs.get_skeleton().global_basis.orthonormalized().inverse()
	var push := Vector3.ZERO if speed < 0.05 else turned * wind / speed * minf(MOST, CATCH * speed * speed) * catches
	springs.blow(push, speed, time, _down, _thrown, _twisted, _spin, _momentum > 0.0)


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


## Wind goes round the head for loose hair.
func _find_sides() -> void:
	for part: MeshInstance3D in _strands.parts: # braids and twists are too heavy for it
		if part.material_override is ShaderMaterial and part.material_override.shader.resource_path.contains("rope"):
			return
	springs.go_round_head(pressed, most_a_metre)
