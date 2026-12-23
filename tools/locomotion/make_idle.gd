extends RefCounted
## The people's idle, finished on their own (Vitruvian) skeleton. The body's stance and sway are Mixamo's Standing Idle
## (takes/mixamo.glb), which moves the arms and little else: its fingers are nearly flat, its thumbs and fingertips never move and
## its wrists stick out. This keeps the stance and gives every joint something to do:
##   hands      hang in line with the forearm, palm to the thigh, fingers curled as a resting hand's are: more from index to little
##   fingers    drift slowly, each a little after its neighbour, and once a round one hand closes and lets go
##   breath     three to a round, drawn in faster than let out: chest, then collarbones; the arms ride on them, the head stays still
##   weight     settles from one leg to the other and back; feet stay put (the legs are solved to them), toes press on the loaded side
##   head       turns a little ahead of each settling
## Two rounds of the take make one of these, so the hands do not repeat with the arms.
## Made on the hero's skeleton, whose proportions the feet are solved for; the hands clear the trousers of all six people.
## Written into the clip once, by land_mixamo.gd; nothing here runs in the game.

const FPS := 30.0
const ROUNDS := 2
const FINGERS := ["Index", "Middle", "Ring", "Little"]
const JOINTS := ["Proximal", "Intermediate", "Distal"]
## Degrees each finger is bent at rest, knuckle to tip, and how far it stands from the middle one.
const CURL := {"Index": [11.0, 21.0, 10.0], "Middle": [17.0, 27.0, 13.0], "Ring": [21.0, 31.0, 15.0], "Little": [23.0, 29.0, 15.0]}
const SPREAD := {"Index": 3.0, "Middle": 0.0, "Ring": -2.0, "Little": -5.0}
## The thumb's own joints, and where it points from the wrist: along the fingers, to its side, into the palm.
const THUMB := [0.0, 10.0, 16.0]
const THUMB_AIM := Vector3(0.84, 0.44, 0.32)
const PALM_BACK := 22.0 # degrees the palms are turned back from facing the thigh
const WRIST := 4.0 # degrees the hand falls toward the palm from the forearm's line
const ARM_OUT := {"Left": 12.3, "Right": 9.0} # degrees the upper arms stand off the vertical, seen from the front
const ARM_FORE := {"Left": -3.0, "Right": 1.0} # and ahead of it, seen from the side
const ELBOW := {"Left": 17.0, "Right": 21.0} # degrees the elbows are bent
const LEVEL := 0.75 # how much of the difference between the shoulders is taken out
const SETTLE := 0.012 # metres the hips go to each side

var _s: Skeleton3D
var _length: float


func make(skeleton: Skeleton3D, take: Animation) -> Animation:
	assert(skeleton.is_inside_tree(), "a skeleton outside the tree does not work out its poses")
	_s = skeleton
	_length = take.length * ROUNDS
	var out := Animation.new()
	out.length = _length
	out.step = 1.0 / FPS
	out.loop_mode = Animation.LOOP_LINEAR
	var bones: Array[int] = []
	for i in _s.get_bone_count():
		var name := String(_s.get_bone_name(i))
		if SkeletonProfileHumanoid.new().find_bone(name) >= 0:
			bones.append(i)
	var track := {}
	for i in bones:
		track[i] = out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(track[i], NodePath("%%GeneralSkeleton:%s" % _s.get_bone_name(i)))
	var hips := _s.find_bone("Hips")
	var at := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(at, NodePath("%GeneralSkeleton:Hips"))
	var last := {}
	var frames := roundi(_length * FPS)
	for f in frames + 1:
		_pose(take, f / FPS if f < frames else 0.0)
		for i in bones:
			var q := _s.get_bone_pose_rotation(i).normalized()
			if last.has(i) and q.dot(last[i]) < 0.0:
				q = -q
			last[i] = q
			out.rotation_track_insert_key(track[i], f / FPS, q)
		out.position_track_insert_key(at, f / FPS, _s.get_bone_pose_position(hips) / _s.motion_scale)
	_s.reset_bone_poses()
	return out


