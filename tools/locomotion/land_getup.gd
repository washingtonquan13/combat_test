extends SceneTree

# Lands the two Mixamo get-ups (tools/locomotion/takes/mixamo_getup.glb, made
# by tools/locomotion/mixamo_retarget.py with GETUP=1) in
# assets/getup_animations.tres as Get_Up_Back and Get_Up_Front: what a thrown
# unit stands with once its limp body has come to rest (LimpBody).
#
#   godot --headless --path . -s res://tools/locomotion/land_getup.gd
#
# IN PLACE, like every clip. The root is where the take ends standing: under
# its Hips on the last frame, on the ground, facing the way the Hips face
# there (turned onto the model's +Z). So the clip starts lying a little off
# the root and ends on it, standing.
#
# Each take lies still before it moves and idles after it stands; the clip is
# its frames FROM[name] to TO[name].
#
# Metadata, read by LimpBody to lay the unit under its limp body:
#   lie_offset   the Hips at the first frame, from the root (model space).
#   lie_heading  the way the body lies at the first frame, Hips to head,
#                radians about Y off +Z.
#   lie_hips     the Hips' basis at the first frame (model space).

const TAKES := "res://tools/locomotion/takes/mixamo_getup.glb"
const MODEL := "res://tools/rig/humanoid_rig_model.tscn"
const OUT := "res://assets/getup_animations.tres"
const FPS := 30.0
## The first frame kept of each take.
const FROM := {"get_up_back": 85, "get_up_front": 45}
## The last frame kept: standing, before the take idles on.
const TO := {"get_up_back": 195, "get_up_front": 195}
const NAMES := {"get_up_back": "Get_Up_Back", "get_up_front": "Get_Up_Front"}

var _skeleton: Skeleton3D
var _player: AnimationPlayer
var _hips: int
var _head: int
var _hero: Skeleton3D


func _initialize() -> void:
	_land.call_deferred()


func _land() -> void:
	await process_frame
	var model: Node3D = (load(MODEL) as PackedScene).instantiate()
	root.add_child(model)
	_hero = model.find_child("GeneralSkeleton", true, false)
	var takes: Node3D = (load(TAKES) as PackedScene).instantiate()
	root.add_child(takes)
	_skeleton = takes.find_child("GeneralSkeleton", true, false)
	_player = takes.find_children("*", "AnimationPlayer", true, false)[0]
	_hips = _skeleton.find_bone("Hips")
	_head = _skeleton.find_bone("Head")
	var library: AnimationLibrary = load(OUT) if ResourceLoader.exists(OUT) else AnimationLibrary.new()
	for take: String in NAMES:
		var from: int = int(OS.get_environment("FROM_" + take.to_upper())) if OS.has_environment("FROM_" + take.to_upper()) else FROM[take]
		var anim: Animation = _bake(take, from)
		if library.has_animation(NAMES[take]):
			library.remove_animation(NAMES[take])
		library.add_animation(StringName(NAMES[take]), anim)
	var err: Error = ResourceSaver.save(library, OUT)
	print("%s: %s" % [OUT, error_string(err)])
	quit(0 if err == OK else 1)


func _bake(take: String, from: int) -> Animation:
	var src: Animation = _player.get_animation(take)
	var n: int = mini(roundi(src.length * FPS), TO[take]) + 1
	var hips: Array[Transform3D] = []
	var parents: Array[Transform3D] = []
	var heads: PackedVector3Array = []
	_player.play(take)
	for f in n:
		_player.seek(minf(f / FPS, src.length), true)
		hips.append(_skeleton.get_bone_global_pose(_hips))
		var p: int = _skeleton.get_bone_parent(_hips)
		parents.append(_skeleton.get_bone_global_pose(p) if p >= 0 else Transform3D.IDENTITY)
		heads.append(_skeleton.get_bone_global_pose(_head).origin)
	_player.stop()
	var said := ""
	for f in range(0, n, 10):
		said += " %d:%.2f" % [f, hips[f].origin.y]
	print("%s, %d frames. Hips height:%s" % [take, n, said])

	var last: Transform3D = hips[n - 1]
	var ahead := Vector3(last.basis.z.x, 0.0, last.basis.z.z).normalized()
	var turn := Transform3D(Basis(Vector3.UP, ahead.signed_angle_to(Vector3.BACK, Vector3.UP)), Vector3.ZERO)
	var stood: Vector3 = turn * last.origin
	var root_inverse := Transform3D(Basis.IDENTITY, Vector3(stood.x, 0.0, stood.z)).affine_inverse()

	var start: float = from / FPS
	var anim := Animation.new()
	anim.length = (n - 1) / FPS - start
	anim.step = 1.0 / FPS
	anim.loop_mode = Animation.LOOP_NONE
	for t in src.get_track_count():
		var bone: String = String(src.track_get_path(t).get_concatenated_subnames())
		var kind: Animation.TrackType = src.track_get_type(t)
		if bone == "" or bone == "Root" or _skeleton.find_bone(bone) < 0:
			continue
		if bone == "Hips" and (kind == Animation.TYPE_POSITION_3D or kind == Animation.TYPE_ROTATION_3D):
			continue
		if kind != Animation.TYPE_POSITION_3D and kind != Animation.TYPE_ROTATION_3D and kind != Animation.TYPE_SCALE_3D:
			continue
		var copy: int = anim.add_track(kind)
		anim.track_set_path(copy, NodePath("%%GeneralSkeleton:%s" % bone))
		anim.track_set_interpolation_type(copy, src.track_get_interpolation_type(t))
		for f in range(from, n):
			var time: float = minf(f / FPS, src.length)
			var value: Variant
			match kind:
				Animation.TYPE_POSITION_3D:
					value = src.position_track_interpolate(t, time)
				Animation.TYPE_ROTATION_3D:
					value = src.rotation_track_interpolate(t, time)
				_:
					value = src.scale_track_interpolate(t, time)
			anim.track_insert_key(copy, minf((f - from) / FPS, anim.length), value)
	var pos: int = anim.add_track(Animation.TYPE_POSITION_3D)
	var rot: int = anim.add_track(Animation.TYPE_ROTATION_3D)
	for tr in [pos, rot]:
		anim.track_set_path(tr, NodePath("%GeneralSkeleton:Hips"))
	var first := Transform3D.IDENTITY
	for f in range(from, n):
		var placed: Transform3D = root_inverse * turn * hips[f]
		if f == from:
			first = placed
		var local: Transform3D = parents[f].affine_inverse() * placed
		var time: float = minf((f - from) / FPS, anim.length)
		anim.position_track_insert_key(pos, time, local.origin / _skeleton.motion_scale)
		anim.rotation_track_insert_key(rot, time, local.basis.orthonormalized().get_rotation_quaternion())
	var to_head: Vector3 = (root_inverse * turn * heads[from]) - first.origin
	anim.set_meta("lie_offset", first.origin)
	anim.set_meta("lie_heading", atan2(to_head.x, to_head.z))
	anim.set_meta("lie_hips", first.basis.orthonormalized())
	print("  %s: %.2f s from frame %d; lies %s from the root, head %+.0f deg, hips' front y %+.2f" % [NAMES[take],
		anim.length, from, first.origin.snapped(Vector3.ONE * 0.01), rad_to_deg(atan2(to_head.x, to_head.z)),
		first.basis.z.normalized().y])
	return anim
