class_name BodyFootLock
extends SkeletonModifier3D
## A planted foot holds its place on the ground while the body goes on over
## it: the foot's world position is pinned while its clip marks it down, and
## a two-bone IK (upper leg, lower leg) bends the leg to keep it there.
##
## WHY. The unit's speed is gameplay's, not the clip's (UnitLocomotion
## steers the walk within 0.8-1.2x, starts and stops enter off speed, the
## lean and turn move the body). Any gap between how fast the unit goes and
## how fast the clip's feet push back shows as the planted foot skating.
## Pinning the foot takes the gap up in the leg instead of on the ground.
##
## WHAT. UnitLocomotion sets `left_plant` and `right_plant` each tick, 0..1,
## from the playing clip's baked plant curves (LocomotionClip.plant_at). As a
## foot's weight comes up past PIN_AT, its ankle's world position is taken;
## while it holds, the ankle is drawn to that point by the weight. As the
## weight falls (the heel lifting) the pull eases off with it, so the foot
## goes back to the animation smoothly rather than snapping: that is the
## release. A pin the body has left behind (BREAK_AT) lets go over
## BREAK_EASE: the foot eases from where it was held back to the animation,
## and is not pinned again until its clip lifts it (under LET_GO). A pin
## further off than SNAP_FROM (a teleport) lets go at once. A pin the leg
## cannot reach moves to where the foot got to.
##
## Plants that nobody sets go stale: when no plant arrives in a physics
## frame (locomotion is not ticking: the body is posed, dead, claimed or
## on a move it does not show), the weights ease to 0 and the stride to 1
## by themselves, so a pin is never left holding a foot in the world.
##
## The foot keeps its animated orientation, tilted onto the ground as it
## is planted (TILT_MOST at most). The knee bends in the plane the animation
## gives it (hip, knee, ankle), so the knee points where the clip points it.
##
## THE GROUND. The clips are made on flat ground; the unit stands on the
## ground under its middle (`ground_y`, which UnitLocomotion feeds with the
## plants). Each physics frame a ray finds the ground under each foot, and
## the foot is carried up or down by how far that is from `ground_y`: a
## step keeps its height over the ground it is over, and a pin is taken on
## the ground the foot comes down on. The hips come down by the lower
## foot's drop (HIPS_DROP at most), so the downhill leg reaches its ground
## rather than hanging by stride x slope. A ground further than STEP_MOST
## off, or steeper than GROUND_STEEPEST, is not stood on and counts as flat.
## Like the plants, the ground goes stale: unfed, the drops ease back to 0.
##
## A KNEE ON THE GROUND (sneaking's kneel). A knee this near the floor
## (KNEE_DOWN, clear of it by KNEE_UP) bears the body: the hips go up or
## down by the ground under that knee, which brings the knee onto it with
## the thigh as animated, and the shin turns about the knee until its foot
## is on the ground behind. The other leg bends as ever. Read off the pose
## the clip shows, so no clip is marked for it.
##
## HELD OR NOT. With `holds` off the feet are carried to the ground and
## tilted as their plants say but not pinned in place: a unit at rest may
## be turned on the spot, and its feet go round with it.
##
## WHERE IT RUNS. After BodyInertia and BodyFlinch, before BodyTurnLead and
## the gaze: it pins the pose the body is actually showing, inertia and all,
## and nothing after it moves the legs.
##
## Owned by the unit system (docs/systems/unit.md, "Locomotion").