func _pose(take: Animation, t: float) -> void:
	_s.reset_bone_poses()
	for k in take.get_track_count():
		var bone := _s.find_bone(take.track_get_path(k).get_concatenated_subnames())
		if bone < 0:
			continue
		var when := fmod(t, take.length)
		if take.track_get_type(k) == Animation.TYPE_ROTATION_3D:
			_s.set_bone_pose_rotation(bone, take.rotation_track_interpolate(k, when))
		elif take.track_get_type(k) == Animation.TYPE_POSITION_3D and _s.get_bone_name(bone) == "Hips":
			_s.set_bone_pose_position(bone, take.position_track_interpolate(k, when) * _s.motion_scale)

	# Weight: moving holds, not a wave. +1 is over the left foot.
	var side := _held(t, [0.0, -1.0, 3.6, -0.86, 4.9, 0.75, 9.3, 0.62, 10.7, -1.0])
	var turn := _held(t, [0.0, 0.0, 2.9, -0.3, 4.1, 1.0, 8.2, 0.8, 9.6, -0.6, 11.0, 0.0])
	var feet := {}
	for s: String in ["Left", "Right"]:
		feet[s] = _at(s + "Foot")
	var hips := _s.find_bone("Hips")
	_s.set_bone_pose_position(hips, _s.get_bone_pose_position(hips) + Vector3(side * SETTLE, -0.002 * (1.0 - side * side), 0.0))
	_turn("Hips", Vector3.BACK, side * 0.9) # the loaded hip rises
	_turn("Spine", Vector3.BACK, -side * 0.7)
	_turn("Chest", Vector3.BACK, -side * 0.6)
	_turn("Chest", Vector3.UP, turn * 0.6)

	# The take holds one shoulder well above the other: brought most of the way level.
	var left := _at("LeftShoulder").basis.orthonormalized()
	var right := _at("RightShoulder").basis.orthonormalized()
	var over := Vector3(-1.0, 1.0, 1.0)
	var both := (left.y + right.y * over).normalized()
	_face("LeftShoulder", Basis(Quaternion(left.y, left.y.slerp(both, LEVEL))) * left)
	_face("RightShoulder", Basis(Quaternion(right.y, right.y.slerp(both * over, LEVEL))) * right)

	# Breath. The head keeps the world turn it had.
	var head := _at("Head").basis
	var air := _breath(t)
	_turn("Spine", Vector3.RIGHT, -0.35 * air)
	_turn("Chest", Vector3.RIGHT, -0.9 * air)
	_turn("UpperChest", Vector3.RIGHT, -0.8 * air)
	_turn("Neck", Vector3.RIGHT, 1.2 * air)
	var late := _breath(t - 0.18)
	_turn("LeftShoulder", Vector3.BACK, 1.5 * late)
	_turn("RightShoulder", Vector3.BACK, -1.5 * late)
	_turn("LeftShoulder", Vector3.UP, 0.7 * late)
	_turn("RightShoulder", Vector3.UP, -0.7 * late)
	_turn("Neck", Vector3.UP, 1.0 * turn)
	_face("Head", Basis(Vector3.UP, deg_to_rad(2.6 * turn)) * Basis(Vector3.RIGHT, deg_to_rad(0.5 * _drift(t, 3))) * Basis(Vector3.BACK, deg_to_rad(-0.8 * side)) * head)

	for s: String in ["Left", "Right"]:
		_leg(s, feet[s])
		_turn(s + "Toes", Vector3.RIGHT, 1.2 * maxf(0.0, side if s == "Left" else -side))
		_arm(s, t, side, air)
		_hand(s, t)


