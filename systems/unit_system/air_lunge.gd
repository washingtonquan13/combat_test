class_name AirLunge
extends SkeletonModifier3D
## Stretches the lunge of an air attack to its target. The clip is made for
## somebody STAGED_GAP away at the flier's own height; from higher up or
## further off, the body dives the difference and floats home as the clip
## recovers.
##
## The dive is flown, not slid. The further down it goes, the further the
## wind-up draws back and up. The body tips over while the clip is still
## coiled and falls on a curve that flattens towards the target, pitched
## along it. A long dive takes longer than the clip's own lunge: the coil is
## slowed to cover it, and the blow itself runs at its own speed, in its own
## pose. A target level with the flier gets the clip as it was made.
##
## Owned by the unit system (docs/systems/unit.md, "Flight"). UnitAnimator
## starts it (toward) with an attack whose clip carries the four markers.
## Only the drawn body moves, by its hips: the unit, its column and every
## rule that asks where it is stay put.
##
## The markers: "coil" (drawn back; a dive tips over from here), "lunge" (the
## blow sets off; full speed from here), "reach" (it is there: the
## blow's impact), "back" (it turns for home) and "home".

const NODE_NAME: StringName = &"AirLunge"
const COIL := &"coil"
const LUNGE := &"lunge"
const REACH := &"reach"
const BACK := &"back"
const HOME := &"home"
const MARKERS: Array[StringName] = [COIL, LUNGE, REACH, BACK, HOME]
## Level gap between the two bodies the clips were staged at, metres.
const STAGED_GAP: float = 1.1
## Nearest the flier's feet come to the height of the target's.
const CLEARANCE: float = 0.25
## Height of the person the clips were staged against. Beside anybody
## taller, the flier only comes down to where the blow meets them.
const STAGED_HEIGHT: float = 1.7
## A dive of d metres takes this times the root of d, as a fall does (a bare
## fall is 0.45).
const DIVE_SECONDS: float = 0.46
## The wind-up's extra pull, per metre of dive, and its most.
const PULL_BACK: float = 0.4
const MOST_BACK: float = 0.9
const PULL_UP: float = 0.12
const MOST_UP: float = 0.3
## The most the body pitches along the dive, and the share of that it leans
## the other way, bracing and rising.
const MOST_PITCH: float = 0.75
const BRACE_PITCH: float = 0.25
## Kept between the drawn-back body and a wall behind it.
const WALL_GAP: float = 0.5
## How far back the clips themselves draw the hips.
const CLIP_BACK: float = 0.95
## Seconds to drift home when the clip is cut short.
const LET_GO: float = 0.3

## World offset shown now.
var offset: Vector3 = Vector3.ZERO
## Pitch shown now, radians, nose down positive, and the way it dives.
var pitch: float = 0.0
var _ahead: Vector3 = Vector3.FORWARD

var _unit: Unit = null
var _target: Unit = null
var _playback: BodyAnimationTree = null
var _clip: StringName = &""
var _times: Array[float] = []
## Where the wind-up draws the body to, and where the blow lands from; x is
## along _ahead, y up.
var _drawn: Vector2 = Vector2.ZERO
var _there: Vector2 = Vector2.ZERO
## Clear ground behind the flier, metres.
var _behind: float = INF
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
	_drawn = Vector2.ZERO
	_there = Vector2.ZERO
	active = _hips != -1
	set_process(active)
	if active:
		_behind = INF
		_aim()
		_behind = _clear_behind()


func _process(delta: float) -> void:
	if _playback.current_animation == _clip:
		_follow(_playback.current_animation_position)
		return
	var step: float = delta / LET_GO
	offset = offset.move_toward(Vector3.ZERO, maxf(offset.length(), 0.1) * step)
	pitch = move_toward(pitch, 0.0, step)
	if offset.length() < 0.005 and is_zero_approx(pitch):
		_rest()


