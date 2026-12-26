## The harpy's own idle: a bird of prey's crouch. Low on bent legs, left foot forward, both claws up before her; the body breathes and shifts while the
## head hangs still in the air and turns in quick flicks. Built on her skeleton as a clip that loops. Model space: y up, she faces +z, her left is +x.
extends RefCounted

const SECONDS := 8.0
const FINGERS := ["Index", "Middle", "Ring", "Little"]

# the pose
const LOW := 0.185 # hips below standing, m
const HIPS_AT := Vector3(0.0, 0.0, 0.0)
const FEET := {"Left": [Vector3(0.175, 0.0, 0.25), 4.0], "Right": [Vector3(-0.215, 0.0, -0.17), -24.0]} # the ball of the foot, turned out by
const WRISTS := {"Left": Vector3(0.050, -0.160, 0.335), "Right": Vector3(-0.035, -0.100, 0.270)} # from the shoulder joint
const ELBOWS := {"Left": Vector3(0.45, -0.95, -0.30), "Right": Vector3(-0.55, -0.90, -0.40)} # the way they point
const HANDS := {"Left": [Vector3(-0.12, 0.42, 1.0), Vector3(-0.30, -0.85, 0.45)], "Right": [Vector3(0.18, 0.62, 1.0), Vector3(0.34, -0.75, 0.55)]} # fingers point, palm faces
# the head's looks: from second, yaw, pitch, tilt
const LOOKS := [[0.0, 0.0, 2.0, 0.0], [2.2, 12.0, 1.0, -2.0], [5.1, -9.0, 3.5, 4.0], [7.3, 0.0, 2.0, 0.0]]

var _sk: Skeleton3D
var _base: Array[Transform3D] = []


## The skeleton stands in the ordinary idle with her feet flat; that is where hands, toes and spine start from.
func build(sk: Skeleton3D, path: String) -> Animation:
	_sk = sk
	for i in sk.get_bone_count():
		_base.append(sk.get_bone_pose(i))
	var frames := int(SECONDS * 30.0)
	var clip := Animation.new()
	clip.length = SECONDS
	clip.loop_mode = Animation.LOOP_LINEAR
	var tracks := {}
	for i in sk.get_bone_count():
		var b := sk.get_bone_name(i)
		if b.contains("Twist") or b.ends_with("Half") or b.ends_with("Tip"):
			continue
		tracks[i] = clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(tracks[i], NodePath(path + ":" + b))
	var hips := sk.find_bone("Hips")
	var at := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(at, NodePath(path + ":Hips"))
	var planted := {}
	for side: String in FEET:
		planted[side] = [_at(side + "Foot"), _at(side + "Toes"), _at(side + "UpperLeg"), _at(side + "LowerLeg")]
	var head := _at("Head").basis.orthonormalized()
	var last := {}
	for f in frames + 1:
		_pose(float(f % frames) / 30.0, planted, head)
		for i: int in tracks:
			var q := sk.get_bone_pose_rotation(i)
			if last.has(i) and q.dot(last[i]) < 0.0:
				q = -q
			last[i] = q
			clip.rotation_track_insert_key(tracks[i], f / 30.0, q)
		clip.position_track_insert_key(at, f / 30.0, sk.get_bone_pose_position(hips) / sk.motion_scale)
	for i in sk.get_bone_count():
		sk.set_bone_pose(i, _base[i])
	return clip


func _wave(t: float, times: float, late := 0.0) -> float:
	return sin(TAU * (t * times / SECONDS - late))


func _pose(t: float, planted: Dictionary, head: Basis) -> void:
	for i in _sk.get_bone_count():
		_sk.set_bone_pose(i, _base[i])
	var breath := _wave(t, 3.0)
	var sway := _wave(t, 1.0, 0.1)
	var hips := _sk.find_bone("Hips")
	_sk.set_bone_pose_position(hips, _base[hips].origin + HIPS_AT + Vector3(0.018 * sway, -LOW + 0.006 * breath - 0.010 * _wave(t, 2.0, 0.2), 0.016 * _wave(t, 1.0, 0.33)))
	_give("Hips", Vector3(19.0, -16.0 + 1.5 * sway, 1.2 * sway))
	_give("Spine", Vector3(9.0 + 0.5 * breath, 4.0, 0.0))
	_give("Chest", Vector3(5.0 - 0.8 * breath, 5.0, -0.8 * sway))
	_give("UpperChest", Vector3(2.0 - 1.3 * _wave(t, 3.0, 0.04), 4.0, -0.8 * sway))
	for side: String in FEET:
		var out := 1.0 if side == "Left" else -1.0
		_give(side + "Shoulder", Vector3(0.0, -out * 9.0, out * (2.0 + 1.0 * breath)))
		_leg(side, planted[side])
		_arm(side, t)
	_give("Neck", Vector3(-7.0, 0.0, 0.0))
	var look := _looks(t)
	_give("Neck", Vector3(-8.0 + look.x * 0.3, look.y * 0.35, look.z * 0.3))
	_face("Head", Basis.from_euler(Vector3(deg_to_rad(look.x), deg_to_rad(look.y), deg_to_rad(look.z))) * head)


## Where she looks: held, then there within a tenth of a second or so, a touch too far and back.
func _looks(t: float) -> Vector3:
	var now := Vector3(LOOKS[0][2], LOOKS[0][1], LOOKS[0][3])
	for k in range(1, LOOKS.size()):
		var x := (t - float(LOOKS[k][0])) / 0.2
		if x > 0.0:
			var to := Vector3(LOOKS[k][2], LOOKS[k][1], LOOKS[k][3])
			now = now.lerp(to, 1.0 if x > 4.0 else smoothstep(0.0, 1.0, x) + 0.03 * sin(clampf(x - 0.7, 0.0, PI)) )
	return now


