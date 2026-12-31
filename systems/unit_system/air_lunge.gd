class_name AirLunge
extends SkeletonModifier3D
## Stretches the lunge of an air attack to its target. The clip is made for
## somebody STAGED_GAP away at the flier's own height; from higher up or
## further off, the body travels the difference during the clip's own lunge,
## and floats home as the clip does.
##
## Owned by the unit system (docs/systems/unit.md, "Flight"). UnitAnimator
## starts it (toward) with an attack whose clip carries the four markers.
## Only the drawn body moves, by its hips: the unit, its column and every
## rule that asks where it is stay put.
##
## The markers: "lunge" (the body sets off), "reach" (it is there: the
## blow's impact), "back" (it turns for home) and "home".

const NODE_NAME: StringName = &"AirLunge"
const LUNGE := &"lunge"
const REACH := &"reach"
const BACK := &"back"
const HOME := &"home"
const MARKERS: Array[StringName] = [LUNGE, REACH, BACK, HOME]
## Level gap between the two bodies the clips were staged at, metres.
const STAGED_GAP: float = 1.1
## Nearest the flier's feet come to the height of the target's.
const CLEARANCE: float = 0.25
## Height of the person the clips were staged against. Beside anybody
## taller, the flier only comes down to where the blow meets them.
const STAGED_HEIGHT: float = 1.7
## Seconds to drift home when the clip is cut short.
const LET_GO: float = 0.3

## World offset shown now.
var offset: Vector3 = Vector3.ZERO

var _unit: Unit = null
var _target: Unit = null
var _playback: BodyAnimationTree = null
var _clip: StringName = &""
var _times: Array[float] = []
## The part of the way that closes on the target, and the part that makes
## room (a target nearer than STAGED_GAP), done during the wind-up.
var _close: Vector3 = Vector3.ZERO
var _room: Vector3 = Vector3.ZERO
var _hips: int = -1


static func attach(skeleton: Skeleton3D, unit: Unit, playback: BodyAnimationTree) -> AirLunge:
	var there := skeleton.get_node_or_null(NodePath(NODE_NAME)) as AirLunge
	if there == null:
		there = AirLunge.new()
		there.name = NODE_NAME
		skeleton.add_child(there)
	there._unit = unit
	there._playback = playback
	there._hips = skeleton.find_bone(&"Hips")
	there._rest()
	return there


static func fits(animation: Animation) -> bool:
	return animation != null and MARKERS.all(func(marker: StringName) -> bool: return animation.has_marker(marker))


## `clip`, playing from now, is a blow at `target`.
func toward(target: Unit, clip: StringName, animation: Animation) -> void:
	_target = target
	_clip = clip
	_times.assign(MARKERS.map(func(marker: StringName) -> float: return animation.get_marker_time(marker)))
	_close = Vector3.ZERO
	_room = Vector3.ZERO
	active = _hips != -1
	set_process(active)


func _process(delta: float) -> void:
	if _playback.current_animation == _clip:
		var at: float = _playback.current_animation_position
		if at < _times[1]:
			_aim()
		var home: float = 1.0 - smoothstep(_times[2], _times[3], at)
		offset = (_room * smoothstep(0.0, _times[0], at) + _close * smoothstep(_times[0], _times[1], at)) * home
		return
	offset = offset.move_toward(Vector3.ZERO, maxf(offset.length(), 0.1) * delta / LET_GO)
	if offset.length() < 0.005:
		_rest()


func _aim() -> void:
	if not is_instance_valid(_target) or not is_instance_valid(_unit):
		return
	var from: Vector3 = _unit.global_position
	var there: Vector3 = _target.global_position
	var level := Vector3(there.x - from.x, 0.0, there.z - from.z)
	# Straight above it, the way it faces is as good as any.
	var ahead: Vector3 = level.normalized() if level.length() > 0.05 else _unit.visual_forward()
	var gap: float = _target.body_shape().ground_distance_to(Vector2(from.x, from.z)) - _unit.radius
	var forward: float = gap - STAGED_GAP
	var low: float = there.y + CLEARANCE
	var high: float = maxf(low, there.y + _target.height - STAGED_HEIGHT)
	_close = ahead * maxf(forward, 0.0) + Vector3.UP * (clampf(from.y, low, high) - from.y)
	_room = ahead * minf(forward, 0.0)


func _process_modification() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null or not skeleton.is_inside_tree() or offset == Vector3.ZERO:
		return
	var pose: Transform3D = skeleton.get_bone_global_pose(_hips)
	pose.origin += skeleton.global_basis.inverse() * offset
	skeleton.set_bone_global_pose(_hips, pose)


func _rest() -> void:
	offset = Vector3.ZERO
	_clip = &""
	_target = null
	active = false
	set_process(false)
