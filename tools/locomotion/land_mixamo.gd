extends SceneTree

# Lands the Mixamo clips (tools/locomotion/takes/mixamo.glb, made by
# tools/locomotion/mixamo_retarget.py) in the humanoid locomotion set: the
# idle (Mixamo's Standing Idle finished on the Vitruvian body by
# make_idle.gd, since 2026-12-23), walk, run, turns in place, walk start and the walk
# and run stops in assets/locomotion_animations.tres and
# data/locomotion/humanoid.tres. The stops replace author_gait.gd's (whose
# clips are taken out of the library); the run start, jog and turning loops
# stay author_gait.gd's and make_locomotion.gd's.
#
# It also lands sneaking's crouch (LocomotionSet.sneak, its own set with an
# idle and a walk only) from tools/locomotion/takes/mixamo_crouch.glb (the
# same script with CROUCH=1), as crouch_idle and crouch_walk. The reviewed
# takes are picked by letter: CROUCH_IDLE=a|b, CROUCH_WALK=a|b|c (unset: b and a, the ones chosen).
#
#   godot --headless --path . -s res://tools/locomotion/land_mixamo.gd
#
# Run it last: after tools/kimodo/make_locomotion.gd (which rewrites the
# whole library and set) and tools/gait/author_gait.gd (GAIT_LAND=1).
#
# IN PLACE, like every clip in the set (no root motion): the takes travel and
# turn, and each is baked back over a ground point that faces ahead, its root,
# whose path is kept in the LocomotionClip for the game to move the unit by.
# The root is the hips on the ground, facing where they face (their turn from
# rest):
#   the idle         stands still where the hips stand on average.
#   the walk, run    go straight and steady from where the first frame's hips
#                    stand to where the last's do (a Mixamo loop's last frame
#                    is its first again, a cycle on), set across so the hips
#                    sway about it evenly, facing the way they go (the
#                    unit moves along its facing, so the feet must go back
#                    along the root's).
#   a turn, the walk start, a walk stop
#                    follows the hips smoothed over about half a second.
#   a run stop       follows the hips smoothed over a tenth of a second
#                    (SIGMA_RUN_STOP), keeping its hard slowing.
#
# The walk and run are marked with their foot strikes (LocomotionClip.strikes):
# the frames each foot is furthest ahead of the body, refined between frames,
# by which the game plays the two in step.
#
# Every Mixamo clip is marked with its foot plants (LocomotionClip.left_plant,
# right_plant): how far down and still each foot is, frame by frame, for the
# foot pinning to hold it where it came down.
#
# The stops and turns hand to the idle on a pose of it
# (LocomotionClip.leaves_at): the idle's frame nearest the clip's last pose. A
# turn also enters off the idle's frame nearest its first (enters_at).
#
# The clips were baked on the humanoid rig's skeleton (tools/rig, the old proof hero rig without its mesh); this checks the
# imported one still is it, to the millimetre.

const ClipScript := preload("res://systems/unit_system/locomotion_clip.gd")

const TAKES := "res://tools/locomotion/takes/mixamo.glb"
const MakeIdle := preload("res://tools/locomotion/make_idle.gd")
## The body the idle is finished on.
const IDLE_BODY := "res://assets/characters/vitruvian/m1/body.scn"
## mixamo_retarget.py with CROUCH=1: the crouch takes for sneaking.
const CROUCH_TAKES := "res://tools/locomotion/takes/mixamo_crouch.glb"
const SetScript := preload("res://systems/unit_system/locomotion_set.gd")
const MODEL := "res://tools/rig/humanoid_rig_model.tscn"
const LIBRARY_PATH := "res://assets/locomotion_animations.tres"
const SET_PATH := "res://data/locomotion/humanoid.tres"
const LIBRARY := "Locomotion"
const FPS := 30.0
const SIGMA := 12.0
## Foot plants (_mark_plants): an ankle within PLANT_LOW of its own
## lowest and slower than PLANT_SLOW is wholly planted; above PLANT_HIGH or
## faster than PLANT_FAST, not at all.
const PLANT_LOW := 0.04
const PLANT_HIGH := 0.10
const PLANT_SLOW := 0.3
const PLANT_FAST := 0.8
## The run stops' smoothing, frames: Run To Stop sheds most of its speed in
## its first 0.4 s, and SIGMA (0.4 s each way) over the 0.9 s clip flattened
## that into an even 1.5 m/s slide, so the in-place hips lurched ahead of a
## unit moving by it. This keeps the clip's own slowing (from about 3 m/s).
const SIGMA_RUN_STOP := 3.0
const TURNS := ["turn_l90", "turn_r90", "turn_l180", "turn_r180"]
# Each stop and its mirror (off the other foot).
const WALK_STOPS := ["walk_stop_a", "walk_stop_b"]
const RUN_STOPS := ["run_stop_a", "run_stop_b"]
# author_gait.gd's stops, which the Mixamo ones replace.
const OLD_STOPS := ["walk_stop_1", "walk_stop_2", "walk_stop_3", "walk_stop_4", "walk_stop_5", "walk_stop_6",
	"run_stop_1", "run_stop_2", "run_stop_3", "run_stop_4"]
