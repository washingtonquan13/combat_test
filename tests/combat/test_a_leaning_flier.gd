extends AiTestCase
## A body that leans into its flight (FlightDriver): the climb waits for the
## takeoff clip's push, a long move leans over, cruises and comes out of it
## on its point, a short one drifts in the hover, the landing meets the
## ground on the clip's own touchdown, and a sword blow in the air is the
## air's own.

const BODY := "res://scenes/character_models/vitruvian_m1_model.tscn"


func run() -> void:
	for file: String in ResourceLoader.get_dependencies(BODY):
		if not ResourceLoader.exists(file.get_slice("::", 2) if file.contains("::") else file):
			return  # the Vitruvian bodies are not in git
	var fly: Ability = load("res://data/abilities/fly.tres")
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = load("res://data/units/npcs/vitruvian_m1.tres")
	_spawn_parent().add_child(unit)
	unit.set_abilities([fly] as Array[Ability])
	unit.set_base_stat(StatIds.FP, 20 - floori(unit.get_stat(StatIds.HT)))
	unit.set_pool(StatIds.FP, 20)
	unit.reset_turn_actions()
	var animator: UnitAnimator = unit.animator()
	await get_tree().process_frame
	check("SETUP: the body leans", animator.flight != null)
	if animator.flight == null:
		unit.queue_free()
		return
	var shows := func() -> String: return String(animator.playback.current_animation)

	unit.use_ability(fly, unit)
	await _ticks(45)
	check("0.75 s in, it is still gathering itself on the ground", unit.global_position.y < 0.01, "y=%.2f" % unit.global_position.y)
	check("the takeoff shows", shows.call() == "Float/Takeoff", shows.call())
	await _ticks(60)
	check("then it is up", unit.global_position.y > 2.9, "y=%.2f" % unit.global_position.y)
	await _ticks(40)

	var far: Dictionary = await _fly(unit, animator, 8.0)
	check("a long move leans over, cruises, and comes out of it", far.shown == ["Float/Lean_Start", "Float/Lean", "Float/Lean_Stop"], str(far.shown))
	check("it arrives", far.short < 0.2, "%.2f m short" % far.short)
	check("it picks up speed, and never passes its own", far.first < 0.2 and far.top <= unit.move_speed + 0.01 and far.top > unit.move_speed * 0.95,
		"first %.2f, top %.2f m/s" % [far.first, far.top])
	check("it slows onto its point", far.last < unit.move_speed * 0.5, "last %.2f m/s" % far.last)
	check("it takes little longer than at full speed", far.seconds < 8.0 / unit.move_speed + 1.0, "%.2f s" % far.seconds)
	await _ticks(110)
	check("and hovers", shows.call() == "Float/Hover", shows.call())

	var near: Dictionary = await _fly(unit, animator, 1.0)
	check("a short move drifts in the hover", near.shown == ["Float/Hover"], str(near.shown))
	check("and arrives", near.short < 0.2, "%.2f m short" % near.short)

	var skeleton: Skeleton3D = animator._hands.get_parent()
	var finger: int = skeleton.find_bone("RightMiddleProximal")
	var empty: Quaternion = await _drawn(skeleton, finger)
	unit.equip_item(EquipSlot.Slot.SET_1_MAIN_HAND, ItemInstance.new(load("res://data/items/iron_sword.tres")))
	unit.weapons_sheathed = false
	await _ticks(60)
	check("SETUP: hovering, sword drawn", shows.call() == "Float/Hover" and animator._stance != &"", "%s %s" % [shows.call(), animator._stance])
	var closed: Quaternion = await _drawn(skeleton, finger)
	check("the hand closes round the sword", rad_to_deg(empty.angle_to(closed)) > 15.0, "%.0f deg" % rad_to_deg(empty.angle_to(closed)))

	check("a swing in the air is the air's own", _first_clip(animator, &"attack.swing") == "Attack/Slash_Air", _first_clip(animator, &"attack.swing"))
	check("so is a thrust", _first_clip(animator, &"attack.thrust") == "Attack/Thrust_Air", _first_clip(animator, &"attack.thrust"))
	for clip: String in ["Attack/Slash_Air", "Attack/Thrust_Air"]:
		check("%s is on the body" % clip, animator.playback.has_animation(clip))

	await _a_blow_from_above(unit, animator, skeleton)

	unit.use_ability(fly, unit)
	var met: float = -1.0
	for i in 120:
		await get_tree().physics_frame
		if met < 0.0 and unit.global_position.y < 0.02:
			met = animator.playback.current_animation_position
			check("it comes in on the landing, not the hover", shows.call() == "Float/Land", shows.call())
	check("its feet meet the ground where the clip says", absf(met - 0.5) < 0.12, "%.2f s in" % met)
	await _ticks(40)
	check("on the ground a swing is the ground's", _first_clip(animator, &"attack.swing") == "Attack/Slash", _first_clip(animator, &"attack.swing"))
	unit.queue_free()


