extends AiTestCase
## What is held rides a bone of its own under the hand (SocketSpec.own_bone),
## so a clip can turn it in the fist; a clip that does not leaves it at rest.
##
## 1. The thrust turns the sword in the hand and lands its point ahead.
## 2. Cut off halfway, the next clip brings the sword back to its rest hold.
## 3. The other hand's thrust (ClipMirror) turns the other hand's sword.
## 4. Every one-handed sword stance holds as it always did.
## 5. The slash crosses straight ahead, in reach, on its hit key.

const THRUST: StringName = &"Attack/Thrust"
const SLASH: StringName = &"Attack/Slash"
const BLADE: float = 0.823
const BODIES: Array[String] = ["cc_male_model", "vitruvian_harpy_model", "vitruvian_m1_model", "vitruvian_w5_model"]


func run() -> void:
	for scene: String in BODIES:
		var path: String = "res://scenes/character_models/%s.tscn" % scene
		if not ResourceLoader.exists(path) or not _loads(path):
			continue
		await _check(scene, load(path).instantiate())


## The Vitruvian bodies are not in git: a checkout without them skips them.
func _loads(path: String) -> bool:
	for file: String in ResourceLoader.get_dependencies(path):
		if not ResourceLoader.exists(file.get_slice("::", 2) if file.contains("::") else file):
			return false
	return true


func _check(label: String, model: CharacterModel) -> void:
	add_child(model)
	var player: AnimationPlayer = model.resolve_animation_player()
	var skeleton: Skeleton3D = model._find_skeleton(model)
	var mirrored := AnimationLibrary.new()
	if not player.has_animation(THRUST):
		check("%s: has the thrust" % label, false)
		return
	mirrored.add_animation(&"Thrust", ClipMirror.mirrored(player.get_animation(THRUST), skeleton))
	player.add_animation_library(&"Mirror", mirrored)
	var tree: BodyAnimationTree = BodyAnimationTree.attach(player)
	var right: int = skeleton.find_bone("RightHandGrip")
	var left: int = skeleton.find_bone("LeftHandGrip")
	check("%s: each hand has a grip bone" % label, right != -1 and left != -1)
	check("%s: the weapon sits in the fist" % label, model.main_hand_grip.position.length() < 0.15, str(model.main_hand_grip.position))
	if right == -1 or left == -1:
		model.queue_free()
		return
	var hit: float = _moment(player.get_animation(THRUST))

	tree.play(&"Weapon/Stance_Sword", 0.0)
	tree.seek(0.1, true)
	check("%s: a stance leaves the sword as it is held" % label, _turn(skeleton, right) < 0.1)

	tree.play(THRUST, 0.0)
	tree.seek(hit, true)
	var tip: Vector3 = _tip(model, model.main_hand_grip)
	check("%s: the thrust turns the sword in the hand" % label, _turn(skeleton, right) > 5.0, "%.1f deg" % _turn(skeleton, right))
	check("%s: the point lands straight ahead, in reach" % label, absf(tip.x) < 0.3 and tip.z > 1.4 and tip.z < 2.3, str(tip))

	tree.play(&"Weapon/Stance_Sword", 0.2)
	for i in 40:
		await get_tree().process_frame
	check("%s: cut off, the sword goes back to its hold" % label, _turn(skeleton, right) < 0.1, "%.1f deg" % _turn(skeleton, right))

	tree.play(SLASH, 0.0)
	tree.seek(_moment(player.get_animation(SLASH)), true)
	var cut: Vector3 = _tip(model, model.main_hand_grip)
	check("%s: the slash crosses straight ahead, in reach" % label, absf(cut.x) < 0.3 and cut.z > 1.3 and cut.z < 2.0, str(cut))

	tree.play(&"Mirror/Thrust", 0.0)
	tree.seek(hit, true)
	var other: Vector3 = _tip(model, model.off_hand_grip)
	check("%s: the left hand's thrust is the right's in a mirror" % label,
		_turn(skeleton, left) > 5.0 and _turn(skeleton, right) < 0.1 and other.distance_to(tip * Vector3(-1, 1, 1)) < 0.06, "%s, %s" % [tip, other])
	model.queue_free()
	await get_tree().process_frame


func _turn(skeleton: Skeleton3D, bone: int) -> float:
	return rad_to_deg(skeleton.get_bone_pose_rotation(bone).angle_to(Quaternion.IDENTITY))


func _tip(model: CharacterModel, grip: Node3D) -> Vector3:
	var skeleton: Skeleton3D = model._find_skeleton(model)
	skeleton.force_update_all_bone_transforms()
	var ride: int = skeleton.find_bone((grip.get_parent() as BoneAttachment3D).bone_name)
	return model.global_transform.affine_inverse() * skeleton.global_transform * skeleton.get_bone_global_pose(ride) * grip.transform * Vector3(0.0, BLADE, 0.0)


func _moment(clip: Animation) -> float:
	for track in clip.get_track_count():
		if clip.track_get_type(track) == Animation.TYPE_METHOD:
			return clip.track_get_key_time(track, 0)
	return 0.0