## A hanging arm: the take's own small swing about its mean is kept; how it hangs is ours.
func _arm(s: String, t: float, side: float, air: float) -> void:
	var out := 1.0 if s == "Left" else -1.0
	var lag := 0.0 if s == "Left" else 5.0
	var wide: float = ARM_OUT[s] + 0.5 * air + 0.5 * _drift(t, 1 + lag) + side * out * 0.8 # out of the way of the hip that comes toward it
	var fore: float = ARM_FORE[s] + 0.8 * _drift(t, 2 + lag)
	var down := Vector3(out * tan(deg_to_rad(wide)), -1.0, tan(deg_to_rad(fore))).normalized()
	var bend: float = deg_to_rad(ELBOW[s] + 1.0 * _drift(t - 0.25, 2 + lag) - 0.6 * air)
	# The elbow bends forward and a little in, about an axis square to the arm.
	var ahead := Vector3(-out * 0.2, 0.0, 1.0)
	ahead = (ahead - down * ahead.dot(down)).normalized()
	var fall := (down * cos(bend) + ahead * sin(bend)).normalized()
	# Bone axes as Godot's T-pose has them: y along the bone, x the elbow's hinge.
	_lay(s + "UpperArm", down, ahead)
	_lay(s + "LowerArm", fall, ahead)


## A bone along `y`, the side that faces forward in the T-pose with arms hanging turned to `front`.
func _lay(bone: String, y: Vector3, front: Vector3) -> void:
	var rest := _s.get_bone_global_rest(_s.find_bone(bone)).basis.orthonormalized()
	var z := (front - y * front.dot(y)).normalized()
	var from := Basis(rest.y, Vector3.BACK, rest.y.cross(Vector3.BACK)).orthonormalized()
	var to := Basis(y, z, y.cross(z)).orthonormalized()
	_face(bone, to * from.inverse() * rest)


func _hand(s: String, t: float) -> void:
	var out := 1.0 if s == "Left" else -1.0
	var lag := 0.0 if s == "Left" else 7.0
	var arm := _at(s + "LowerArm").basis.orthonormalized()
	var along := (arm.y + Vector3.DOWN * 0.25).normalized() # a loose hand hangs
	var palm := Vector3(-out, 0.0, 0.0).rotated(Vector3.UP, -out * deg_to_rad(PALM_BACK + 1.5 * _drift(t, 4 + lag)))
	palm = (palm - along * palm.dot(along)).normalized()
	along = along.rotated(along.cross(palm).normalized(), deg_to_rad(WRIST + 1.2 * _drift(t - 0.3, 3 + lag)))
	palm = (palm - along * palm.dot(along)).normalized()
	# The hand's axes in the T-pose: y to the fingers, z out of the palm.
	_face(s + "Hand", Basis(along.cross(palm), along, palm).orthonormalized())
	var close := _held(t, [0.0, 0.0, 6.2, 0.0, 6.9, 1.0, 7.5, 0.8, 8.8, 0.0]) if s == "Right" else _held(t, [0.0, 0.0, 1.4, 0.0, 2.2, 0.6, 3.8, 0.0])
	for i in 4:
		var f: String = FINGERS[i]
		var own := _drift(t - 0.12 * (3 - i), 2 + i + lag)
		var shut: float = close
		if close > 0.0: # little finger first
			var late := t - 0.09 * (3 - i)
			shut = _held(late, [0.0, 0.0, 6.2, 0.0, 6.9, 1.0, 7.5, 0.8, 8.8, 0.0]) if s == "Right" else _held(late, [0.0, 0.0, 1.4, 0.0, 2.2, 0.6, 3.8, 0.0])
		for j in 3:
			var bent: float = CURL[f][j] * (1.0 if s == "Left" else 1.12) + [1.6, 2.4, 1.2][j] * own + [7.0, 12.0, 6.0][j] * shut
			var q := Quaternion(Vector3.RIGHT, deg_to_rad(bent))
			if j == 0:
				q = Quaternion(Vector3.BACK, deg_to_rad(SPREAD[f] * out)) * q
			_s.set_bone_pose_rotation(_s.find_bone(s + f + JOINTS[j]), q)
	var hand := _at(s + "Hand").basis.orthonormalized()
	var to_side := -hand.x if s == "Left" else hand.x
	var aim := (hand.y * THUMB_AIM.x + to_side * THUMB_AIM.y + hand.z * THUMB_AIM.z).normalized()
	aim = aim.rotated(hand.y, deg_to_rad(1.8 * _drift(t, 6 + lag)))
	var root := _s.find_bone(s + "ThumbMetacarpal")
	_s.reset_bone_pose(root)
	var was := _at(s + "ThumbMetacarpal").basis.orthonormalized()
	_face(s + "ThumbMetacarpal", Basis(Quaternion(was.y, aim)) * was)
	for j in [1, 2]:
		_s.set_bone_pose_rotation(_s.find_bone(s + "Thumb" + ["", "Proximal", "Distal"][j]),
				Quaternion(Vector3.RIGHT, deg_to_rad(THUMB[j] + 1.8 * _drift(t, 3 + j + lag) + 5.0 * close)))