const NODE_NAME: StringName = &"BodyFootLock"
const LEGS := [
	[&"LeftUpperLeg", &"LeftLowerLeg", &"LeftFoot"],
	[&"RightUpperLeg", &"RightLowerLeg", &"RightFoot"],
]
## The weight a foot's pin is taken at, and below which it is let go.
const PIN_AT := 0.5
const LET_GO := 0.02
## How far (m) the pin may be from the animated ankle before it lets go,
## how long (s) the foot takes to come back to the animation then, and how
## far off a pin is let go at once instead (a teleport, a cut).
const BREAK_AT := 0.35
const BREAK_EASE := 0.1
const SNAP_FROM := 0.7
## The leg is never drawn straighter than this share of its length.
const REACH := 0.995
## The stride is warped no shorter or longer than these.
## A pinned foot the leg falls this far short of, metres, is let go.
const OUT_OF_REACH := 0.01
const STRIDE_LEAST := 0.7
const STRIDE_MOST := 1.5
## How fast (1/s) a weight comes up to what the clip marks (a cut between
## clips does not jerk the leg).
const RATE := 25.0
const STRIDE_RATE := 20.0
## The ground under a foot (see THE GROUND): how far up and down it is
## looked for and stood on (m), the steepest that counts (cos of the angle
## off level), how far the hips come down at most (m), how far a planted
## foot tilts at most (rad), and how fast (1/s) the feet's drops and the
## hips' follow it (the hips slower, so they settle rather than bob a step).
const STEP_MOST := 0.45
const GROUND_STEEPEST := 0.6
const HIPS_DROP := 0.3
const TILT_MOST := deg_to_rad(30.0)
const GROUND_RATE := 18.0
const HIPS_RATE := 6.0
## How high a knee is off the unit's ground (m) when it bears the body in
## full, and when not at all.
const KNEE_DOWN := 0.06
const KNEE_UP := 0.2
## The layer the ground is on (CrawlPose's surfaces).
const GROUND_MASK: int = CrawlPose.SURFACE_COLLISION_MASK

## How planted each foot is, as the playing clip marks it. Setting one
## stamps the physics frame (see stale plants, above).
var left_plant: float = 0.0:
	set(value):
		left_plant = value
		_fed = Engine.get_physics_frames()
var right_plant: float = 0.0:
	set(value):
		right_plant = value
		_fed = Engine.get_physics_frames()
## The physics frame the plants were last set on.
var _fed: int = -1
## The stride asked for: the unit's speed over the clip's (1: as animated),
## and the way the unit goes, world space.
var stride: float = 1.0
var forward: Vector3 = Vector3.FORWARD
var _stride: float = 1.0
## Whether a planted foot is pinned where it is (see HELD OR NOT).
var holds: bool = true
## The height (world) of the ground the unit stands on, fed with the plants.
var ground_y: float = NAN
## Per leg: where the ankle was shown last frame (world; where the next ray
## looks), the ground's height over ground_y and its normal there as the
## ray found them, and both eased.
var _ankle_at := [Vector3.INF, Vector3.INF]
var _ground_want := [0.0, 0.0]
var _normal_want := [Vector3.UP, Vector3.UP]
var _ground := [0.0, 0.0]
var _normal := [Vector3.UP, Vector3.UP]
## How far the hips are brought down (m; up only onto a knee), eased.
var _drop: float = 0.0
## Per leg: how much the knee bears the body (0..1, by the pose), where it
## was shown last frame (world), and the ground there over ground_y.
var _kneel := [0.0, 0.0]
var _knee_at := [Vector3.INF, Vector3.INF]
var _knee_ground := [0.0, 0.0]
var _hips: int = -1
## Per leg: [upper, lower, foot] bone indices (empty on a rig lacking one).
var _legs: Array = []
## Per leg: eased weight, whether pinned, the pin in world space.
var _weight := [0.0, 0.0]
var _pinned := [false, false]
var _pin := [Vector3.ZERO, Vector3.ZERO]
## Per leg, after a break: the held foot's offset from the animated ankle
## (world), what is left of it (1 to 0 over BREAK_EASE), and whether a new
## pin waits for the weight to fall under LET_GO.
var _break_off := [Vector3.ZERO, Vector3.ZERO]
var _break_left := [0.0, 0.0]
var _held_off := [false, false]
## Per leg, how far (m) the shown ankle was from the animated one last frame,
## world space, horizontal (for the demo).
var pull := [0.0, 0.0]
## Per leg, how far (m) the shown ankle missed the target last frame.
var miss := [0.0, 0.0]


