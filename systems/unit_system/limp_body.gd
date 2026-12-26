class_name LimpBody
extends Node3D
## A living unit thrown through the air as a limp body, and its get-up.
##
## The throw itself is ArcFlight's: the unit follows the computed curve to
## a spot it can stand on, and the rules (the landing's damage) run when
## that flight ends. This only changes what the body looks like on the way.
## It is built from the same parts as a corpse (RagdollParts), with the
## hips carried along the flight and tipped over, and everything else
## hanging off them. When the flight ends the parts fall free for REST_TIME
## with the hips pulled toward the landing spot, and then the unit is laid
## under its body, blended from the limp pose into a get-up clip
## (&"get_up.back" or &"get_up.front", by which way the hips face) and slid
## onto the landing spot as it stands. The unit is busy until it has stood.
##
## A unit that dies on the way stops here at once: its pose is left as it
## is and Corpse takes the body from there.
##
## A body with no ragdoll profile, or one a cutscene stand-in is playing,
## flies as before.

## How high the hips ride over the flight's curve by its end (m).
const HIPS_LOW: float = 0.3
## How fast the hips may be carried to their place on the curve (m/s).
const MAX_SPEED: float = 25.0
## How hard the hips turn toward lying down (1/s), and the most (rad/s).
const TURN_GAIN: float = 8.0
const MAX_TURN: float = 10.0
## Seconds the parts fall free after the flight, before the get-up.
const REST_TIME: float = 0.9
## The pull on the hips toward the landing spot while they rest: a spring
## (1/s^2) and its damping (1/s), level only.
const REST_SPRING: float = 40.0
const REST_DAMP: float = 8.0
## Seconds from the limp pose into the get-up clip.
const BLEND_TIME: float = 0.4

enum State { FLYING, RESTING, STANDING }

var _unit: Unit
var _body: CharacterModel
var _skeleton: Skeleton3D
var _parts: Array[RagdollParts.Part] = []
var _joints: Array[Joint3D] = []
var _mixers: Array[AnimationMixer] = []
var _modifiers: Array[SkeletonModifier3D] = []
var _state: State = State.FLYING
var _to: Vector3
var _away: Vector3
var _upright: Basis
var _hip_height: float = 0.0
var _flight_time: float = 1.0
var _time: float = 0.0


## ArcFlight.fly(), with the unit limp on the way and getting up after.
## With `clear` under 1 something solid stops it that far along the curve
## (ArcFlight.fly_into) and it drops to `landing`: the hips are held where
## the flight puts them, a body's width off the wall, and the rest of the
## body swings on into it.
static func throw(unit: Unit, to: Vector3, height: float, clear: float = 1.0, landing: Vector3 = Vector3.ZERO,
		seconds: float = -1.0) -> Tween:
	var from: Vector3 = unit.global_position
	var time: float = seconds if seconds > 0.0 else ArcFlight.duration(from, to)
	var flight: Tween
	if clear < 1.0:
		time = ArcFlight.stopped_duration(from, to, height, clear, landing, seconds)
		flight = ArcFlight.fly_into(unit, to, height, clear, landing, seconds)
		to = landing
	else:
		flight = ArcFlight.fly(unit, to, height, seconds)
	var body := unit.get_node_or_null(NodePath(StandIn.BODY_NAME)) as CharacterModel
	if body == null or body.ragdoll == null or StandIn.of(unit) != null:
		return flight
	var skeleton: Skeleton3D = RagdollParts.skeleton_for(body, body.ragdoll)
	if skeleton == null:
		return flight
	var limp := LimpBody.new()
	unit.get_parent().add_child(limp)
	limp._start(unit, body, skeleton, from, to, flight, time)
	return flight


func _start(unit: Unit, body: CharacterModel, skeleton: Skeleton3D, from: Vector3, to: Vector3,
		flight: Tween, time: float) -> void:
	global_transform = Transform3D.IDENTITY
	var built: Dictionary = RagdollParts.build(self, body, skeleton, body.ragdoll, Corpse.BODY_LAYER,
			Corpse.WORLD_MASK, Space.of(unit))
	if built.is_empty():
		queue_free()
		return
	_unit = unit
	_body = body
	_skeleton = skeleton
	_parts.assign(built.parts)
	_joints.assign(built.joints)
	_mixers.assign(built.mixers)
	_modifiers.assign(built.modifiers)
	_to = to
	_away = Vector3(to.x - from.x, 0.0, to.z - from.z)
	_away = _away.normalized() if _away.length() > 0.01 else unit.visual_forward()
	_upright = _parts[0].rigid.global_basis
	_hip_height = _parts[0].rigid.global_position.y - unit.global_position.y
	_flight_time = time
	unit.begin_busy()
	unit.died.connect(_on_died)
	flight.finished.connect(_landed)


