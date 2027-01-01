extends AiTestCase
## A person with a fight expression wears it from the start of a fight to its
## end, or until they go down; an expression asked for goes first, a blink
## still shuts the lids, and nobody else's face changes.

const Glow := preload("res://systems/unit_system/eye_glow.gd")
const MODEL := "res://scenes/character_models/vitruvian_w4_model.tscn"


func wants_world() -> bool:
	return true


func run() -> void:
	if not ResourceLoader.exists("res://assets/characters/vitruvian/w4/body.scn"): # the people are not in git
		return
	var foe: Unit = spawn_unit(&"enemy", 10, 10, 10, [melee()], Vector3.ZERO)
	var hero: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3(3, 0, 0))
	var snarls := _face_on(foe, &"snarl")
	var plain := _face_on(hero, &"")
	_pass(foe, snarls)
	check("in peace: nothing", _sneer(snarls) == 0.0, str(_sneer(snarls)))

	var fight: Encounter = CombatManager.start_combat([foe, hero] as Array[Unit])
	_pass(foe, snarls, 0.1)
	check("it comes on by degrees", _sneer(snarls) > 0.0 and _sneer(snarls) < 0.7, str(_sneer(snarls)))
	_pass(foe, snarls)
	_pass(hero, plain)
	check("a fight: teeth bared", _sneer(snarls) > 0.95 and absf(_shown(snarls, "jawOpen") - 0.3) < 0.02)
	check("another face in the same fight stays as it was", _sneer(plain) == 0.0)

	snarls._blink_elapsed = 0.0
	snarls._process(FaceDriver.BLINK_SECONDS * 0.4)
	check("a blink shuts the lids all the same", _shown(snarls, "eyeBlinkLeft") > 0.9, str(_shown(snarls, "eyeBlinkLeft")))
	snarls.express(&"surprised")
	_pass(foe, snarls)
	check("an expression asked for goes first", _sneer(snarls) == 0.0 and _shown(snarls, "browInnerUp") > 0.6)
	snarls.express(&"neutral")
	_pass(foe, snarls)
	check("and the snarl is back after it", _sneer(snarls) > 0.95)
	Conversations.current = Conversation.new(null, {"demon": foe, "player": hero})
	_pass(foe, snarls)
	check("not while they talk", _sneer(snarls) == 0.0)
	Conversations.current = null
	_pass(foe, snarls)

	CombatManager.end_combat(&"", fight)
	_pass(foe, snarls)
	check("the fight is over: gone", _sneer(snarls) == 0.0, str(_sneer(snarls)))
	fight = CombatManager.start_combat([foe, hero] as Array[Unit])
	_pass(foe, snarls)
	check("another fight: back", _sneer(snarls) > 0.95)
	foe.set_pool(StatIds.HP, -3)
	foe.apply_status(UnitCombat.downed_status())
	_pass(foe, snarls)
	check("down: gone", foe.is_downed() and _sneer(snarls) == 0.0, str(_sneer(snarls)))
	CombatManager.end_combat(&"", fight)
	free_spawned()


func _face_on(unit: Unit, expression: StringName) -> FaceDriver:
	var model: CharacterModel = (load(MODEL) as PackedScene).instantiate()
	var body: Node = model.find_children("VitruvianBody", "", true, false)[0]
	body.person = body.person.duplicate()
	body.person.fight_expression = expression
	unit.add_child(model)
	model.face.blinks = false
	return model.face


## So much time for the face and for what rules it.
func _pass(unit: Unit, face: FaceDriver, seconds: float = 2.0) -> void:
	for node in unit.find_children("*", "", true, false):
		if node.get_script() == load("res://systems/unit_system/fight_face.gd"):
			node._process(0.0)
	for i in ceili(seconds * 60.0):
		face._process(1.0 / 60.0)


func _sneer(face: FaceDriver) -> float:
	return _shown(face, "noseSneerLeft")


func _shown(face: FaceDriver, shape: String) -> float:
	return face._current.get(shape, 0.0)