## Puts one under `skeleton`, after the inertia and the flinch, or returns
## the one already there.
static func attach(skeleton: Skeleton3D) -> BodyFootLock:
	var there := skeleton.get_node_or_null(NodePath(NODE_NAME)) as BodyFootLock
	if there == null:
		there = BodyFootLock.new()
		there.name = NODE_NAME
		skeleton.add_child(there)
		var after: int = 0
		for name: StringName in [BodyInertia.NODE_NAME, BodyFlinch.NODE_NAME]:
			var node: Node = skeleton.get_node_or_null(NodePath(name))
			if node:
				after = maxi(after, node.get_index() + 1)
		skeleton.move_child(there, after)
	there._find_bones(skeleton)
	return there


func _find_bones(skeleton: Skeleton3D) -> void:
	_legs.clear()
	_hips = skeleton.find_bone(&"Hips")
	for names: Array in LEGS:
		var bones: Array = []
		for name: StringName in names:
			bones.append(skeleton.find_bone(name))
		_legs.append(bones if not bones.has(-1) else [])


## Lets both feet go (a cut, a teleport, the body taken by something else).
func release() -> void:
	left_plant = 0.0
	right_plant = 0.0
	_weight = [0.0, 0.0]
	_pinned = [false, false]
	_break_left = [0.0, 0.0]
	_held_off = [false, false]
	stride = 1.0
	_stride = 1.0
	_ground = [0.0, 0.0]
	_ground_want = [0.0, 0.0]
	_normal = [Vector3.UP, Vector3.UP]
	_normal_want = [Vector3.UP, Vector3.UP]
	_drop = 0.0
	_kneel = [0.0, 0.0]
	_knee_ground = [0.0, 0.0]


func _process(delta: float) -> void:
	# Fed this physics frame or the last (frames can draw between steps).
	var fresh: bool = Engine.get_physics_frames() - _fed <= 1
	var k: float = 1.0 - exp(-RATE * delta)
	_weight[0] = lerpf(_weight[0], clampf(left_plant, 0.0, 1.0) if fresh else 0.0, k)
	_weight[1] = lerpf(_weight[1], clampf(right_plant, 0.0, 1.0) if fresh else 0.0, k)
	var want: float = clampf(stride, STRIDE_LEAST, STRIDE_MOST) if fresh else 1.0
	_stride = lerpf(_stride, want, 1.0 - exp(-STRIDE_RATE * delta))
	for i in 2:
		_break_left[i] = maxf(0.0, _break_left[i] - delta / BREAK_EASE)
	var g: float = 1.0 - exp(-GROUND_RATE * delta)
	for i in 2:
		_ground[i] = lerpf(_ground[i], _ground_want[i] if fresh else 0.0, g)
		_normal[i] = (_normal[i] as Vector3).lerp(_normal_want[i] if fresh else Vector3.UP, g).normalized()
	var lowest: float = clampf(minf(minf(_ground[0], _ground[1]), 0.0), -HIPS_DROP, 0.0)
	var knee: int = 0 if _kneel[0] >= _kneel[1] else 1
	var onto: float = clampf(_knee_ground[knee], -HIPS_DROP, HIPS_DROP) if fresh else 0.0
	_drop = lerpf(_drop, lerpf(lowest, onto, _kneel[knee]), 1.0 - exp(-HIPS_RATE * delta))


## The ground under each foot, looked for where it was shown last frame.
func _physics_process(_delta: float) -> void:
	var fresh: bool = Engine.get_physics_frames() - _fed <= 1
	for i in 2:
		_ground_want[i] = 0.0
		_normal_want[i] = Vector3.UP
		_knee_ground[i] = 0.0
		if not fresh or is_nan(ground_y):
			continue
		var hit: Dictionary = _ground_at(_ankle_at[i])
		if not hit.is_empty():
			_ground_want[i] = (hit.position as Vector3).y - ground_y
			_normal_want[i] = hit.normal
		if _kneel[i] > 0.0:
			hit = _ground_at(_knee_at[i])
			if not hit.is_empty():
				_knee_ground[i] = (hit.position as Vector3).y - ground_y