func _leg(side: String, was: Array) -> void:
	var foot: Array = FEET[side]
	var turn := Basis(Vector3.UP, deg_to_rad(foot[1]))
	var ball: Vector3 = foot[0] + Vector3(0, was[1].origin.y, 0)
	var ankle: Vector3 = ball + turn * (was[0].origin - was[1].origin)
	_reach(side + "UpperLeg", side + "LowerLeg", side + "Foot", ankle, turn * Vector3(0.05 * signf(foot[0].x), 0.0, 1.0))
	_face(side + "Foot", turn * was[0].basis.orthonormalized())
	_face(side + "Toes", turn * was[1].basis.orthonormalized())


func _arm(side: String, t: float) -> void:
	var out := 1.0 if side == "Left" else -1.0
	var late := 0.10 if side == "Left" else 0.17
	var drift := Vector3(0.006 * out * _wave(t, 1.0, late), 0.010 * _wave(t, 3.0, late), 0.010 * _wave(t, 2.0, late))
	_reach(side + "UpperArm", side + "LowerArm", side + "Hand", _at(side + "UpperArm").origin + WRISTS[side] + drift, ELBOWS[side])
	# the hand: its line and its palm, then each finger hooked
	var wrist := _at(side + "Hand")
	var line := (_at(side + "MiddleProximal").origin - wrist.origin).normalized()
	var across := (_at(side + "IndexProximal").origin - _at(side + "LittleProximal").origin).normalized()
	var palm := _palm(line, across, out)
	var to_line: Vector3 = (HANDS[side][0] + Vector3(0, 0.05 * _wave(t, 2.0, late + 0.1), 0)).normalized()
	_face(side + "Hand", _frame(to_line, HANDS[side][1]) * _frame(line, palm).inverse() * wrist.basis.orthonormalized())
	line = (_at(side + "MiddleProximal").origin - wrist.origin).normalized()
	across = (_at(side + "IndexProximal").origin - _at(side + "LittleProximal").origin).normalized()
	palm = _palm(line, across, out)
	var curl := line.cross(palm).normalized()
	var spread := line.cross(across).normalized()
	var grip := smoothstep(0.0, 0.35, t - (2.2 if side == "Left" else 5.0)) * (1.0 - smoothstep(0.0, 0.7, t - (2.75 if side == "Left" else 5.6)))
	for k in 4:
		var f: String = side + FINGERS[k]
		var ripple := 3.0 * _wave(t, 2.0, 0.06 * k + late)
		_spin(f + "Proximal", spread, [14.0, 4.0, -7.0, -19.0][k] * (1.0 - 0.5 * grip))
		_spin(f + "Proximal", curl, -26.0 + 2.0 * k + ripple + 26.0 * grip)
		_spin(f + "Intermediate", curl, 36.0 + ripple + 14.0 * grip)
		_spin(f + "Distal", curl, 30.0 + 10.0 * grip)
	_spin(side + "ThumbProximal", curl, 14.0 + 12.0 * grip)
	_spin(side + "ThumbDistal", curl, 22.0 + 10.0 * grip)


func _palm(line: Vector3, across: Vector3, out: float) -> Vector3:
	return (line.cross(across) * out).normalized()


func _at(bone: String) -> Transform3D:
	return _sk.get_bone_global_pose(_sk.find_bone(bone))


func _frame(a: Vector3, b: Vector3) -> Basis:
	var x := a.normalized()
	var z := x.cross(b).normalized()
	return Basis(x, z.cross(x), z)


## Sets how a bone stands in model space.
func _face(bone: String, to: Basis) -> void:
	var i := _sk.find_bone(bone)
	var over := _sk.get_bone_parent(i)
	var up := _sk.get_bone_global_pose(over).basis.orthonormalized() if over >= 0 else Basis()
	_sk.set_bone_pose_rotation(i, (up.inverse() * to).get_rotation_quaternion())


func _spin(bone: String, axis: Vector3, degrees: float) -> void:
	_face(bone, Basis(axis, deg_to_rad(degrees)) * _at(bone).basis.orthonormalized())


func _give(bone: String, by: Vector3) -> void:
	_face(bone, Basis.from_euler(by * PI / 180.0) * _at(bone).basis.orthonormalized())


## Two bones to a point, the joint between them pointing towards `pole`.
func _reach(a: String, b: String, c: String, to: Vector3, pole: Vector3) -> void:
	var pa := _at(a).origin
	var pb := _at(b).origin
	var pc := _at(c).origin
	var l1 := pa.distance_to(pb)
	var l2 := pb.distance_to(pc)
	var way := to - pa
	var d := clampf(way.length(), 0.05, (l1 + l2) * 0.995)
	way = way.normalized()
	var side := (pole - way * pole.dot(way)).normalized()
	var along := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var joint := pa + way * along + side * sqrt(maxf(l1 * l1 - along * along, 0.0))
	var end := pa + way * d
	var n0 := (pb - pa).cross(pc - pb)
	var n1 := (joint - pa).cross(end - joint)
	var low := _at(b).basis.orthonormalized()
	_face(a, _frame(joint - pa, n1) * _frame(pb - pa, n0).inverse() * _at(a).basis.orthonormalized())
	_face(b, _frame(end - joint, n1) * _frame(pc - pb, n0).inverse() * low)