## The leg solved back to where its foot stood.
func _leg(s: String, foot: Transform3D) -> void:
	var hip := _at(s + "UpperLeg")
	var knee := _at(s + "LowerLeg")
	var a := hip.origin.distance_to(knee.origin)
	var b := knee.origin.distance_to(_at(s + "Foot").origin)
	var to := foot.origin - hip.origin
	var d := minf(to.length(), a + b - 0.0005)
	var pole := knee.origin - hip.origin
	var axis := to.cross(pole).normalized()
	var bend := acos(clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0))
	var thigh := to.normalized().rotated(axis, bend)
	_face(s + "UpperLeg", Basis(Quaternion(pole.normalized(), thigh)) * hip.basis)
	knee = _at(s + "LowerLeg")
	var shin := (_at(s + "Foot").origin - knee.origin).normalized()
	_face(s + "LowerLeg", Basis(Quaternion(shin, (foot.origin - knee.origin).normalized())) * knee.basis)
	_face(s + "Foot", foot.basis)


func _at(bone: String) -> Transform3D:
	return _s.get_bone_global_pose(_s.find_bone(bone))


## Sets a bone's turn in the skeleton's space.
func _face(bone: String, to: Basis) -> void:
	var i := _s.find_bone(bone)
	var up := _s.get_bone_parent(i)
	var over := _s.get_bone_global_pose(up).basis.orthonormalized() if up >= 0 else Basis.IDENTITY
	_s.set_bone_pose_rotation(i, (over.inverse() * to.orthonormalized()).get_rotation_quaternion())


func _turn(bone: String, axis: Vector3, degrees: float) -> void:
	_face(bone, Basis(axis, deg_to_rad(degrees)) * _at(bone).basis)


## A value eased from key to key ([seconds, value, ...]) and round again.
func _held(t: float, keys: Array) -> float:
	t = fposmod(t, _length)
	var n := keys.size() / 2
	for i in n:
		var a: float = keys[2 * i]
		var b: float = keys[2 * i + 2] if i < n - 1 else _length
		if t <= b:
			return lerpf(keys[2 * i + 1], keys[(2 * i + 3) % (2 * n)], smoothstep(0.0, 1.0, (t - a) / (b - a)))
	return keys[1]


## 0 empty, 1 full: in over two fifths of a breath, out over the rest, with a rest at the bottom.
func _breath(t: float) -> float:
	var x := fposmod(t / (_length / 3.0), 1.0)
	return smoothstep(0.0, 0.4, x) if x < 0.4 else 1.0 - smoothstep(0.42, 0.92, x)


## Slow uneven drift between about -1 and 1 that comes round with the clip; `seed` makes it another's.
func _drift(t: float, seed: float) -> float:
	var x := TAU * t / _length
	return 0.55 * sin(x + seed * 2.4) + 0.3 * sin(2.0 * x + seed * 4.1) + 0.2 * sin(3.0 * x + seed * 1.3)