## The ground under or over `at` that can be stood on; empty for none.
func _ground_at(at: Vector3) -> Dictionary:
	if not at.is_finite():
		return {}
	var hit: Dictionary = _ground_ray(Vector3(at.x, ground_y + STEP_MOST, at.z),
			Vector3(at.x, ground_y - STEP_MOST, at.z))
	return hit if not hit.is_empty() and (hit.normal as Vector3).y >= GROUND_STEEPEST else {}


## The unit this body is worn by, whose space its ground is in.
func _unit() -> Unit:
	var node: Node = get_parent()
	while node != null and not node is Unit:
		node = node.get_parent()
	return node


## The first ground (not a unit) between `from` and `to`.
func _ground_ray(from: Vector3, to: Vector3) -> Dictionary:
	if not is_inside_tree():
		return {}
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, Space.mask_in(Space.of(_unit()), GROUND_MASK))
	var exclude: Array[RID] = []
	for _try in 4:
		query.exclude = exclude
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty() or not (hit.collider is Unit):
			return hit
		exclude.append(hit.rid)
	return {}


func _process_modification() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null or not skeleton.is_inside_tree():
		return
	_read_knees(skeleton)
	_lower_hips(skeleton)
	for i in 2:
		pull[i] = 0.0
		miss[i] = 0.0
		if _legs.size() <= i or (_legs[i] as Array).is_empty():
			continue
		_lock(skeleton, i)


## How much each knee bears the body, by how near the floor the clip has it.
func _read_knees(skeleton: Skeleton3D) -> void:
	for i in 2:
		_kneel[i] = 0.0
		if _legs.size() <= i or (_legs[i] as Array).is_empty():
			continue
		var knee: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(_legs[i][1]).origin
		_knee_at[i] = knee
		_kneel[i] = 1.0 - smoothstep(KNEE_DOWN, KNEE_UP, knee.y - skeleton.global_position.y)


## The hips brought down by _drop, world up.
func _lower_hips(skeleton: Skeleton3D) -> void:
	if _hips == -1 or absf(_drop) < 0.001:
		return
	var down: Vector3 = skeleton.global_basis.inverse() * Vector3(0.0, _drop, 0.0)
	var at: Vector3 = skeleton.get_bone_global_pose(_hips).origin + down
	var parent: int = skeleton.get_bone_parent(_hips)
	if parent != -1:
		at = skeleton.get_bone_global_pose(parent).affine_inverse() * at
	skeleton.set_bone_pose_position(_hips, at)


