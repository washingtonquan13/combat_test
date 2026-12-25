class_name SkirtSwing
extends SkeletonModifier3D
## Moves a stiff padded skirt with the legs beneath it: twelve flaps round the hips, each a chain of two or three bones hinged
## below the belt. Comes with a coat (tools/body_lab/godot/bake_outfit.gd puts it in the coat's scene) and goes with it; the
## bones it needs it adds itself. VitruvianBody keeps it after everything that poses hips and thighs.
##
## 1. Every flap hangs at its own angle, a little toward the ground when the hips tip.
## 2. The thighs, as rows of balls, say how far out each flap must be to clear them this very frame. That is worked out,
##    not simulated, so no leg can get through however fast it moves.
## 3. Neighbouring flaps lift each other, for padding does not fold; the open split in front parts them.
## 4. A flap goes out with the leg at once and comes back on a damped spring, solved exactly for the step, so it is the
##    same at every frame rate.
## 5. Beside the split a flap carries a wing: a narrow strip along the edge, one bone for each of the flap's own.
##    Standing it lies flat with the flap. When the flap lies on a lifted thigh the wing folds down round the thigh's edge.
##
## It goes on when a body falls or lies dead, when everything else that moves bones stops: the skirt then lies as the legs do.
## A skirt at rest over legs at rest costs nothing.
##
## The same sums as reports/body_lab/clothes/padded/gambeson_split/scripts/skirt_bones.gd, where they are measured.

## How fast a lifted flap falls back (1/s).
const RETURN := 9.0
## How much of the hips' tilt the flap makes good, hanging by its weight. 1 = a rag, 0 = a board.
const HANG := 0.95
## How much less than its neighbours a flap may be lifted (radians), hinge and lower half.
const STEP := 1.5
## The same between two flaps in front, which lie on the thigh as one piece.
const STEP_FRONT := 0.35
## A leg that touches only the lower half lifts the hinge by this much of what a stiff board would need.
const BOARD := 0.75
## A leg that touches this near the hinge moves the hinge instead of turning the flap (m).
const NEAR := 0.06
## How much of the upper half's lift the lower half keeps when nothing holds it up.
const BEND := 0.2
## A leg coming from the side begins to lift a flap this much sooner than it touches: padding is lifted by its neighbour's edge.
const WIDER := 1.4
## The most a hinge gives way (m).
const GIVE := 0.06
## The most a wing folds down round the thigh, out of the plane of its flap (radians).
const FOLD := 1.1
## The share of it each bone takes, from the belt down: near the belt the split stays as closed as it can.
const FOLDS: Array[float] = [0.3, 0.75, 0.8]
## From this far off the camera (m), the skirt is worked out only every so many frames and holds its shape between them. The
## step is solved for the time that has passed, so it falls just as fast.
const RATES: Array[Vector2] = [Vector2(12.0, 3.0), Vector2(30.0, 10.0)]

## What skirt_split.py wrote about this skirt on this person: its bones, its flaps and how thick the legs are. Shared.
@export var plan: Dictionary = {}


class Flap:
	var bones: Array[int] = []
	var at: Vector3
	var out: Vector3
	var side: Vector3
	## For each bone down the flap: its angle as made, the least one, its length, and how much flap hangs below it.
	var rest: PackedFloat64Array
	var least: PackedFloat64Array
	var length: PackedFloat64Array
	var beyond: PackedFloat64Array
	var joints: Array[Vector3] = []
	## Where its bones stand in the lists of angles.
	var base: int
	var wing: Wing
	var half: float
	## The open split lies between this flap and the next.
	var parted: bool
	## How much less than the next one it may be lifted.
	var step: float
	## Where the hinge is and how the flap is turned, seen from the hips' bone.
	var place: Vector3
	var turned: Quaternion
	var give: float
	## How much thinner each ball counts for this flap than it is, so that the resting skirt is left as it was made.
	var shrunk: PackedFloat64Array
	## Its own stretch of the lists below.
	var first: int
	var last: int