## Where the body is `at` seconds into the clip.
func _follow(at: float) -> void:
	var coil: float = _times[0]
	var lunge: float = _times[1]
	var reach: float = _times[2]
	if at < reach:
		_aim()
	var way: Vector2 = _there - _drawn
	var own: float = reach - lunge
	# How long the dive takes, and how far through it the blow sets off.
	var seconds: float = maxf(DIVE_SECONDS * sqrt(way.length()), reach - coil)
	var sets_off: float = 1.0 - own / seconds
	_playback.set_clip_speed((lunge - coil) / (seconds * sets_off) if at >= coil and at < lunge else 1.0)

	# How much of a dive this is: none for a target on the flier's level.
	var steep: float = clampf(-way.y / 1.5, -1.0, 1.0) * MOST_PITCH
	var shown: Vector2
	if at < coil:
		var drawn: float = smoothstep(0.0, coil, at)
		shown = _drawn * drawn
		pitch = -steep * BRACE_PITCH * drawn
	elif at < reach:
		var u: float = sets_off * (at - coil) / (lunge - coil) if at < lunge else sets_off + (1.0 - sets_off) * (at - lunge) / own
		# Down first, forward last: the path flattens towards the target.
		shown = _drawn + way * Vector2(smoothstep(0.1, 1.0, u), smoothstep(0.0, 0.95, u))
		pitch = steep * (lerpf(-BRACE_PITCH, 1.0, smoothstep(0.0, 0.45, u)) if u < 0.45 else 1.0 - smoothstep(0.45, 1.0, u))
	else:
		# Home the other way about: away from the target, then up.
		var t: float = clampf((at - _times[3]) / (_times[4] - _times[3]), 0.0, 1.0)
		var back := Vector2(-0.35 * absf(_there.y) * sin(PI * t), 0.0)
		shown = _there * Vector2(1.0 - smoothstep(0.0, 0.85, t), 1.0 - smoothstep(0.08, 1.0, t)) + back
		pitch = -steep * BRACE_PITCH * sin(PI * t)
	offset = _ahead * shown.x + Vector3.UP * shown.y


func _aim() -> void:
	if not is_instance_valid(_target) or not is_instance_valid(_unit):
		return
	var from: Vector3 = _unit.global_position
	var there: Vector3 = _target.global_position
	var level := Vector3(there.x - from.x, 0.0, there.z - from.z)
	# Straight above it, the way it faces is as good as any.
	_ahead = level.normalized() if level.length() > 0.05 else _unit.visual_forward()
	var gap: float = _target.body_shape().ground_distance_to(Vector2(from.x, from.z)) - _unit.radius
	var low: float = there.y + CLEARANCE
	var high: float = maxf(low, there.y + _target.height - STAGED_HEIGHT)
	_there = Vector2(gap - STAGED_GAP, clampf(from.y, low, high) - from.y)
	var drop: float = maxf(-_there.y, 0.0)
	var back: float = maxf(-_there.x, 0.0) + minf(drop * PULL_BACK, MOST_BACK)
	_drawn = Vector2(-minf(back, maxf(_behind - CLIP_BACK - WALL_GAP, 0.0)), minf(drop * PULL_UP, MOST_UP))


## How far back the body may be drawn before the world is in the way.
func _clear_behind() -> float:
	var from: Vector3 = _unit.global_position + Vector3.UP * _unit.height * 0.5
	var ray := PhysicsRayQueryParameters3D.create(from, from - _ahead * (MOST_BACK + CLIP_BACK + STAGED_GAP + WALL_GAP), 1)
	var hit: Dictionary = _unit.get_world_3d().direct_space_state.intersect_ray(ray)
	return from.distance_to(hit.position) if hit else INF


func _process_modification() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null or not skeleton.is_inside_tree() or (offset == Vector3.ZERO and pitch == 0.0):
		return
	var pose: Transform3D = skeleton.get_bone_global_pose(_hips)
	var into: Basis = skeleton.global_basis.orthonormalized().inverse()
	pose.origin += skeleton.global_basis.inverse() * offset
	pose.basis = Basis((into * Vector3.UP.cross(_ahead)).normalized(), pitch) * pose.basis
	skeleton.set_bone_global_pose(_hips, pose)


func _rest() -> void:
	offset = Vector3.ZERO
	pitch = 0.0
	_clip = &""
	_target = null
	active = false
	set_process(false)
