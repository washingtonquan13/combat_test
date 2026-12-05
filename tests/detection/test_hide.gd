extends AiTestCase
## BG3's Hide in a fight: a Stealth check against every hostile that could
## see the unit. Unseen, it is Hidden: no hostile can single it out, and it
## is revealed by its next attack.


var DARKNESS: Ability = load("res://data/abilities/darkness.tres")
var HIDE: Ability = load("res://data/abilities/hide.tres")


func wants_world() -> bool:
	return true


func run() -> void:
	var saved_ai: Array[StringName] = CombatAi.ai_factions.duplicate()
	CombatAi.ai_factions = [] as Array[StringName]
	var foe: Unit = spawn_unit(&"enemy", 12, 12, 20, [melee()], Vector3.ZERO)
	var hider: Unit = spawn_unit(&"player", 12, 12, 20, [melee()], Vector3(0.0, 0.0, -1.5))
	foe.snap_face_point(hider.global_position)
	var fight: Encounter = CombatManager.start_combat([hider, foe] as Array[Unit])
	await get_tree().process_frame
	if fight.current_unit != hider:
		CombatManager.end_turn(fight.current_unit)
		await get_tree().process_frame

	# The foe looks away; a bystander outside the party watches.
	foe.snap_face_point(foe.global_position + Vector3(0.0, 0.0, 10.0))
	var bystander: Unit = spawn_unit(&"neutral", 12, 12, 20, [melee()], Vector3(1.5, 0.0, -1.5))
	bystander.snap_face_point(hider.global_position)
	await hider.use_ability(HIDE, hider)
	check("in the open, a neutral's eyes are enough to fail Hide", not hider.is_hidden())
	bystander.snap_face_point(hider.global_position + Vector3(10.0, 0.0, 0.0))
	foe.snap_face_point(hider.global_position)
	hider.reset_turn_actions()

	await hider.use_ability(HIDE, hider)
	check("in the open, under a hostile's eyes, Hide fails", not hider.is_hidden())

	SurfaceManager.spawn((DARKNESS.effects[0] as SpawnSurfaceEffect).surface,
		hider.global_position + Vector3.UP * Shadows.LIFT, 1.0, hider)
	await get_tree().process_frame
	hider.reset_turn_actions()
	await hider.use_ability(HIDE, hider)
	check("in darkness, Hide succeeds", hider.is_hidden() and hider.is_sneaking())
	check("a hostile can't single it out", not foe.can_target_hostile(hider))
	check("the AI's nearest hostile skips it", UnitQuery.nearest_hostile(get_tree(), foe) != hider)

	var saved: Dictionary = hider.save_state()
	DetectionManager.reveal(hider)
	hider.load_state(saved)
	hider.sneaking = false
	check("loaded Hidden is wired: standing up drops it", not hider.is_hidden())
	hider.apply_status(DetectionManager.hidden_status())

	hider.reset_turn_actions()
	await hider.use_ability(melee(), foe)
	check("its attack reveals it", not hider.is_hidden() and not hider.is_sneaking())

	SurfaceManager.expire_all_clouds(WorldManager.context_for(hider))
	CombatManager.end_combat(&"", fight)
	CombatAi.ai_factions = saved_ai
	free_spawned()