class Wing:
	var bones: Array[int] = []
	var at: Array[Vector3] = []
	var turn: Array[Vector3] = []
	var across: Array[Vector3] = []
	var out: Array[Vector3] = []
	var middle: PackedFloat64Array
	var flat: PackedFloat64Array
	var width: PackedFloat64Array
	## The leg on its own side.
	var leg: int
	var base: int


var _flaps: Array[Flap] = []
var _legs: Array[int] = []
var _rows: Array[PackedVector3Array] = []
## On which side of the body each leg is made (+ = left).
var _sides: Array[float] = []
var _binds: Array[Basis] = []
var _hips := -1
var _hips_into: Transform3D
var _hips_turn: Quaternion
## One entry for each ball that may touch a flap, flap after flap: out and down from its hinge, how thick there, thicker
## when it comes from the side, and how much it counts.
var _xs := PackedFloat64Array()
var _ys := PackedFloat64Array()
var _full := PackedFloat64Array()
var _wide := PackedFloat64Array()
var _share := PackedFloat64Array()
var _ends: Array[int] = []
var _levels := 0
## How thick each ball of the legs is in sixteen directions, from the front round by the left. A thigh is deeper than wide,
## and a leg turned on its axis shows a flap another side.
var _round: Array[PackedFloat64Array] = []
var _turned_back: Array[Basis] = []
var _along: Array[Vector3] = []
var _reach := 0.0
## A ball that touches this far below the hem still counts in full: between two balls the thigh would else come out at the hem.
var _past := 0.0
var _thickest := 0.0
var _hang := PackedFloat64Array()
var _angle := PackedFloat64Array()
var _speed := PackedFloat64Array()
var _started := false
var _passed := 0.0
var _count := 0
## The hips and legs it was last worked out for.
var _pose: Array[Transform3D] = []


func _ready() -> void:
	var skeleton := get_skeleton()
	for b: Dictionary in plan.bones:
		if skeleton.find_bone(b.name) < 0: # they stay when the coat goes: a skeleton cannot lose single bones
			_add_bone(skeleton, b)
	_past = plan.past
	_hips = skeleton.find_bone(plan.parent)
	_hips_into = _transform(plan.bind[plan.parent]).affine_inverse()
	_hips_turn = _hips_into.basis.get_rotation_quaternion()
	for leg: String in plan.legs:
		var into := _transform(plan.bind[leg]).affine_inverse()
		var row := PackedVector3Array()
		for ball: Array in plan.legs[leg]:
			row.append(into * _v(ball))
		for ball: Array in plan.round[leg]:
			_round.append(PackedFloat64Array(ball))
		_binds.append(into.basis)
		_legs.append(skeleton.find_bone(leg))
		_rows.append(row)
		_sides.append(plan.legs[leg][0][0])
		_ends.append((_ends[-1] if _ends else 0) + row.size())
	var count: int = plan.chains.size()
	var bones := 0
	for i in count:
		var c: Dictionary = plan.chains[i]
		var next: Dictionary = plan.chains[(i + 1) % count]
		var f := Flap.new()
		f.parted = i == count - 1
		var long: int = c.length.size()
		_levels = maxi(_levels, long)
		f.base = bones
		bones += long
		f.at = _v(c.joints[0])
		f.out = _v(c.out)
		f.side = _v(c.side)
		f.rest = PackedFloat64Array(c.rest)
		f.least = PackedFloat64Array(c.least)
		f.length = PackedFloat64Array(c.length)
		f.beyond.resize(long)
		for k in range(long - 2, -1, -1):
			f.beyond[k] = f.beyond[k + 1] + f.length[k + 1]
		f.shrunk = PackedFloat64Array(c.shrunk)
		f.half = float(c.width) * 0.65
		f.step = lerpf(STEP, STEP_FRONT, clampf((f.out.z + float(next.out[2])) * 0.5 + 0.1, 0.0, 1.0))
		_flaps.append(f)
		for k in long:
			f.bones.append(skeleton.find_bone("Skirt%02d_%d" % [i, k]))
			f.joints.append(_v(c.joints[k]))
		if c.has("wing"):
			f.wing = _wing(skeleton, i, c, f, bones)
			bones += long
	var widest := 0.0
	for f in _flaps:
		widest = maxf(widest, f.half)
	for ball in _round:
		for size in ball:
			_thickest = maxf(_thickest, size + 0.01)
	_thickest += 0.03 # the balls of a leg lie on a line to within this
	_reach = _thickest * WIDER + widest
	var most := count * _ends[-1]
	_xs.resize(most)
	_ys.resize(most)
	_full.resize(most)
	_wide.resize(most)
	_share.resize(most)
	_hang.resize(bones)
	_angle.resize(bones)
	_speed.resize(bones)