func _process(_delta: float) -> void:
	if not is_instance_valid(_unit):
		queue_free()
		return
	if not _parts.is_empty():
		RagdollParts.pose(_skeleton, _parts)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_unit) or _parts.is_empty():
		return
	_time += delta
	var hips: RigidBody3D = _parts[0].rigid
	match _state:
		State.FLYING:
			var t: float = smoothstep(0.0, 1.0, clampf(_time / _flight_time, 0.0, 1.0))
			var place: Vector3 = _unit.global_position + Vector3.UP * lerpf(_hip_height, HIPS_LOW, t)
			hips.linear_velocity = ((place - hips.global_position) / delta).limit_length(MAX_SPEED)
			# The top of the body tips back, away from where it is going.
			var lying: Basis = Basis(Vector3.UP.cross(-_away).normalized(), t * PI * 0.5) * _upright
			var turn: Quaternion = (lying * hips.global_basis.inverse()).get_rotation_quaternion()
			var angle: float = turn.get_angle()
			if angle > PI:
				angle -= TAU
			hips.angular_velocity = (turn.get_axis() * angle * TURN_GAIN).limit_length(MAX_TURN) if absf(angle) > 0.001 else Vector3.ZERO
		State.RESTING:
			var off: Vector3 = _to - hips.global_position
			off.y = 0.0
			var level := Vector3(hips.linear_velocity.x, 0.0, hips.linear_velocity.z)
			hips.apply_central_force((off * REST_SPRING - level * REST_DAMP) * hips.mass)
			if _time >= REST_TIME:
				_get_up()


func _landed() -> void:
	if _state != State.FLYING or _parts.is_empty():
		return
	_state = State.RESTING
	_time = 0.0


func _on_died(_dead: Unit) -> void:
	_let_go(false)
	if is_instance_valid(_unit):
		_unit.end_busy()
	queue_free()


## Frees the parts. With `revive`, what they switched off plays again.
func _let_go(revive: bool) -> void:
	for joint in _joints:
		joint.queue_free()
	for part in _parts:
		part.rigid.queue_free()
	_joints.clear()
	_parts.clear()
	if not revive:
		return
	for mixer in _mixers:
		if is_instance_valid(mixer):
			mixer.active = true
	for modifier in _modifiers:
		if is_instance_valid(modifier):
			modifier.active = true


func _get_up() -> void:
	_state = State.STANDING
	var hips_bone: int = _parts[0].bone
	var hips: Transform3D = RagdollParts.bone_world(_skeleton, hips_bone)
	var motion: StringName = &"get_up.back" if hips.basis.z.y > 0.0 else &"get_up.front"
	var animator: UnitAnimator = _unit.animator()
	var clip: String = animator.motion_clip(motion) if animator else ""
	var anim: Animation = animator.animation_player.get_animation(clip) if clip != "" \
			and animator.animation_player.has_animation(clip) else null

	# Lay the unit under its body: turned so the clip lies the way the body
	# does, and placed so the clip's first Hips are where the body's are.
	if anim and anim.has_meta("lie_offset"):
		var head: int = _skeleton.find_bone("Head")
		var along: Vector3 = RagdollParts.bone_world(_skeleton, head).origin - hips.origin if head >= 0 else Vector3.ZERO
		if Vector2(along.x, along.z).length() > 0.05:
			var front: Vector3 = _body.global_basis.z
			var turn: float = atan2(along.x, along.z) - atan2(front.x, front.z) - float(anim.get_meta("lie_heading"))
			_unit.snap_face_direction(_unit.visual_forward().rotated(Vector3.UP, turn))
		var offset: Vector3 = _body.global_basis.orthonormalized() * (anim.get_meta("lie_offset") as Vector3)
		_unit.global_position = Vector3(hips.origin.x - offset.x, _to.y, hips.origin.z - offset.z)
		_skeleton.force_update_all_bone_transforms()
		RagdollParts.pose(_skeleton, _parts)

	var blend := PoseBlend.new()
	for bone in _skeleton.get_bone_count():
		blend.from.append(_skeleton.get_bone_pose(bone))
	blend.time = BLEND_TIME
	_let_go(true)
	_skeleton.add_child(blend)

	var length: float = BLEND_TIME
	if animator and animator.play_motion(motion) and anim:
		length = anim.length
	var stand: Tween = create_tween()
	stand.tween_interval(length * 0.3)
	stand.tween_property(_unit, "global_position", _to, length * 0.5)
	stand.tween_interval(length * 0.2)
	stand.tween_callback(func() -> void:
		if is_instance_valid(_unit):
			_unit.died.disconnect(_on_died)
			_unit.end_busy()
		queue_free())


## Blends every bone from a held pose into whatever plays, then frees.
class PoseBlend extends SkeletonModifier3D:
	var from: Array[Transform3D] = []
	var time: float = 0.4
	var _since: float = 0.0

	func _process(delta: float) -> void:
		_since += delta
		if _since >= time:
			queue_free()

	func _process_modification() -> void:
		var skeleton: Skeleton3D = get_skeleton()
		if skeleton == null:
			return
		var weight: float = smoothstep(0.0, 1.0, _since / time)
		for bone in mini(from.size(), skeleton.get_bone_count()):
			skeleton.set_bone_pose(bone, from[bone].interpolate_with(skeleton.get_bone_pose(bone), weight))
