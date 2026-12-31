class_name AirLunge
extends SkeletonModifier3D
## Points an air attack at its target. The clip is made for somebody on the
## flier's own level, STAGED away; the whole body turns in the air until the
## clip's line runs through the real target, and the lunge is lengthened
## along that line by however much further away it is.
##
## Owned by the unit system (docs/systems/unit.md, "Flight"). UnitAnimator
## starts it (toward) with an attack whose clip carries the four markers.
## Only the drawn body moves, by its hips: the unit, its column and every
## rule that asks where it is stay put.
##
## The markers: "lunge" (the blow sets off: the body has turned by now),
## "reach" (the impact), "back" (it turns for home) and "home".

const NODE_NAME: StringName = &"AirLunge"
const LUNGE := &"lunge"
const REACH := &"reach"
const BACK := &"back"
const HOME := &"home"
const MARKERS: Array[StringName] = [LUNGE, REACH, BACK, HOME]
## Height of the hovering hips over the unit's feet, where the body turns.
const PIVOT: float = 1.3
## The chest the clips were staged against, seen from there: x ahead, y up.
const STAGED := Vector2(1.5, -0.1)
## Seconds to turn back when the clip is cut short.
const LET_GO: float = 0.3

## The turn, radians, nose down positive, and the extra metres along the
## line to the target.
var turn: float = 0.0
var stretch: float = 0.0

var _unit: Unit = null
var _target: Unit = null
var _playback: BodyAnimationTree = null
var _clip: StringName = &""
var _times: Array[float] = []
var _hips: int = -1
## Where the target is: the way over the ground, and the line to it.
var _ahead: Vector3 = Vector3.FORWARD
var _line: Vector3 = Vector3.FORWARD
var _full_turn: float = 0.0
var _full_stretch: float = 0.0


## Godot starts _process on ready, after attach() put this to rest on a body
## that was not in the tree yet.
func _ready() -> void:
	_rest()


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
	active = _hips != -1
	set_process(active)


func _process(delta: float) -> void:
	if _playback.current_animation != _clip:
		turn = move_toward(turn, 0.0, absf(_full_turn) * delta / LET_GO)
		stretch = move_toward(stretch, 0.0, absf(_full_stretch) * delta / LET_GO)
		if turn == 0.0 and stretch == 0.0:
			_rest()
		return
	var at: float = _playback.current_animation_position
	if at < _times[1]:
		_aim()
	var home: float = 1.0 - smoothstep(_times[2], _times[3], at)
	turn = _full_turn * smoothstep(0.0, _times[0], at) * home
	# Too near, it makes the room while it winds up.
	stretch = _full_stretch * home * (smoothstep(_times[0], _times[1], at) if _full_stretch > 0.0 else smoothstep(0.0, _times[0], at))


func _aim() -> void:
	if not is_instance_valid(_target) or not is_instance_valid(_unit):
		return
	var to: Vector3 = aim_point(_target) - _pivot()
	var level := Vector3(to.x, 0.0, to.z)
	# Straight above it, the way it faces is as good as any.
	_ahead = level.normalized() if level.length() > 0.05 else _unit.visual_forward()
	_line = to.normalized()
	_full_turn = STAGED.angle() - Vector2(level.length(), to.y).angle()
	_full_stretch = to.length() - STAGED.length() - maxf(_target.radius - _unit.radius, 0.0)


## The chest as it is posed now: a hovering body hangs higher over its feet
## than a standing one. A body with no such bone is struck where any blow is.
static func aim_point(target: Unit) -> Vector3:
	var model := target.get_node_or_null("CharacterModel") as CharacterModel
	var skeleton: Skeleton3D = model._find_skeleton(model) if model else null
	var chest: int = skeleton.find_bone(&"Chest") if skeleton else -1
	return skeleton.global_transform * skeleton.get_bone_global_pose(chest).origin if chest != -1 else target.body_shape().strike_point()


func _pivot() -> Vector3:
	return _unit.global_position + Vector3.UP * PIVOT


func _process_modification() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null or not skeleton.is_inside_tree() or not is_instance_valid(_unit) or (turn == 0.0 and stretch == 0.0):
		return
	var turned := Basis(Vector3.UP.cross(_ahead).normalized(), turn)
	var pivot: Vector3 = _pivot()
	var moved := Transform3D(turned, pivot - turned * pivot + _line * stretch)
	var to_world: Transform3D = skeleton.global_transform
	skeleton.set_bone_global_pose(_hips, to_world.affine_inverse() * moved * to_world * skeleton.get_bone_global_pose(_hips))


func _rest() -> void:
	turn = 0.0
	stretch = 0.0
	_clip = &""
	_target = null
	active = false
	set_process(false)