# The Kimodo turns the Mixamo four replace.
const OLD_TURNS := ["turn_l45", "turn_r45", "turn_l60", "turn_r60", "turn_l135", "turn_r135",
	"turn_l270", "turn_r270"]
# Joints a pose is compared by, each from the skeleton's root, in place.
const POSE_BONES := ["Hips", "Head", "LeftHand", "RightHand", "LeftFoot", "RightFoot", "LeftToes", "RightToes",
	"LeftLowerLeg", "RightLowerLeg"]

var _skeleton: Skeleton3D      # the takes'
var _player: AnimationPlayer   # the takes'
var _hips: int
var _basis: Basis


func _initialize() -> void:
	_land.call_deferred()


func _land() -> void:
	await process_frame
	var model: Node3D = (load(MODEL) as PackedScene).instantiate()
	root.add_child(model)
	var hero: Skeleton3D = model.find_child("GeneralSkeleton", true, false)
	_basis = hero.global_transform.basis
	var takes: Node3D = (load(TAKES) as PackedScene).instantiate()
	root.add_child(takes)
	_use(takes)
	if not _same_rest(hero):
		quit(1)
		return

	var library: AnimationLibrary = load(LIBRARY_PATH)
	var set: Resource = load(SET_PATH)
	print("\nLOOPS")
	var body: Node = (load(IDLE_BODY) as PackedScene).instantiate()
	root.add_child(body)
	var take: Animation = _player.get_animation("idle")
	var made: Animation = MakeIdle.new().make(body.find_children("*", "Skeleton3D", true, false)[0], take)
	body.free()
	var to: String = take.track_get_path(0).get_concatenated_names()
	for t in made.get_track_count():
		made.track_set_path(t, NodePath("%s:%s" % [to, made.track_get_path(t).get_concatenated_subnames()]))
	_player.get_animation_library("").add_animation("idle_made", made)
	set.idle = _bake(library, "idle", "idle", "idle_made")
	set.walk = _bake(library, "walk", "straight")
	set.run = _bake(library, "run", "straight")
	print("\nTURNS")
	for n: String in OLD_TURNS:
		if library.has_animation(n):
			library.remove_animation(n)
	var turns: Array[Resource] = []
	for n: String in TURNS:
		turns.append(_bake(library, n, "smoothed"))
	set.turns.assign(turns)
	print("\nSTART, STOPS")
	set.walk_start = _bake(library, "walk_start", "smoothed")
	for n: String in OLD_STOPS:
		if library.has_animation(n):
			library.remove_animation(n)
	var walk_stops: Array[Resource] = []
	for n: String in WALK_STOPS:
		walk_stops.append(_bake(library, n, "smoothed"))
	set.walk_stops.assign(walk_stops)
	var run_stops: Array[Resource] = []
	for n: String in RUN_STOPS:
		run_stops.append(_bake(library, n, "run_stop"))
	set.jog_stops.assign(run_stops)
	print("\nCROUCH")
	var crouch_takes: Node3D = (load(CROUCH_TAKES) as PackedScene).instantiate()
	root.add_child(crouch_takes)
	_use(crouch_takes)
	if not _same_rest(hero):
		quit(1)
		return
	# Which of the reviewed takes are the crouch's (CROUCH_IDLE, CROUCH_WALK: a, b, c).
	var sneak: Resource = SetScript.new()
	sneak.idle = _bake(library, "crouch_idle", "idle", _pick("CROUCH_IDLE", "crouch_idle_", "b"))
	sneak.walk = _bake(library, "crouch_walk", "straight", _pick("CROUCH_WALK", "crouch_walk_"))
	set.sneak = sneak

	print("\nONTO THE IDLE")
	var hero_player: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	if hero_player.has_animation_library(LIBRARY):
		hero_player.remove_animation_library(LIBRARY)
	hero_player.add_animation_library(LIBRARY, library)
	var idle_poses: Array[PackedVector3Array] = []
	for f in roundi(set.idle.length * FPS) + 1:
		idle_poses.append(_pose(hero_player, hero, set.idle.clip, f / FPS))
	for clip: Resource in set.walk_stops + set.jog_stops + set.turns:
		_reland(clip, idle_poses, hero_player, hero, clip in set.turns)
	print("
FOOT STRIKES")
	for clip: Resource in [set.walk, set.run, set.sneak.walk]:
		_mark_strikes(clip, hero_player, hero)
	print("
FOOT PLANTS")
	for clip: Resource in [set.idle, set.walk, set.run, set.walk_start, set.sneak.idle, set.sneak.walk] + set.walk_stops + set.jog_stops + set.turns:
		_mark_plants(clip, hero_player, hero)

	var err: Error = ResourceSaver.save(library, LIBRARY_PATH)
	print("\n%s: %s" % [LIBRARY_PATH, error_string(err)])
	if err == OK:
		err = ResourceSaver.save(set, SET_PATH)
		print("%s: %s" % [SET_PATH, error_string(err)])
	quit(0 if err == OK else 1)


## Bake from `takes`' skeleton and player.
func _use(takes: Node3D) -> void:
	_skeleton = takes.find_child("GeneralSkeleton", true, false)
	_player = takes.find_children("*", "AnimationPlayer", true, false)[0]
	_hips = _skeleton.find_bone("Hips")


func _same_rest(hero: Skeleton3D) -> bool:
	var worst := 0.0
	for i in _skeleton.get_bone_count():
		var j: int = hero.find_bone(_skeleton.get_bone_name(i))
		if j < 0:
			push_error("the hero has no bone %s" % _skeleton.get_bone_name(i))
			return false
		var a: Transform3D = _skeleton.get_bone_global_rest(i)
		var b: Transform3D = hero.get_bone_global_rest(j)
		worst = maxf(worst, a.origin.distance_to(b.origin))
		for k in 3:
			worst = maxf(worst, (a.basis[k] - b.basis[k]).length() * 0.1)
	print("the takes' skeleton is the hero's to %.2f mm" % (worst * 1000.0))
	if worst > 0.001:
		push_error("the takes are not on the hero's skeleton")
		return false
	return true


## Every frame's Hips and root bone, in skeleton space.
func _sample(anim: Animation) -> Array:
	var n: int = roundi(anim.length * FPS) + 1
	var hips: Array[Transform3D] = []
	var roots: Array[Transform3D] = []
	var name: StringName = _player.find_animation(anim)
	_player.play(name)
	for f in n:
		_player.seek(f / FPS, true)
		hips.append(_skeleton.get_bone_global_pose(_hips))
		var p: int = _skeleton.get_bone_parent(_hips)
		roots.append(_skeleton.get_bone_global_pose(p) if p >= 0 else Transform3D.IDENTITY)
	_player.stop()
	return [hips, roots]


## Vector3(x, yaw, z) per frame: the hips on the ground, facing their turn from rest, yaw unwrapped.
func _ground(hips: Array[Transform3D]) -> PackedVector3Array:
	var rest: Basis = _skeleton.get_bone_global_rest(_hips).basis.orthonormalized()
	var out := PackedVector3Array()
	var last := 0.0
	for f in hips.size():
		var b: Basis = hips[f].basis.orthonormalized() * rest.inverse()
		var yaw: float = atan2(b.z.x, b.z.z)
		if f > 0:
			yaw = last + angle_difference(last, yaw)
		last = yaw
		out.append(Vector3(hips[f].origin.x, yaw, hips[f].origin.z))
	return out


func _roots(g: PackedVector3Array, how: String) -> PackedVector3Array:
	var n: int = g.size()
	var out := PackedVector3Array()
	if how == "idle":
		var mean := Vector3.ZERO
		for p in g:
			mean += p
		mean /= n
		for p in g:
			out.append(mean)
	elif how == "straight":
		var a: Vector3 = g[0]
		var span := Vector2(g[n - 1].x - a.x, g[n - 1].z - a.z)
		var off := Vector2.ZERO
		var yaw := 0.0
		for f in n:
			var w: float = float(f) / (n - 1)
			off += Vector2(g[f].x - (a.x + span.x * w), g[f].z - (a.z + span.y * w))
			yaw += g[f].y
		off /= n
		yaw /= n
		# Facing the way the take goes, not the hips' mean: the game moves
		# the unit along its facing, so a planted foot only stays put if the
		# clip's feet go back along the root's facing. (The crouch walk's hips
		# are turned ~45 deg off its way: faced by them, every planted foot
		# skated sideways ~0.5 m.)
		var goes: float = atan2(span.x, span.y)
		goes = yaw + angle_difference(yaw, goes)
		print("  the hips face %.1f deg off the way they go, on average" % rad_to_deg(angle_difference(goes, yaw)))
		for f in n:
			var w: float = float(f) / (n - 1)
			out.append(Vector3(a.x + span.x * w + off.x, goes, a.z + span.y * w + off.y))
	else:
		var sigma: float = SIGMA_RUN_STOP if how == "run_stop" else SIGMA
		var reach: int = ceili(sigma * 3.0)
		for f in n:
			var sum := Vector3.ZERO
			var total := 0.0
			for k in range(-reach, reach + 1):
				var w: float = exp(-0.5 * (k / sigma) * (k / sigma))
				var at: int = f + k
				var p: Vector3
				if at < 0:
					p = g[0] * 2.0 - g[mini(-at, n - 1)]
				elif at > n - 1:
					p = g[n - 1] * 2.0 - g[maxi(2 * (n - 1) - at, 0)]
				else:
					p = g[at]
				sum += p * w
				total += w
			out.append(sum / total)
	return out


func _xf(p: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, p.y), Vector3(p.x, 0.0, p.z))


## The take named stem + the letter in environment variable `env` (the chosen one when unset).
func _pick(env: String, stem: String, chosen: String = "a") -> String:
	var letter: String = OS.get_environment(env).strip_edges().to_lower()
	return stem + (letter if letter != "" else chosen)


## Take `take` (`name` unless given) baked in place over its roots, into the
## library as `name`, and its LocomotionClip.
func _bake(library: AnimationLibrary, name: String, how: String, take: String = "") -> Resource:
	var src: Animation = _player.get_animation(take if take != "" else name)
	var s: Array = _sample(src)
	var hips: Array[Transform3D] = s[0]
	var parents: Array[Transform3D] = s[1]
	var path: PackedVector3Array = _roots(_ground(hips), how)
	var loops: bool = how != "smoothed" and how != "run_stop"

	var anim := Animation.new()
	anim.length = src.length
	anim.step = 1.0 / FPS
	anim.loop_mode = Animation.LOOP_LINEAR if loops else Animation.LOOP_NONE
	for t in src.get_track_count():
		var bone: String = String(src.track_get_path(t).get_concatenated_subnames())
		var kind: Animation.TrackType = src.track_get_type(t)
		if bone == "" or bone == "Root" or _skeleton.find_bone(bone) < 0:
			continue
		if bone == "Hips" and (kind == Animation.TYPE_POSITION_3D or kind == Animation.TYPE_ROTATION_3D):
			continue
		var copy: int = anim.add_track(kind)
		anim.track_set_path(copy, NodePath("%%GeneralSkeleton:%s" % bone))
		anim.track_set_interpolation_type(copy, src.track_get_interpolation_type(t))
		for k in src.track_get_key_count(t):
			anim.track_insert_key(copy, src.track_get_key_time(t, k), src.track_get_key_value(t, k))
	var pos: int = anim.add_track(Animation.TYPE_POSITION_3D)
	var rot: int = anim.add_track(Animation.TYPE_ROTATION_3D)
	for tr in [pos, rot]:
		anim.track_set_path(tr, NodePath("%GeneralSkeleton:Hips"))
	for f in hips.size():
		var local: Transform3D = parents[f].affine_inverse() * _xf(path[f]).affine_inverse() * hips[f]
		# A Hips position track is kept over the skeleton's motion scale (its hip height).
		anim.position_track_insert_key(pos, f / FPS, local.origin / _skeleton.motion_scale)
		anim.rotation_track_insert_key(rot, f / FPS, local.basis.orthonormalized().get_rotation_quaternion())
	if library.has_animation(name):
		library.remove_animation(name)
	library.add_animation(StringName(name), anim)

	var clip: Resource = ClipScript.new()
	clip.clip = StringName("%s/%s" % [LIBRARY, name])
	clip.loops = loops
	clip.length = anim.length
	var first: Transform3D = _xf(path[0]).affine_inverse()
	for p in path:
		clip.root_positions.append(_basis * (first * _xf(p)).origin)
		clip.root_yaws.append(p.y - path[0].y)
	var last: int = path.size() - 1
	clip.travel = Vector2(clip.root_positions[last].x, clip.root_positions[last].z).length()
	clip.turn = clip.root_yaws[last]
	if loops and clip.length > 0.0:
		clip.speed = clip.travel / clip.length
	print("  %-10s %5.2f s  %5.2f m %7.1f deg  %5.2f m/s  ends at %s" % [name, clip.length, clip.travel,
		rad_to_deg(clip.turn), clip.speed, clip.root_positions[last]])
	return clip


## The pose on `player`'s body at `seconds` into `clip`: POSE_BONES from the skeleton's root.
func _pose(player: AnimationPlayer, skeleton: Skeleton3D, clip: StringName, seconds: float) -> PackedVector3Array:
	player.play(clip)
	player.seek(seconds, true)
	var out := PackedVector3Array()
	for b: String in POSE_BONES:
		out.append(skeleton.get_bone_global_pose(skeleton.find_bone(b)).origin)
	return out


## A clip's leaves_at set to the idle frame whose pose its last frame is
## nearest; a turn's enters_at too, to the one nearest its first.
func _reland(clip: Resource, idle_poses: Array[PackedVector3Array], player: AnimationPlayer,
		skeleton: Skeleton3D, enters: bool) -> void:
	var out: Array = _nearest(idle_poses, _pose(player, skeleton, clip.clip, clip.length))
	clip.leaves_at = out[0]
	var said := "  %-22s leaves at %5.2f s of the idle, %4.1f cm off" % [clip.clip, out[0], out[1] * 100.0]
	clip.enters_at = -1.0
	if enters:
		var into: Array = _nearest(idle_poses, _pose(player, skeleton, clip.clip, 0.0))
		clip.enters_at = into[0]
		said += "; enters at %5.2f s, %4.1f cm off" % [into[0], into[1] * 100.0]
	print(said)


## A loop's strikes: for each foot, the frames it is furthest ahead (model
## +Z, from the skeleton's root), each a peak over the frames half a stride
## either side, refined on a parabola through its neighbours; in time order,
## the left's first. Left and right must take turns.
func _mark_strikes(clip: Resource, player: AnimationPlayer, skeleton: Skeleton3D) -> void:
	var frames: int = roundi(clip.length * FPS)
	var ahead := {"LeftFoot": PackedFloat32Array(), "RightFoot": PackedFloat32Array()}
	for f in frames:
		player.play(clip.clip)
		player.seek(f / FPS, true)
		for foot: String in ahead:
			ahead[foot].append((_basis * skeleton.get_bone_global_pose(skeleton.find_bone(foot)).origin).z)
	var marks: Array = []
	for foot: String in ahead:
		var z: PackedFloat32Array = ahead[foot]
		var reach: int = maxi(2, frames / 6)
		for f in frames:
			var peak := true
			for d in range(-reach, reach + 1):
				if d != 0 and z[posmod(f + d, frames)] > z[f]:
					peak = false
					break
			if not peak:
				continue
			var a: float = z[posmod(f - 1, frames)]
			var c: float = z[posmod(f + 1, frames)]
			var bend: float = a - 2.0 * z[f] + c
			var off: float = 0.0 if is_zero_approx(bend) else clampf(0.5 * (a - c) / bend, -0.5, 0.5)
			marks.append([fposmod((f + off) / FPS, clip.length), foot == "LeftFoot"])
	marks.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	while not marks.is_empty() and not marks[0][1]:
		marks.push_back(marks.pop_front())
	var ok: bool = marks.size() >= 2 and marks.size() % 2 == 0
	for i in marks.size():
		ok = ok and marks[i][1] == (i % 2 == 0)
	clip.strikes = PackedFloat32Array()
	if ok:
		# Each after the one before: past the cycle's end, a cycle on.
		for m: Array in marks:
			clip.strikes.append(m[0] + (clip.length if m[0] < marks[0][0] else 0.0))
	print("  %-16s %s%s" % [clip.clip, clip.strikes, "" if ok else "  NOT MARKED (feet do not take turns)"])


## A clip's foot plants (LocomotionClip.left_plant, right_plant): each
## frame, the ankle carried along the clip's root curve, as the unit moves
## by it; planted where it is within PLANT_HIGH of that ankle's lowest in the clip
## and slower than PLANT_FAST, wholly where within PLANT_LOW and slower than
## PLANT_SLOW, smoothstepped between. Prints how much of the clip each foot
## is down and how far a wholly planted foot still drifts in one plant (what
## the pin will hold still).
func _mark_plants(clip: Resource, player: AnimationPlayer, skeleton: Skeleton3D) -> void:
	var n: int = roundi(clip.length * FPS) + 1
	var feet := {"LeftFoot": PackedVector3Array(), "RightFoot": PackedVector3Array()}
	player.play(clip.clip)
	# A frame either side of the clip (a loop's from the cycle before and
	# after, carried on by its root; a clip's own ends held), for speeds.
	for f in range(-1, n + 1):
		var t: float = f / FPS
		if not clip.loops:
			t = clampf(t, 0.0, clip.length)
		player.seek(fposmod(t, clip.length) if clip.loops else t, true)
		var root: Transform3D = clip.root_at(t)
		for foot: String in feet:
			feet[foot].append(root * (_basis * skeleton.get_bone_global_pose(skeleton.find_bone(foot)).origin))
	var said := "  %-22s" % clip.clip
	for foot: String in feet:
		var at: PackedVector3Array = feet[foot]
		# Each ankle from its own lowest: the two need not ride as low.
		var low: float = INF
		for f in n:
			low = minf(low, at[f + 1].y)
		var w := PackedFloat32Array()
		for f in n:
			# Ground speed by the frames either side (at[f + 1] is frame f).
			var speed: float = Vector2(at[f + 2].x - at[f].x, at[f + 2].z - at[f].z).length() * FPS * 0.5
			var high: float = at[f + 1].y - low
			var still: float = 1.0 - smoothstep(PLANT_SLOW, PLANT_FAST, speed)
			var down: float = 1.0 - smoothstep(PLANT_LOW, PLANT_HIGH, high)
			w.append(still * down)
		var share := 0.0
		var drift := 0.0
		var from: int = -1
		for f in n:
			share += w[f] / n
			if w[f] >= 0.99:
				if from < 0:
					from = f
				drift = maxf(drift, Vector2(at[f + 1].x - at[from + 1].x, at[f + 1].z - at[from + 1].z).length())
			else:
				from = -1
		if foot == "LeftFoot":
			clip.left_plant = w
		else:
			clip.right_plant = w
		said += "  %s down %3.0f%%, drifts %4.1f cm" % [foot.substr(0, foot.length() - 4).to_lower(), share * 100.0, drift * 100.0]
	print(said)


## [seconds, metres]: the idle frame nearest `pose`, and how far its worst joint is.
func _nearest(idle_poses: Array[PackedVector3Array], pose: PackedVector3Array) -> Array:
	var best := 0.0
	var best_gap := INF
	for f in idle_poses.size():
		var gap := 0.0
		for i in pose.size():
			gap = maxf(gap, idle_poses[f][i].distance_to(pose[i]))
		if gap < best_gap:
			best_gap = gap
			best = f / FPS
	return [best, best_gap]
