extends AiTestCase
## LAB CHECK (not part of tests/): Water Orb cast through the real
## UnitCombat path into a real world. Run water_orb_ability_check.tscn.
## Confirms the effects land on the slam (the impact signal), not at cast:
## damage, prone, water laid, fire put out.

const ORB := preload("res://data/abilities/water_orb.tres")
const FIRE := preload("res://data/surfaces/fire.tres")
const WATER := preload("res://data/surfaces/water.tres")
const PRONE := preload("res://data/statuses/knocked_prone.tres")
const OrbScript := preload("res://scenes/vfx/water_orb/water_orb.gd")
const AIM := Vector3(8.0, 0.0, 0.0)


func wants_world() -> bool:
	return true


func run() -> void:
	var delay = null
	for step: Resource in (ORB.cast_vfx.steps as Array):
		if step.get_script() == preload("res://systems/ability_system/delay_step.gd"):
			delay = step
	check("cast_vfx delay matches the orb's hit time",
		delay != null and absf(delay.duration - OrbScript.hit_time()) < 0.005,
		"delay %.4f vs hit %.4f" % [delay.duration if delay else -1.0, OrbScript.hit_time()])

	var caster: Unit = spawn_unit(&"player", 12, 12, 20, [melee(), ORB], Vector3.ZERO)
	var foe: Unit = spawn_unit(&"enemy", 12, 3, 40, [melee()], AIM + Vector3(0.6, 0.0, 0.0))
	var friend: Unit = spawn_unit(&"player", 12, 12, 40, [melee()], AIM + Vector3(-0.5, 0.0, 1.2))
	await get_tree().process_frame
	var context: WorldContext = WorldManager.context_for(caster)

	SurfaceManager.spawn(FIRE, AIM, 2.0, null)
	await get_tree().process_frame
	check("SETUP: fire burns at the aim point", SurfaceManager.surface_at(AIM, context) == FIRE)

	var foe_hp: int = foe.get_pool(StatIds.HP)
	var friend_hp: int = friend.get_pool(StatIds.HP)
	var t0 := Time.get_ticks_msec()
	# use_ability is a coroutine that returns once the whole use has
	# played out; not awaited so the frames before the slam can be watched.
	caster.use_ability(ORB, AIM)
	var action: AbilityAction = caster.current_action
	check("SETUP: an action is running", action != null)
	if action == null:
		return
	var marks := {"released": -1, "impact": -1, "hp": -1, "water": -1}
	action.released.connect(func(): marks.released = Time.get_ticks_msec() - t0)
	action.impacted.connect(func(): marks.impact = Time.get_ticks_msec() - t0)

	var orb_node: Node3D = null
	var orb_clock := {"at_impact": -1.0}
	var worst_frame := 0.0
	action.impacted.connect(func():
		var o := _find_orb(get_tree().root)
		if o:
			orb_clock.at_impact = o._t)
	while Time.get_ticks_msec() - t0 < 7000:
		await get_tree().process_frame
		worst_frame = maxf(worst_frame, get_process_delta_time())
		var now := Time.get_ticks_msec() - t0
		if orb_node == null:
			orb_node = _find_orb(get_tree().root)
		if marks.hp < 0 and foe.get_pool(StatIds.HP) != foe_hp:
			marks.hp = now
		if marks.water < 0 and SurfaceManager.surface_at(AIM, context) == WATER:
			marks.water = now
		if marks.impact >= 0 and marks.hp >= 0 and marks.water >= 0 and now > marks.impact + 300:
			break

	print("    timings (ms from use_ability): released %d, impact %d, damage seen %d, water seen %d" % [
		marks.released, marks.impact, marks.hp, marks.water])
	check("the orb scene is spawned into the world", orb_node != null)
	if orb_node:
		print("    orb node at %s" % orb_node.global_position)
		check("the orb forms over the aim point", orb_node.global_position.distance_to(AIM) < 0.05,
			str(orb_node.global_position))
	check("the impact signal fired", marks.impact >= 0)
	# Both the DelayStep timer and the orb's own clock count real time, so
	# a hitch stretches both alike; what matters is that the signal comes
	# when the orb itself is at its ground hit.
	print("    orb clock at impact signal %.3f s (hit_time %.3f), worst frame %.3f s, release->impact %d ms" % [
		orb_clock.at_impact, OrbScript.hit_time(), worst_frame, marks.impact - marks.released])
	check("the impact signal comes as the orb hits the ground (its own clock)",
		absf(orb_clock.at_impact - OrbScript.hit_time()) < maxf(0.1, worst_frame + 0.02),
		"orb at %.3f s" % orb_clock.at_impact)
	check("no damage before the impact signal", marks.hp >= marks.impact and marks.impact >= 0,
		"hp at %d, impact at %d" % [marks.hp, marks.impact])
	check("no water before the impact signal", marks.water >= marks.impact and marks.impact >= 0,
		"water at %d, impact at %d" % [marks.water, marks.impact])
	print("    foe HP %d -> %d, friend HP %d -> %d" % [foe_hp, foe.get_pool(StatIds.HP),
		friend_hp, friend.get_pool(StatIds.HP)])
	check("the foe takes crushing damage", foe.get_pool(StatIds.HP) < foe_hp)
	check("the ally is caught too", friend.get_pool(StatIds.HP) < friend_hp)
	check("the foe (DX 3) is knocked prone", foe.has_status(PRONE))
	print("    ally prone: %s (allies never resist, status_effect.gd)" % friend.has_status(PRONE))
	check("water now lies where the fire was", SurfaceManager.surface_at(AIM, context) == WATER)
	var fire_left := 0
	for x in range(-2, 3):
		for z in range(-2, 3):
			if SurfaceManager.surface_at(AIM + Vector3(x, 0, z) * 0.9, context) == FIRE:
				fire_left += 1
	check("no fire is left in the area", fire_left == 0, "%d sample points still burn" % fire_left)
	free_spawned()


func _find_orb(n: Node) -> Node3D:
	if n is Node3D and n.get_script() == OrbScript:
		return n
	for c in n.get_children():
		var f := _find_orb(c)
		if f:
			return f
	return null
