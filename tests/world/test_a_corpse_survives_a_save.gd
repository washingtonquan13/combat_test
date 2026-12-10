extends AiTestCase
## A corpse is saved with its area: Corpse.records / Corpse.restore bring
## back the body in the pose it lay in, and what it held.

const GOBLIN: UnitDefinition = preload("res://data/units/demons/goblin_rogue.tres")
const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = _spawn_parent()
	# Bodies left by earlier suites' fights are not this test's.
	for old in _corpses(world):
		old.free()
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = GOBLIN
	world.add_child(unit)
	unit.global_position = Vector3(3, 0, 2)
	Corpse.leave(unit)
	_spawned.append(unit)
	var corpse: Corpse = _corpses(world)[0] if not _corpses(world).is_empty() else null
	check("a dead unit leaves a corpse", corpse != null)
	if corpse == null:
		return
	var falling := 0
	while corpse.is_physics_processing() and falling < 400:
		await get_tree().physics_frame
		falling += 1
	var stash: StashComponent = StashComponent.find_on(corpse)
	if stash == null:
		corpse._hold([] as Array[ItemInstance])
		stash = StashComponent.find_on(corpse)
	stash.put(ItemInstance.new(SWORD))
	var held: int = stash.save_state().hash()

	var saved: Array = str_to_var(var_to_str(Corpse.records(world)))
	check("the area records it", saved.size() == 1 and not (saved[0].get("pose", {}) as Dictionary).is_empty())
	WorldManager.record_area_states()
	var kept: Variant = AreaState.stored_state(WorldManager.current_area().id, Corpse.STATE_ID)
	check("and a save of the area holds it", kept is Dictionary and (kept.get("corpses", []) as Array).size() == 1)
	corpse.free()
	Corpse.restore(world, saved)
	var back: Array[Corpse] = _corpses(world)
	check("it comes back with its area", back.size() == 1)
	if back.size() != 1:
		return
	var again: Dictionary = back[0]._record(world)
	check("lying where it lay", (again["at"] as Transform3D).is_equal_approx(saved[0]["at"]))
	check("with a body", back[0].get_node_or_null("CharacterModel") is CharacterModel)
	check("in the same pose", _same_pose(again.get("pose", {}), saved[0]["pose"]))
	var its: StashComponent = StashComponent.find_on(back[0])
	check("holding what it held", its != null and its.save_state().hash() == held)
	check("and it can be clicked for loot", back[0].get_node_or_null("PickArea") != null)

	# Put somewhere new, it goes limp again and comes to rest there.
	back[0].global_position += Vector3(0, 1.0, 0)
	check("a lying corpse can fall again", back[0].fall_again())
	check("and is not clicked while it falls", back[0].get_node_or_null("PickArea") == null or back[0].get_node("PickArea").is_queued_for_deletion())
	var mid: Array = str_to_var(var_to_str(Corpse.records(world)))
	check("saved in the air, it is marked as falling", mid.size() == 1 and mid[0].get("falling", false))
	var frames := 0
	while back[0].is_physics_processing() and frames < 400:
		await get_tree().physics_frame
		frames += 1
	check("it comes to rest", not back[0].is_physics_processing(), "%d frames" % frames)
	check("on the floor, not through it", back[0].global_position.y > -0.5 and back[0].global_position.y < 0.9, str(back[0].global_position))
	check("and is clicked again", back[0].get_node_or_null("PickArea") != null)

	# Thrown: at its own weight, by someone who can lift it, and it comes
	# down limp where it was aimed.
	var body: Corpse = back[0]
	var ada: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], body.global_position + Vector3(1.2, 0, 0))
	var verb: InteractionOption = load(GroundItem.THROW_PATH)
	check("a corpse offers Throw", body.get_interactions(ada).has(verb))
	body.body_weight_lb = 500.0
	check("its weight is the body and what it holds", body.weight() > 500.0 and not its.inventory.get_container().items().is_empty(),
			"%s lb, %d things" % [body.weight(), its.inventory.get_container().items().size()])
	check("one too heavy to lift is refused", ThrowAbility.refusal_for_thing(ada, body) == "Too heavy to throw.")
	body.body_weight_lb = 10.0
	var heave: ThrowAbility = ThrowAbility.bound_thing(ada, body)
	check("it is thrown at that weight", ThrowAbility.refusal_for_thing(ada, body) == ""
			and is_equal_approx(heave.effects[0].row.max_range, MovableProp.throw_distance(10, ada.basic_lift(), body.weight())))
	# What it holds is rolled, so how far it goes is too: aim inside that.
	var aim: Vector3 = ada.global_position + Vector3(0, 0, heave.effects[0].row.max_range * 0.8)
	aim.y = 0.0
	# A body grown or shrunk weighs by the cube of the change, once.
	var plain: float = ada.body_weight_lb()
	var bigger: StatusEffect = load("res://data/statuses/enlarged.tres")
	ada.apply_status(bigger)
	var grown: float = pow(SizeModifier.scale_for(floori(ada.get_stat(StatIds.SM))), 3.0)
	check("a bigger body is heavier by the cube of its size", grown > 1.0 and is_equal_approx(plain, 125.0)
			and is_equal_approx(ada.body_weight_lb(), 125.0 * grown), "%s then %s" % [plain, ada.body_weight_lb()])
	ada.remove_status(bigger)
	var came_down := [false]
	body.landed.connect(func() -> void: came_down[0] = true, CONNECT_ONE_SHOT)
	await ada.use_ability(heave, aim)
	var flying := 0
	while not came_down[0] and flying < 600:
		await get_tree().physics_frame
		flying += 1
	check("it lands and goes limp", came_down[0] and not body.in_flight and body.is_physics_processing(), "%d frames, %s lb, refusal '%s', act %s, combat %s, range %s, dist %s" % [flying, body.weight(), ThrowAbility.refusal_for_thing(ada, body), ada.can_act(), ada.in_combat(), heave.effects[0].row.max_range, ada.global_position.distance_to(aim)])
	frames = 0
	while body.is_physics_processing() and frames < 400:
		await get_tree().physics_frame
		frames += 1
	check("and rests near where it was aimed, clickable", Vector2(body.global_position.x - aim.x, body.global_position.z - aim.z).length() < 1.5
			and body.get_node_or_null("PickArea") != null, str(body.global_position))
	back[0].free()

	# What a broken container leaves is kept the same way.
	var pile := LootPile.new()
	world.add_child(pile)
	pile.position = Vector3(-2, 0, 1)
	var box: StashComponent = LootPile.STASH_SCENE.instantiate()
	pile.add_child(box)
	box.put(ItemInstance.new(SWORD))
	pile.take(box, "Crate")
	var piles: Array = str_to_var(var_to_str(LootPile.records(world)))
	pile.free()
	LootPile.restore(world, piles)
	var again_pile: LootPile = null
	for child in world.get_children():
		if child is LootPile:
			again_pile = child
	var its_box: StashComponent = StashComponent.find_on(again_pile) if again_pile else null
	check("a loot pile comes back with its area", its_box != null and again_pile.position.is_equal_approx(Vector3(-2, 0, 1))
			and its_box.inventory.get_container().items().size() == 1 and its_box.display_name == "Crate (broken)")
	if again_pile:
		again_pile.free()
	WorldManager.record_area_states()


func _same_pose(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size() or a.is_empty():
		return false
	var moved := 0
	for path in b:
		var bones: Dictionary = b[path]
		var others: Dictionary = a.get(path, {})
		if bones.size() != others.size():
			return false
		for bone in bones:
			if not others.has(bone):
				return false
			if not (bones[bone][0] as Vector3).is_equal_approx(others[bone][0]):
				return false
			if absf((bones[bone][1] as Quaternion).dot(others[bone][1])) < 0.9999:
				return false
			moved += 1
	return moved > 0


func _corpses(world: Node) -> Array[Corpse]:
	var found: Array[Corpse] = []
	for child in world.get_children():
		if child is Corpse and not child.is_queued_for_deletion():
			found.append(child)
	return found