## Three metres up, a blow's body comes down to somebody on the ground, is
## there at the impact, and goes home; the unit itself never moves.
func _a_blow_from_above(unit: Unit, animator: UnitAnimator, skeleton: Skeleton3D) -> void:
	var foe: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	foe.definition = load("res://data/units/npcs/vitruvian_m2.tres")
	_spawn_parent().add_child(foe)
	var up: Vector3 = unit.global_position
	foe.global_position = Vector3(up.x, 0.0, up.z) + unit.visual_forward() * 0.9
	var hips: int = skeleton.find_bone("Hips")
	for clip: String in ["Attack/Slash_Air", "Attack/Thrust_Air"]:
		var animation: Animation = animator.animation_player.get_animation(clip)
		check("%s says when it lunges" % clip, AirLunge.fits(animation))
		animator._play(clip, 0.1)
		animator._air_lunge.toward(foe, StringName(clip), animation)
		var reach: float = animation.get_marker_time(AirLunge.REACH)
		var fastest: float = 0.0
		var was: Vector3 = Vector3.ZERO
		for i in 240:
			await get_tree().physics_frame
			var now: Vector3 = animator._air_lunge.offset
			fastest = maxf(fastest, was.distance_to(now) * Engine.physics_ticks_per_second)
			was = now
			if animator.playback.current_animation_position >= reach + 0.05:
				break
		check("%s: it falls there, it does not jump" % clip, fastest < 9.0, "%.1f m/s" % fastest)
		await skeleton.skeleton_updated
		var low: float = (skeleton.global_transform * skeleton.get_bone_global_pose(hips)).origin.y
		await get_tree().physics_frame
		check("%s: the body is down beside them at the impact" % clip, low > 0.7 and low < 1.8, "hips at %.2f" % low)
		var level := Vector3(animator._air_lunge.offset.x, 0.0, animator._air_lunge.offset.z)
		check("and has made itself room", level.dot(unit.visual_forward()) < -0.2, "%.2f" % level.dot(unit.visual_forward()))
		check("the unit has not moved", unit.global_position.is_equal_approx(up))
		await _ticks(ceili((animation.length - reach) * Engine.physics_ticks_per_second))
		check("then it is home", animator._air_lunge.offset.length() < 0.01, "%.2f m off" % animator._air_lunge.offset.length())
	foe.queue_free()
	await get_tree().process_frame


func _first_clip(animator: UnitAnimator, motion: StringName) -> String:
	return animator._sequence_for(motion).phases[0].animation_name


## The bone as drawn, after every modifier.
func _drawn(skeleton: Skeleton3D, bone: int) -> Quaternion:
	await skeleton.skeleton_updated
	var drawn: Quaternion = skeleton.get_bone_pose_rotation(bone)
	await get_tree().physics_frame  # out of the skeleton's own update
	return drawn


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## Flies `metres` level, straight ahead, and says how it went.
func _fly(unit: Unit, animator: UnitAnimator, metres: float) -> Dictionary:
	var from: Vector3 = unit.global_position
	var to: Vector3 = from + Vector3(0, 0, metres)
	unit._movement._begin_route({"path": PackedVector3Array([from, to]), "cumulative_cost": PackedFloat32Array([0.0, metres])})
	var shown: Array = []
	var speeds: Array[float] = []
	var was: Vector3 = from
	for i in 600:
		var clip := String(animator.playback.current_animation)
		if shown.is_empty() or shown[-1] != clip:
			shown.append(clip)
		await get_tree().physics_frame
		if not unit.is_moving():
			break
		speeds.append(was.distance_to(unit.global_position) * Engine.physics_ticks_per_second)
		was = unit.global_position
	return {"shown": shown, "short": unit.global_position.distance_to(to), "first": speeds[1], "top": speeds.max(), "last": speeds[-1],
		"seconds": speeds.size() / float(Engine.physics_ticks_per_second)}