## Bones hang unturned at their joints, as the skirt's mesh expects. Those below the hinge only ever turn.
func _add_bone(skeleton: Skeleton3D, b: Dictionary) -> void:
	var parent := skeleton.find_bone(b.parent)
	var bone := skeleton.add_bone(b.name)
	skeleton.set_bone_parent(bone, parent)
	var at := Transform3D(Basis.IDENTITY, _v(b.at))
	var over := _transform(plan.bind[b.parent]) if plan.bind.has(b.parent) else Transform3D(Basis.IDENTITY, _joint(b.parent))
	skeleton.set_bone_rest(bone, over.affine_inverse() * at)
	skeleton.reset_bone_pose(bone)


func _joint(bone_name: String) -> Vector3:
	for b: Dictionary in plan.bones:
		if b.name == bone_name:
			return _v(b.at)
	return Vector3.ZERO


func _wing(skeleton: Skeleton3D, i: int, c: Dictionary, f: Flap, base: int) -> Wing:
	var w := Wing.new()
	w.base = base
	w.flat = PackedFloat64Array(c.wing.flat)
	w.width = PackedFloat64Array(c.wing.width)
	w.leg = 0 if _sides[0] * f.at.x > 0.0 else 1
	for k in f.bones.size():
		var bone := skeleton.find_bone("Skirt%02d_w%d" % [i, k])
		w.bones.append(bone)
		w.at.append(_v(c.wing.joints[k]))
		w.across.append(_v(c.wing.across[k]))
		w.out.append(_v(c.wing.out[k]))
		w.turn.append((-w.out[k]).cross(w.across[k])) # turning by + about it opens the wing
		w.middle.append(w.at[k].distance_to(_v(c.wing.joints[k + 1])) * 0.5)
	return w


