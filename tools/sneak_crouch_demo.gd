extends "res://tools/item_layer_demo.gd"
## Recorded showcase of sneaking's crouch - NOT a test. The hero stands,
## sneaks (X's toggle_selected_sneaking) into the crouch idle, walks
## crouched, stops, stands back up, walks standing, then sneaks while
## walking. Prints the clip and speed under way.
##
##   tools/render_movie.sh res://tools/sneak_crouch_demo.tscn recordings/bg3/sneak_crouch.avi

var _hero: Unit


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	SelectionManager.select(_hero)
	var ahead: Vector3 = _hero.visual_forward()
	var right: Vector3 = ahead.cross(Vector3.UP)
	_follow(4.5)
	await _wait(1.5)

	_say("Standing idle")
	await _wait(2.0)
	_say("X: sneak - crouch idle")
	SelectionManager.toggle_selected_sneaking()
	await _wait(3.0)
	_say("Walk crouched")
	await _crouch_walk(_hero.global_position + right * 5.0)
	await _wait(2.0)
	_say("X: stand")
	SelectionManager.toggle_selected_sneaking()
	await _wait(2.0)
	_say("Walk standing, X under way: crouches mid-walk")
	var at: Vector3 = _hero.global_position
	_hero.move_to(at - right * 8.0)
	await _wait(1.2)
	SelectionManager.toggle_selected_sneaking()
	while _hero.is_moving():
		await get_tree().physics_frame
	await _wait(2.5)
	get_tree().quit()


func _crouch_walk(to: Vector3) -> void:
	if not _hero.move_to(to):
		_say("move refused")
		return
	var lock: BodyFootLock = _hero.animator().locomotion.foot_lock
	var skeleton: Skeleton3D = lock.get_skeleton() if lock else null
	# Foot slip: how far each foot's ankle moves over the ground while its
	# plant is full (the IK's job is to keep that near 0).
	var feet: Array[int] = []
	if skeleton:
		feet = [skeleton.find_bone(&"LeftFoot"), skeleton.find_bone(&"RightFoot")]
		# NO_IK=1: the same walk with the lock off, for comparison.
		lock.active = OS.get_environment("NO_IK") != "1"
	var from: Array = [null, null]
	var slips: Array[float] = []
	# Sampled once the skeleton's modifiers (the foot lock) have run, so the
	# pose is the one drawn.
	var sample := func() -> void:
		for i in 2:
			var w: float = lock.left_plant if i == 0 else lock.right_plant
			var p: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(feet[i])).origin
			if w >= 0.9 and from[i] == null:
				from[i] = p
			elif w < 0.9 and from[i] != null:
				slips.append(Vector2(p.x - from[i].x, p.z - from[i].z).length())
				from[i] = null
	if skeleton:
		skeleton.skeleton_updated.connect(sample)
	while _hero.is_moving():
		await get_tree().physics_frame
	if skeleton:
		skeleton.skeleton_updated.disconnect(sample)
	if not slips.is_empty():
		var total: float = 0.0
		for s in slips:
			total += s
		print("  FOOT SLIP over %d plants: mean %.1f cm, worst %.1f cm" % [slips.size(), total / slips.size() * 100.0, slips.max() * 100.0])


## The camera on the hero, `distance` away, following.
func _follow(distance: float) -> void:
	var camera: CRPGCamera = get_tree().root.find_children("*", "CRPGCamera", true, false)[0]
	camera.focus_target = _hero
	camera.target_anchor_offset = Vector3.ZERO
	camera.target_distance = distance
	camera.target_yaw = camera.current_yaw + 70.0
