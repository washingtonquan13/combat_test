extends SceneTree

# Lands the unarmed punches and kicks (tools/locomotion/takes/motifect_combat.glb,
# made by tools/locomotion/mixamo_retarget.py with MOTIFECT_COMBAT=1, from the
# Motifect BVHs in assets/motifect_combat/) in assets/unarmed_animations.tres,
# mounted on every humanoid model as the "Unarmed" library. The Punch row's
# sequence (data/animation_sequences/weapon_punch.tres) cycles through them,
# punch then kick (AnimationPhase.animation_variants).
#
#   godot --headless --path . -s res://tools/locomotion/land_unarmed.gd
#
# IN PLACE, like every clip. The root is the start spot: on the ground between
# the feet at the first frame kept, turned so the striking hand or foot goes
# out along the model's +Z at the impact frame. The take's own hips sway and
# lean is kept about that root (the support foot stays where the take put it);
# what little the take drifts by its end (a few cm) is taken out over the
# recovery, so the unit ends on the spot it struck from.
#
# Each take stands still before and after the strike; the clip is its frames
# FROM to TO (wind-up, impact, recovery), with an "impact" Call Method key at
# IMPACT: the frame the striking limb is furthest out from the hips.

const TAKES := "res://tools/locomotion/takes/motifect_combat.glb"
const MODEL := "res://tools/rig/humanoid_rig_model.tscn"
const OUT := "res://assets/unarmed_animations.tres"
const FPS := 30.0
## The takes carry no fingers (the BVH has none), so the hands hang open
## and a jab reads as a slap. Every clip closes them into the fist the
## existing punch holds at its midpoint: a baked pose, constant per clip.
const FIST_FROM := ["res://assets/weapon_animations.tres", "Punch"]
const FINGERS := ["Thumb", "Index", "Middle", "Ring", "Little"]
## take: [clip name, first frame, impact frame, last frame, striking bone]
const CLIPS := {
	"jab_right": ["Jab_Right", 3, 13, 33, "RightHand"],
	"hook_left": ["Hook_Left", 18, 28, 54, "LeftHand"],
	"front_kick": ["Front_Kick", 16, 37, 57, "RightFoot"],
}

var _skeleton: Skeleton3D
var _player: AnimationPlayer
var _hips: int
var _fist: Dictionary[String, Quaternion] = {}


func _initialize() -> void:
	_land.call_deferred()


func _land() -> void:
	await process_frame
	var takes: Node3D = (load(TAKES) as PackedScene).instantiate()
	root.add_child(takes)
	_skeleton = takes.find_child("GeneralSkeleton", true, false)
	_player = takes.find_children("*", "AnimationPlayer", true, false)[0]
	_hips = _skeleton.find_bone("Hips")
	var fist: Animation = (load(FIST_FROM[0]) as AnimationLibrary).get_animation(FIST_FROM[1])
	for t in fist.get_track_count():
		var finger: String = String(fist.track_get_path(t).get_concatenated_subnames())
		if fist.track_get_type(t) == Animation.TYPE_ROTATION_3D and _is_finger(finger):
			_fist[finger] = fist.rotation_track_interpolate(t, fist.length * 0.5)
	var library := AnimationLibrary.new()
	for take: String in CLIPS:
		if not _player.has_animation(take):
			continue
		library.add_animation(StringName(CLIPS[take][0]), _bake(take))
	var err: Error = ResourceSaver.save(library, OUT)
	print("%s: %s" % [OUT, error_string(err)])
	quit(0 if err == OK else 1)


func _is_finger(bone: String) -> bool:
	return FINGERS.any(func(f: String) -> bool: return bone.contains(f))


func _at(bone: String) -> Vector3:
	return _skeleton.get_bone_global_pose(_skeleton.find_bone(bone)).origin