func _process_modification() -> void:
	var skeleton := get_skeleton()
	if not skeleton or not is_inside_tree(): # still called while its unit leaves the world
		return
	_passed += skeleton.get_process_delta_time()
	_count += 1
	if _started and _count < _every(skeleton):
		_put(skeleton)
		return
	_count = 0
	var delta := _passed
	_passed = 0.0
	var pose: Array[Transform3D] = [skeleton.get_bone_global_pose(_hips)]
	for leg in _legs:
		pose.append(skeleton.get_bone_global_pose(leg))
	if pose == _pose and _still():
		_put(skeleton)
		return
	_pose = pose
	# Everything is seen from the hips, in the pose the body was made in.
	var into := (pose[0] * _hips_into).affine_inverse()
	var down := (into.basis * Vector3.DOWN).normalized()
	var upright := maxf(-down.y, 0.2)
	var balls := PackedVector3Array()
	_turned_back.clear()
	_along.clear()
	for leg in _legs.size():
		var thigh := into * pose[leg + 1]
		balls.append_array(thigh * _rows[leg])
		_turned_back.append((thigh.basis * _binds[leg]).orthonormalized().inverse())
		_along.append((balls[-1] - balls[_ends[leg - 1] if leg > 0 else 0]).normalized())
	var count := _flaps.size()
	var need := PackedFloat64Array()
	need.resize(count)
	# A flap turns in one plane. Which balls stand in its way sideways, and how thick they are there, holds for both its halves.
	var n := 0
	for i in count:
		var f := _flaps[i]
		var tilt := atan2(down.dot(f.out), upright)
		var inmost := INF
		for k in f.bones.size():
			_hang[f.base + k] = maxf(f.rest[k] + tilt * HANG, f.least[k])
			inmost = minf(inmost, _hang[f.base + k])
			# When the hips tip fast the flap is still on its way to where it will hang: a leg can stand in front of it there.
			if _started:
				inmost = minf(inmost, _angle[f.base + k])
		inmost -= 0.02
		var side := f.side
		var out := f.out
		var beside := side.dot(f.at)
		var before := out.dot(f.at)
		var high := f.at.y
		var half := f.half
		var square := out * cos(inmost) + Vector3.UP * sin(inmost)
		var behind := square.dot(f.at)
		f.first = n
		var from := 0
		for which in _ends.size():
			var leg := _ends[which]
			# A whole leg well to one side of the flap is passed over.
			var a := balls[from].dot(side) - beside
			var b := balls[leg - 1].dot(side) - beside
			if (a > _reach and b > _reach) or (a < -_reach and b < -_reach):
				from = leg
				continue
			# So is one that lies wholly behind the flap where it hangs now.
			if balls[from].dot(square) - behind < -_thickest and balls[leg - 1].dot(square) - behind < -_thickest:
				from = leg
				continue
			var facing := _facing(which, side.cross(_along[which]), out)
			for k in range(from, leg):
				var ball := balls[k]
				var past := absf(ball.dot(side) - beside) - half
				var size := maxf(_thick(k, facing) - f.shrunk[k], 0.05)
				if past >= size * WIDER or ball.dot(square) - behind < -size:
					continue
				_xs[n] = ball.dot(out) - before
				_ys[n] = high - ball.y
				if past <= 0.0:
					_full[n] = size
					_wide[n] = size
					_share[n] = 1.0
				else:
					_full[n] = sqrt(size * size - past * past) if past < size else 0.0
					past /= WIDER
					_wide[n] = sqrt(size * size - past * past)
					_share[n] = smoothstep(0.0, 0.75, _wide[n] / size)
				n += 1
			from = leg
		f.last = n
		need[i] = _clear(f, 0.0, 0.0, f.length[0], f.beyond[0])
	_even(need)
	var ends_x := PackedFloat64Array()
	var ends_y := PackedFloat64Array()
	ends_x.resize(count)
	ends_y.resize(count)
	for i in count:
		var f := _flaps[i]
		_move(f.base, _hang[f.base], minf(need[i], 2.8), delta)
		var a := _angle[f.base]
		var c := cos(a)
		var s := sin(a)
		f.give = _give(f, c, s)
		f.place = _hips_into * (f.at + (f.out * c + Vector3.UP * s) * f.give)
		f.turned = _hips_turn * Quaternion(f.side, a - f.rest[0])
		ends_x[i] = c * f.give + s * f.length[0]
		ends_y[i] = c * f.length[0] - s * f.give
	for level in range(1, _levels):
		for i in count:
			var f := _flaps[i]
			# A flap of fewer bones than its neighbour keeps its last angle: the neighbour is lifted by it, not it by the neighbour.
			need[i] = _clear(f, ends_x[i], ends_y[i], f.length[level], f.beyond[level]) if level < f.bones.size() \
					else _angle[f.base + f.bones.size() - 1]
		_even(need)
		for i in count:
			var f := _flaps[i]
			if level >= f.bones.size():
				continue
			# The lower half goes on from the upper one: it bends back toward its hanging angle, but not sharply.
			var k := f.base + level
			var upper := _angle[k - 1]
			_move(k, _hang[k] + (upper - _hang[k - 1]) * BEND, clampf(need[i], upper - 1.3, upper + 0.9), delta)
			ends_x[i] += sin(_angle[k]) * f.length[level]
			ends_y[i] += cos(_angle[k]) * f.length[level]
	for f in _flaps:
		if f.wing:
			_fold(f, balls, delta)
	_started = true
	_put(skeleton)


