extends RefCounted
## The soft areas of a body (chest, belly, seat, outer thighs) that arrive a little after the rest of it and settle. One setup
## for everybody, man or woman; a person's numbers (person.soft, from tools/body_lab/rig/soft.py) say how much.
##
## Each area is a weight on a spring, pulled along by where the skin there would be. The skin's share in it hangs on twins of the
## bones it already followed, and only the shift between weight and skin is given to them: a still body is the same body as
## without any of this, in every pose. The spring lives in the body's own space, so walking pace does not drag at it;
## setting off and stopping reach it as one push. Fixed small steps: the same at any frame rate.

## Swings a second, and how soon they die (1 = none past the first). Heavy things swing slower, but never as slow as steps
## fall (two a second at a walk, near three at a run): in time with them every swing would add to the last.
const HZ := 4.2
const HZ_FULL := 3.4 ## at an amount of 1
const DAMPING := 0.3
## The farthest an area with an amount of 1 ever gets, in metres. It nears this softly, with no stop to hit.
const REACH := 0.03
## How much of the body's own change of speed is felt.
const SHOVE := 0.12
const STEP := 1.0 / 240.0
## A longer gap or a bigger jump than these is a cut, not a movement.
const LONGEST := 0.25
const FARTHEST := 0.4

## Of all this, how much shows: 0 is stiff, more than 1 is overdone.
static var strength := 1.0

## How much the clothes let through, 0 to 1.
var give := 1.0

var _areas: Array[Dictionary] = []
var _frame := -1
var _ago := 0 # microseconds
var _place := Vector3.ZERO
var _pace := Vector3.ZERO


func setup(skeleton: Skeleton3D, soft: Array[Dictionary], bind: Dictionary) -> void:
	_areas.clear()
	for s in soft:
		var follow: Array = []
		var twins: Array = []
		for bone: String in s.follow:
			var from := skeleton.find_bone(bone)
			var twin := skeleton.find_bone("Soft" + s.area + bone)
			if from >= 0 and twin >= 0 and bind.has(from):
				follow.append([from, bind[from], float(s.follow[bone])])
				twins.append([twin, from])
		if follow:
			_areas.append({name = s.area, twins = twins, follow = follow, head = s.head, amount = float(s.amount),
					at = Vector3.ZERO, pace = Vector3.ZERO, goal = Vector3.ZERO, off = Vector3.ZERO})
	_frame = -1


## Call with the skeleton posed. Asked twice in a frame, it only shifts the twins again.
func pose(skeleton: Skeleton3D) -> void:
	if _areas.is_empty():
		return
	var now := Time.get_ticks_usec()
	var frame := Engine.get_process_frames()
	var gap := skeleton.get_physics_process_delta_time() if Engine.is_in_physics_frame() else skeleton.get_process_delta_time()
	var fresh := _frame < 0 or now - _ago > LONGEST * 1e6 or gap > LONGEST
	var moves := frame != _frame or Engine.is_in_physics_frame()
	var shove := Vector3.ZERO
	if skeleton.is_inside_tree():
		var place := skeleton.global_position
		if place.distance_to(_place) > FARTHEST:
			_pace = Vector3.ZERO
		elif moves and gap > 0.0:
			# Evened out over a tenth of a second: the body itself moves only on physics ticks.
			var pace := _pace.lerp((place - _place) / gap, 1.0 - exp(-gap / 0.1))
			shove = skeleton.global_basis.orthonormalized().inverse() * (pace - _pace) * SHOVE
			_pace = pace
		_place = place
	for a in _areas:
		# Where the skin is there: the mean of the bones it hangs on.
		var goal := Vector3.ZERO
		var whole := 0.0
		for f: Array in a.follow:
			goal += skeleton.get_bone_global_pose(f[0]) * ((f[1] as Transform3D) * (a.head as Vector3)) * float(f[2])
			whole += f[2]
		goal /= whole
		if fresh or goal.distance_to(a.goal) > FARTHEST:
			a.at = goal
			a.pace = Vector3.ZERO
			a.goal = goal
		elif moves and gap > 0.0:
			_swing(a, goal, shove, gap)
		var off: Vector3 = a.at - goal
		var far := off.length()
		if far > 1e-6:
			var reach := REACH * float(a.amount)
			off *= reach * tanh(far * float(a.amount) / maxf(reach, 1e-6)) * give * strength / far
		a.off = off # what shows, for tests
		for t: Array in a.twins:
			skeleton.set_bone_pose_position(t[0], skeleton.get_bone_global_pose(t[1]).basis.inverse() * off)
	if moves:
		_frame = frame
		_ago = now


func _swing(a: Dictionary, goal: Vector3, shove: Vector3, gap: float) -> void:
	var from: Vector3 = a.goal
	var at: Vector3 = a.at
	var pace: Vector3 = a.pace - shove
	var led := (goal - from) / gap
	var w := TAU * lerpf(HZ, HZ_FULL, clampf(a.amount, 0.0, 1.0))
	var steps := ceili(gap / STEP)
	var dt := gap / steps
	for s in steps:
		pace += ((from.lerp(goal, (s + 1.0) / steps) - at) * w * w + (led - pace) * 2.0 * DAMPING * w) * dt
		at += pace * dt
	a.at = at
	a.pace = pace
	a.goal = goal
