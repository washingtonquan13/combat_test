extends AiTestCase
## Invisible is a status whose own rule says what breaks it: Invisibility
## ends on an attack or a cast, Greater Invisibility on nothing the unit
## does. While on, no eye sees the unit: no hostile can single it out, and
## Hide holds even in the open.


var HIDE: Ability = load("res://data/abilities/hide.tres")
var INVISIBILITY: Ability = load("res://data/abilities/invisibility.tres")
var GREATER: StatusEffect = load("res://data/statuses/greater_invisible.tres")


func wants_world() -> bool:
	return true


func run() -> void:
	var saved_ai: Array[StringName] = CombatAi.ai_factions.duplicate()
	CombatAi.ai_factions = [] as Array[StringName]
	var foe: Unit = spawn_unit(&"enemy", 12, 12, 20, [melee()], Vector3.ZERO)
	var caster: Unit = spawn_unit(&"player", 12, 12, 20, [melee(), INVISIBILITY], Vector3(0.0, 0.0, -1.5))
	foe.snap_face_point(caster.global_position)
	var fight: Encounter = CombatManager.start_combat([caster, foe] as Array[Unit])
	await get_tree().process_frame
	if fight.current_unit != caster:
		CombatManager.end_turn(fight.current_unit)
		await get_tree().process_frame

	await _use(caster, INVISIBILITY, caster)
	check("casting Invisibility on oneself leaves one invisible", caster.is_invisible())
	check("a hostile can't single it out", not foe.can_target_hostile(caster))
	check("no hostile spots it, eyes on it in the open", not DetectionManager.spotted_by_any(caster, true))
	await _use(caster, HIDE, caster)
	check("Hide holds in the open, and doesn't end it", caster.is_hidden() and caster.is_invisible())

	await _use(caster, melee(), foe)
	check("an attack ends Invisibility", not caster.is_invisible())

	caster.apply_status(GREATER)
	await _use(caster, melee(), foe)
	check("an attack doesn't end Greater Invisibility", caster.is_invisible())

	CombatManager.end_combat(&"", fight)
	CombatAi.ai_factions = saved_ai
	free_spawned()


## Uses ability and waits out its animation, so the next use isn't refused
## as busy.
func _use(unit: Unit, ability: Ability, target) -> void:
	unit.reset_turn_actions()
	await unit.use_ability(ability, target)
	while unit.is_busy():
		await unit.became_idle