func _still() -> bool:
	for speed in _speed:
		if absf(speed) > 0.001:
			return false
	return true


func _every(skeleton: Skeleton3D) -> float:
	var camera := skeleton.get_viewport().get_camera_3d()
	var frames := 1.0
	if camera:
		var far := camera.global_position.distance_to(skeleton.global_position)
		for rate in RATES:
			if far > rate.x:
				frames = rate.y
	return frames


## Which side of a leg looks along `way`, in sixteenths round from the front by the left, with the leg turned as it is now.
func _facing(leg: int, way: Vector3, otherwise: Vector3) -> float:
	var v := _turned_back[leg] * (way if way.length_squared() > 0.04 else otherwise)
	return fposmod(atan2(v.x, v.z) * 8.0 / PI, 16.0)


func _thick(ball: int, facing: float) -> float:
	var a := int(facing) & 15
	return lerpf(_round[ball][a], _round[ball][(a + 1) & 15], facing - floorf(facing))


func _put(skeleton: Skeleton3D) -> void:
	for f in _flaps:
		skeleton.set_bone_pose_position(f.bones[0], f.place)
		skeleton.set_bone_pose_rotation(f.bones[0], f.turned)
		for k in range(1, f.bones.size()):
			skeleton.set_bone_pose_rotation(f.bones[k],
					Quaternion(f.side, _angle[f.base + k] - f.rest[k] - _angle[f.base + k - 1] + f.rest[k - 1]))
		if f.wing:
			for k in f.bones.size():
				skeleton.set_bone_pose_rotation(f.wing.bones[k],
						Quaternion(f.wing.turn[k], _angle[f.wing.base + k] - f.wing.flat[k]))


## Lays the wing round the edge of the thigh its flap lies on. Seen along the flap, the thigh is a circle and the wing a
## short flap again: hinged where it joins, hanging in toward the thigh, and never nearer than the circle allows.
func _fold(f: Flap, balls: PackedVector3Array, delta: float) -> void:
	var w := f.wing
	var from := _ends[w.leg - 1] if w.leg > 0 else 0
	var last := _ends[w.leg] - 1
	var thigh := (balls[last] - balls[from]).normalized()
	var joint := f.at + (f.out * cos(_angle[f.base]) + Vector3.UP * sin(_angle[f.base])) * f.give
	for k in f.bones.size():
		var a := _angle[f.base + k]
		var turned := Basis(f.side, a - f.rest[k])
		var axis := turned * (w.turn[k] if w.turn[k].y < 0.0 else -w.turn[k])
		var root := joint + turned * (w.at[k] - f.joints[k])
		joint += (f.out * sin(a) + Vector3.DOWN * cos(a)) * f.length[k]
		# How far the flap is lifted from where it was made, and how well the thigh runs along it, say how far the wing may fold.
		var much := smoothstep(0.25, 1.0, a - f.rest[k]) * smoothstep(0.35, 0.85, thigh.dot(axis))
		var goal := w.flat[k] - FOLD * FOLDS[mini(k, 2)] * much
		var need := -1.0
		if much > 0.0:
			var side := turned * w.across[k]
			var out := turned * w.out[k]
			var facing := _facing(w.leg, side + out, out)
			var slant := 1.0 / maxf(thigh.dot(axis), 0.55) # cut across at a slant a thigh is thicker
			var start := (root - balls[from]).dot(axis)
			var run := maxf((balls[last] - balls[from]).dot(axis), 0.05)
			for part: float in [0.0, 1.0, 2.0]: # the thigh at this bone's root, middle and end
				var t := clampf((start + part * w.middle[k]) / run, 0.0, 1.0) * (last - from)
				var n := mini(int(t), last - from - 1)
				var ball := balls[from + n].lerp(balls[from + n + 1], t - n) - root
				var r := lerpf(_thick(from + n, facing), _thick(from + n + 1, facing), t - n) * slant + 0.008
				var x := ball.dot(side)
				var y := -ball.dot(out)
				var far := maxf(sqrt(x * x + y * y), r * 1.001)
				if sqrt(far * far - r * r) < w.width[k] + 0.02:
					need = maxf(need, atan2(x, y) + asin(r / far))
		_move(w.base + k, goal, minf(need, w.flat[k]), delta)