func _bake(take: String) -> Animation:
	var row: Array = CLIPS[take]
	var from: int = row[1]
	var impact: int = row[2]
	var to: int = row[3]
	var src: Animation = _player.get_animation(take)
	var hips: Array[Transform3D] = []
	var parents: Array[Transform3D] = []
	var feet: PackedVector3Array = []
	var strike := Vector3.ZERO
	_player.play(take)
	for f in range(from, to + 1):
		_player.seek(minf(f / FPS, src.length), true)
		hips.append(_skeleton.get_bone_global_pose(_hips))
		var p: int = _skeleton.get_bone_parent(_hips)
		parents.append(_skeleton.get_bone_global_pose(p) if p >= 0 else Transform3D.IDENTITY)
		feet.append((_at("LeftFoot") + _at("RightFoot")) * 0.5)
		if f == impact:
			strike = _at(row[4]) - hips[-1].origin
	_player.stop()
	var n: int = to - from + 1

	strike.y = 0.0
	var turn := Transform3D(Basis(Vector3.UP, strike.normalized().signed_angle_to(Vector3.BACK, Vector3.UP)), Vector3.ZERO)
	var spot: Vector3 = turn * feet[0]
	var root_inverse := Transform3D(Basis.IDENTITY, Vector3(spot.x, 0.0, spot.z)).affine_inverse()
	# The take's drift by its end, between the feet, taken out from impact on.
	var drift: Vector3 = (turn * feet[n - 1]) - spot
	drift.y = 0.0
	var k_impact: int = impact - from

	var anim := Animation.new()
	anim.length = (n - 1) / FPS
	anim.step = 1.0 / FPS
	anim.loop_mode = Animation.LOOP_NONE
	for t in src.get_track_count():
		var bone: String = String(src.track_get_path(t).get_concatenated_subnames())
		var kind: Animation.TrackType = src.track_get_type(t)
		if bone == "" or bone == "Root" or _skeleton.find_bone(bone) < 0:
			continue
		if bone == "Hips" and (kind == Animation.TYPE_POSITION_3D or kind == Animation.TYPE_ROTATION_3D):
			continue
		if kind != Animation.TYPE_ROTATION_3D or _is_finger(bone):
			continue
		var copy: int = anim.add_track(kind)
		anim.track_set_path(copy, NodePath("%%GeneralSkeleton:%s" % bone))
		for f in range(from, to + 1):
			anim.rotation_track_insert_key(copy, (f - from) / FPS, src.rotation_track_interpolate(t, minf(f / FPS, src.length)))
	for finger: String in _fist:
		var held: int = anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(held, NodePath("%%GeneralSkeleton:%s" % finger))
		anim.rotation_track_insert_key(held, 0.0, _fist[finger])
	var pos: int = anim.add_track(Animation.TYPE_POSITION_3D)
	var rot: int = anim.add_track(Animation.TYPE_ROTATION_3D)
	for tr in [pos, rot]:
		anim.track_set_path(tr, NodePath("%GeneralSkeleton:Hips"))
	var travel := 0.0
	for k in n:
		var placed: Transform3D = root_inverse * turn * hips[k]
		var w: float = clampf(float(k - k_impact) / maxf(n - 1 - k_impact, 1), 0.0, 1.0)
		w = w * w * (3.0 - 2.0 * w)
		placed.origin -= drift * w
		travel = maxf(travel, Vector2(placed.origin.x, placed.origin.z).length())
		var local: Transform3D = parents[k].affine_inverse() * placed
		anim.position_track_insert_key(pos, k / FPS, local.origin / _skeleton.motion_scale)
		anim.rotation_track_insert_key(rot, k / FPS, local.basis.orthonormalized().get_rotation_quaternion())
	var moment: int = anim.add_track(Animation.TYPE_METHOD)
	anim.track_set_path(moment, NodePath(".."))
	anim.track_insert_key(moment, k_impact / FPS, {"method": &"impact", "args": []})
	print("  %s: %.2f s (frames %d-%d), impact %.2f s, strike turned %+.0f deg, end drift %d mm taken out, hips sway <= %.2f m" % [
		row[0], anim.length, from, to, k_impact / FPS, rad_to_deg(strike.normalized().signed_angle_to(Vector3.BACK, Vector3.UP)),
		roundi(drift.length() * 1000), travel])
	return anim