func _lock(skeleton: Skeleton3D, i: int) -> void:
	var bones: Array = _legs[i]
	var w: float = _weight[i]
	var to_world: Transform3D = skeleton.global_transform
	var ankle: Vector3 = _warped(skeleton, skeleton.get_bone_global_pose(bones[2]).origin)
	# Onto the ground under the foot: up or down by its height over the
	# unit's, less the drop the leg already carries from the hips.
	var ankle_world: Vector3 = to_world * ankle + Vector3(0.0, _ground[i] - _drop, 0.0)
	var held: Vector3 = ankle_world
	if w < LET_GO:
		_pinned[i] = false
		_held_off[i] = false
	elif not holds:
		if _pinned[i]:
			# Eased off its pin, as one left behind is.
			_break_off[i] = ((_pin[i] as Vector3) - ankle_world) * w
			_break_left[i] = 1.0 if (_break_off[i] as Vector3).length() < SNAP_FROM else 0.0
		_pinned[i] = false
	elif not _pinned[i] and not _held_off[i] and w >= PIN_AT:
		_pinned[i] = true
		_pin[i] = ankle_world
	if _pinned[i] and (_pin[i] as Vector3).distance_to(ankle_world) > BREAK_AT:
		# Left behind: the foot eases back from where it was held, and is
		# not pinned again until the clip lifts it.
		_pinned[i] = false
		_held_off[i] = true
		var off: Vector3 = ((_pin[i] as Vector3) - ankle_world) * w
		_break_left[i] = 1.0 if off.length() < SNAP_FROM else 0.0
		_break_off[i] = off
	if _pinned[i]:
		held = ankle_world.lerp(_pin[i], w)
	elif _break_left[i] > 0.0:
		held = ankle_world + (_break_off[i] as Vector3) * smoothstep(0.0, 1.0, _break_left[i])
	var grounded: bool = absf(_ground[i] - _drop) > 0.002 or (_normal[i] as Vector3).y < 0.9995
	if not _pinned[i] and _break_left[i] <= 0.0 and absf(_stride - 1.0) < 0.005 and not grounded:
		_ankle_at[i] = ankle_world
		return
	var target: Vector3 = to_world.affine_inverse() * held
	if _kneel[i] > 0.0:
		# The hips have brought the knee down: the shin alone finds the foot.
		solve(skeleton, bones, skeleton.get_bone_global_pose(bones[2]).origin.lerp(target, 1.0 - _kneel[i]))
		_aim_shin(skeleton, bones, target, _kneel[i])
	else:
		solve(skeleton, bones, target)
	_tilt(skeleton, bones, i, w)
	var shown: Vector3 = to_world * skeleton.get_bone_global_pose(bones[2]).origin
	_ankle_at[i] = shown
	miss[i] = shown.distance_to(held)
	if _pinned[i] and miss[i] > OUT_OF_REACH:
		# Out of reach: let go from where the foot got to, as one left
		# behind is, rather than the pin riding along with the leg at full
		# stretch (re-placed there every frame, it slid with the body).
		_pinned[i] = false
		_held_off[i] = true
		var off: Vector3 = shown - ankle_world
		_break_left[i] = 1.0 if off.length() < SNAP_FROM else 0.0
		_break_off[i] = off
	pull[i] = Vector2(shown.x - ankle_world.x, shown.z - ankle_world.z).length()


## The shin turned about its knee by `w` of the way to `target` (skeleton
## space), the foot keeping its way.
func _aim_shin(skeleton: Skeleton3D, bones: Array, target: Vector3, w: float) -> void:
	var knee: Transform3D = skeleton.get_bone_global_pose(bones[1])
	var foot: Transform3D = skeleton.get_bone_global_pose(bones[2])
	var now: Vector3 = foot.origin - knee.origin
	var want: Vector3 = target - knee.origin
	if now.length() < 1e-4 or want.length() < 1e-4:
		return
	var turn := Quaternion.IDENTITY.slerp(Quaternion(now.normalized(), want.normalized()), w)
	var shin: Basis = Basis(turn) * knee.basis.orthonormalized()
	var thigh: Basis = skeleton.get_bone_global_pose(bones[0]).basis.orthonormalized()
	skeleton.set_bone_pose_rotation(bones[1], (thigh.inverse() * shin).get_rotation_quaternion())
	skeleton.set_bone_pose_rotation(bones[2], (shin.inverse() * foot.basis.orthonormalized()).get_rotation_quaternion())


## The foot `bones[2]` tilted onto the ground's normal by `w` (how planted
## it is), TILT_MOST at most.
func _tilt(skeleton: Skeleton3D, bones: Array, i: int, w: float) -> void:
	var n: Vector3 = _normal[i]
	if w <= 0.0 or n.y >= 0.9995:
		return
	var inv: Basis = skeleton.global_basis.orthonormalized().inverse()
	var up: Vector3 = (inv * Vector3.UP).normalized()
	var to: Vector3 = (inv * n).normalized()
	var angle: float = minf(up.angle_to(to), TILT_MOST) * w
	var axis: Vector3 = up.cross(to)
	if axis.length_squared() < 1e-10 or angle < 1e-4:
		return
	var foot: int = bones[2]
	var lower_g: Basis = skeleton.get_bone_global_pose(bones[1]).basis.orthonormalized()
	var foot_g: Basis = skeleton.get_bone_global_pose(foot).basis.orthonormalized()
	var tilted := Basis(Quaternion(axis.normalized(), angle)) * foot_g
	skeleton.set_bone_pose_rotation(foot, (lower_g.inverse() * tilted).get_rotation_quaternion())


