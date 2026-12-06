extends AiTestCase
## Invisible is a status whose own rule says what breaks it: Invisibility
## ends on an attack or a cast, Greater Invisibility on nothing the unit
## does. While on, no eye sees the unit: no hostile can single it out, and
## Hide holds even in the open. A party member stays drawn to the player,
## see-through and shimmering (InvisibleLook).


const ROUTER_SCRIPT: GDScript = preload("res://systems/indicator_system/ground_click_target.gd")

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
	PartyManager.add_member(caster)
	var body: MeshInstance3D = _a_body_mesh(caster)
	check("SETUP: the caster has a body mesh", body != null)
	if body == null:
		return

	# Cast the way the player does: armed, then a click on oneself.
	var router: ClickRouter = ROUTER_SCRIPT.new()
	_spawn_parent().add_child(router)
	router.set_process(false)
	SelectionManager.select(caster, false)
	caster.reset_turn_actions()
	AbilityManager.arm(INVISIBILITY)
	router.click_unit(caster)
	AbilityManager.disarm()
	while caster.is_busy():
		await caster.became_idle
	check("clicking oneself with Invisibility armed leaves one invisible", caster.is_invisible())
	check("a party member's body shows see-through and shimmering",
			body.transparency > 0.0 and body.material_overlay == InvisibleLook.material())
	check("a hostile can't single it out", not foe.can_target_hostile(caster))
	check("no hostile spots it, eyes on it in the open", not DetectionManager.spotted_by_any(caster, true))
	await _use(caster, HIDE, caster)
	check("Hide holds in the open, and doesn't end it", caster.is_hidden() and caster.is_invisible())

	await _use(caster, melee(), foe)
	check("an attack ends Invisibility", not caster.is_invisible())
	check("and the body is solid again", body.transparency == 0.0 and body.material_overlay == null)

	caster.apply_status(GREATER)
	await _use(caster, melee(), foe)
	check("an attack doesn't end Greater Invisibility", caster.is_invisible())

	CombatManager.end_combat(&"", fight)
	CombatAi.ai_factions = saved_ai
	PartyManager.remove_member(caster)
	free_spawned()


func _a_body_mesh(unit: Unit) -> MeshInstance3D:
	var model := unit.get_node_or_null("CharacterModel")
	if model == null:
		return null
	for node in model.find_children("*", "MeshInstance3D", true, false):
		if node != unit.highlight_mesh and (node as MeshInstance3D).mesh != null:
			return node
	return null


## Uses ability and waits out its animation, so the next use isn't refused
## as busy.
func _use(unit: Unit, ability: Ability, target) -> void:
	unit.reset_turn_actions()
	await unit.use_ability(ability, target)
	while unit.is_busy():
		await unit.became_idle