## How far the hinge itself must rise off the thigh, square to the flap: a leg bent far up folds right into it.
func _give(f: Flap, c: float, s: float) -> float:
	var most := 0.0
	for k in range(f.first, f.last):
		var run := _ys[k] * c + _xs[k] * s
		if _full[k] <= 0.0 or run < -0.01 or run > f.length[0]:
			continue
		most = maxf(most, (_xs[k] * c - _ys[k] * s + _full[k]) * smoothstep(-0.01, 0.03, run))
	return minf(most * 1.15, GIVE)


## The smallest angle out from straight down at which a flap `length` long (and `beyond` more, stiffly joined on) clears every ball.
## It hangs from (from_x out, from_y down); the balls are circles in its plane.
func _clear(f: Flap, from_x: float, from_y: float, length: float, beyond: float) -> float:
	var most := -PI
	var rest := f.rest[0]
	var whole := length + beyond
	for k in range(f.first, f.last):
		var r := _wide[k]
		var x := _xs[k] - from_x
		var y := _ys[k] - from_y
		var far := maxf(sqrt(x * x + y * y), r * 1.001)
		var touch := sqrt(far * far - r * r)
		if touch > whole + _past + 0.03:
			continue
		var angle := atan2(x, y) + asin(r / far)
		if angle <= most or angle > PI or angle < -1.0: # what follows only ever draws it nearer to rest
			continue
		if angle > rest:
			var most_of := 1.0
			if touch < NEAR: # right at the hinge: that is for the hinge to give way to, not for the flap to turn from
				most_of = touch / NEAR
			if touch > length:
				most_of *= lerpf(1.0, BOARD, minf((touch - length) / maxf(beyond, 0.03), 1.0))
			# A ball that only just comes within reach, sideways or past the hem, counts a little at first: no flap may snap.
			angle = rest + (angle - rest) * most_of * _share[k] \
					* (1.0 - smoothstep(whole + _past - 0.01, whole + _past + 0.03, touch))
		most = maxf(most, angle)
	return most


## Neighbours lift each other.
func _even(need: PackedFloat64Array) -> void:
	var count := _flaps.size()
	for turn in 3:
		for i in count:
			if _flaps[i].parted:
				continue
			var after := (i + 1) % count
			var least := _flaps[i].step
			need[i] = maxf(need[i], need[after] - least)
			need[after] = maxf(need[after], need[i] - least)


## Critically damped toward the hanging angle, never inside what the legs allow.
func _move(k: int, hang: float, need: float, delta: float) -> void:
	var goal := maxf(hang, need)
	if not _started:
		_angle[k] = goal
		_speed[k] = 0.0
		return
	var was := _angle[k]
	var off := was - goal
	var push := (_speed[k] + RETURN * off) * delta
	var fade := exp(-RETURN * delta)
	_angle[k] = goal + (off + push) * fade
	_speed[k] = (_speed[k] - RETURN * push) * fade
	if _angle[k] < need:
		_angle[k] = need
		_speed[k] = maxf(_speed[k], minf((need - was) / maxf(delta, 0.0001), 0.0))


static func _transform(rows: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(rows[0][0], rows[1][0], rows[2][0]), Vector3(rows[0][1], rows[1][1], rows[2][1]),
			Vector3(rows[0][2], rows[1][2], rows[2][2])), Vector3(rows[0][3], rows[1][3], rows[2][3]))


static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])
