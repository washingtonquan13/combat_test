extends RefCounted
## Tells the hair shader about the wind: a handful of numbers for each person, each physics tick. hair_wind.gd calls blow() with the wind it
## gives the springs; the shader does the rest for every strand. And, once body is set, where the bones of the body are against the head, so
## that the shader can keep the hair out of skin and shirt.

const CATCH := 0.02 # as hair_wind.gd
const MOST := 3.0
const LATE := 0.16 # seconds the slowest hairs are behind
const FOLLOW := 0.22 # seconds a turn of the head takes to reach the tips
const MOST_TURN := 0.6
## The middle of the head in the hair's space. hair_moves.gdshaderinc has it too.
const MIDDLE := Vector3(0.0, 0.0, -0.025)

const CARRY := {neck = "Neck", chest = "UpperChest", left_shoulder = "LeftShoulder", right_shoulder = "RightShoulder",
		left_arm = "LeftUpperArm", right_arm = "RightUpperArm"}

var parts: Array[GeometryInstance3D] = []
## The same for hair swung by guides: hair_guides.gd's material.
var guides: ShaderMaterial
## The body's skeleton, and where the hair sits under its head bone (hair_body.gd under_head).
var body: Skeleton3D
var under_head := Transform3D.IDENTITY
var _bones := PackedInt32Array()
var _from_rest: Array[Transform3D] = []
var _told := {}
var _now := Vector3.ZERO
var _late := Vector3.ZERO
var _clock := 0.0
var _heading := INF
var _behind := 0.0


func blow(hair: Node3D, wind: Vector3, catches: float, delta: float) -> void:
	var speed := wind.length()
	var push := Vector3.ZERO
	if speed > 0.05:
		push = hair.global_basis.orthonormalized().inverse() * wind / speed * minf(MOST, CATCH * speed * speed) * catches
	_now = _now.lerp(push, 1.0 - exp(-delta / 0.04))
	_late = _late.lerp(_now, 1.0 - exp(-delta / LATE))
	if _now.length_squared() + _late.length_squared() < 1e-5:
		_now = Vector3.ZERO
		_late = Vector3.ZERO
	_clock += delta * (3.0 + speed * 1.1) # runs on with the wind, so a change of speed never jumps
	var heading := atan2(hair.global_basis.z.x, hair.global_basis.z.z)
	if _heading != INF:
		_behind -= wrapf(heading - _heading, -PI, PI)
	_heading = heading
	_behind = clampf(_behind * exp(-delta / FOLLOW), -MOST_TURN, MOST_TURN)
	if absf(_behind) < 0.0005:
		_behind = 0.0
	var beat := Vector4(_clock, minf(0.35 * _now.length(), 0.45), _behind, 0.0)
	_say("wind_now", _now)
	_say("wind_late", _late)
	_say("wind_beat", beat)


## Call once, after body and under_head are set, with the turn from the hair's space to each bone's as the person stood when the volumes were
## made (hair_body.gd to_bone). The bones are read when the skeleton has them ready, with all that moves them.
func follow(stands: Dictionary) -> void:
	for named: String in CARRY:
		_bones.append(body.find_bone(CARRY[named]))
		_from_rest.append(stands[CARRY[named]])
	body.skeleton_updated.connect(_hold)
	_hold()


func _hold() -> void:
	if parts.is_empty() or not parts[0].is_visible_in_tree():
		return
	var back := (body.get_bone_global_pose(body.find_bone("Head")) * under_head).affine_inverse()
	var i := 0
	for named: String in CARRY:
		var now := back * body.get_bone_global_pose(_bones[i]) * _from_rest[i]
		i += 1
		if _told.has(named) and now.is_equal_approx(_told[named]):
			continue
		_told[named] = now
		var turn := now.basis.get_rotation_quaternion()
		_say(named + "_turn", Vector4(turn.x, turn.y, turn.z, turn.w))
		_say(named + "_at", now.origin)


func _say(what: String, value: Variant) -> void:
	for part in parts:
		part.set_instance_shader_parameter(what, value)
	if guides:
		guides.set_shader_parameter(what, value)


## Air does not go through a head but round it. Of a push on a lock that grows at home and hangs at place: what goes into the head turns
## aside, to the lock's own side when it has no other; past the widest point it goes straight on, and hair in front of the head, away
## from the wind, is in its lee. pressed: how much of a wind straight onto where the lock grows only holds it there.
## The same as round_head in tools/body_lab/godot/hair_moves.gdshaderinc.
static func round_head(push: Vector3, home: Vector3, place: Vector3, pressed := 0.0) -> Vector3:
	var hard := Vector2(push.x, push.z).length()
	if hard < 0.001:
		return push
	var out := Vector3(place.x - MIDDLE.x, 0.0, place.z - MIDDLE.z).normalized()
	var from := Vector3(home.x - MIDDLE.x, 0.0, home.z - MIDDLE.z).normalized()
	var into := maxf(-push.dot(out), 0.0)
	var along := Vector3(out.z, 0.0, -out.x)
	var own := signf(home.x) * (1.0 if out.z > 0.0 else -1.0) # along points to her left in front of the head and to her right behind it
	var side := clampf(push.dot(along) / hard * 1.3 + own * 0.6, -1.0, 1.0)
	var met := push.dot(from) / hard
	var lee := smoothstep(0.35, 0.95, met)
	var past := maxf(push.dot(out), 0.0)
	return (push + out * into + along * side * into * 0.7 + Vector3(signf(home.x) * past * 0.3, 0.0, 0.0)) * (1.0 - 0.6 * lee) * (1.0 - pressed * smoothstep(0.2, 0.95, -met))