## The ankle `at` (skeleton space) with the stride warped: its distance
## ahead of or behind the hips along the way scaled by `stride`, so the feet
## push back at the unit's speed and not the clip's.
func _warped(skeleton: Skeleton3D, at: Vector3) -> Vector3:
	if absf(_stride - 1.0) < 0.005 or _hips == -1:
		return at
	var way: Vector3 = skeleton.global_basis.inverse() * forward
	var up: Vector3 = skeleton.global_basis.inverse() * Vector3.UP
	way = (way - up.normalized() * way.dot(up.normalized())).normalized()
	if not way.is_finite() or way.length_squared() < 0.5:
		return at
	var ahead: float = (at - skeleton.get_bone_global_pose(_hips).origin).dot(way)
	return at + way * ahead * (_stride - 1.0)


## Bends the limb `bones` (upper, lower, end) so the end bone reaches
## `target`, skeleton space, keeping the end's orientation and the knee's (or
## elbow's) plane. A leg here; LadderGrip bends arms with it too.
static func solve(skeleton: Skeleton3D, bones: Array, target: Vector3) -> void:
	var upper: int = bones[0]
	var lower: int = bones[1]
	var foot: int = bones[2]
	var up_g: Transform3D = skeleton.get_bone_global_pose(upper)
	var low_g: Transform3D = skeleton.get_bone_global_pose(lower)
	var foot_g: Transform3D = skeleton.get_bone_global_pose(foot)
	var a: Vector3 = up_g.origin
	var b: Vector3 = low_g.origin
	var c: Vector3 = foot_g.origin
	var l1: float = a.distance_to(b)
	var l2: float = b.distance_to(c)
	if l1 < 1e-4 or l2 < 1e-4:
		return
	var reach: Vector3 = target - a
	var d: float = clampf(reach.length(), absf(l1 - l2) + 1e-3, (l1 + l2) * REACH)
	if reach.length() < 1e-4:
		return
	# The knee: open or close it about the leg's own plane to the length.
	var axis: Vector3 = (b - a).cross(c - b)
	var knee := Quaternion.IDENTITY
	if axis.length_squared() > 1e-10:
		axis = axis.normalized()
		var now: float = (a - b).angle_to(c - b)
		var want: float = acos(clampf((l1 * l1 + l2 * l2 - d * d) / (2.0 * l1 * l2), -1.0, 1.0))
		knee = Quaternion(axis, now - want)
	var c_bent: Vector3 = b + knee * (c - b)
	# The hip: swing the bent leg onto the target.
	var swing := Quaternion(((c_bent - a)).normalized(), reach.normalized())
	var parent: int = skeleton.get_bone_parent(upper)
	var parent_basis := Basis.IDENTITY
	if parent != -1:
		parent_basis = skeleton.get_bone_global_pose(parent).basis.orthonormalized()
	var up_new := Basis(swing) * up_g.basis.orthonormalized()
	var low_new := Basis(swing * knee) * low_g.basis.orthonormalized()
	skeleton.set_bone_pose_rotation(upper, (parent_basis.inverse() * up_new).get_rotation_quaternion())
	skeleton.set_bone_pose_rotation(lower, (up_new.inverse() * low_new).get_rotation_quaternion())
	skeleton.set_bone_pose_rotation(foot, (low_new.inverse() * foot_g.basis.orthonormalized()).get_rotation_quaternion())
