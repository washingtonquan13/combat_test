extends AiTestCase
## A corpse is saved with its area: Corpse.records / Corpse.restore bring
## back the body in the pose it lay in, and what it held.

const GOBLIN: UnitDefinition = preload("res://data/units/demons/goblin_rogue.tres")
const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = _spawn_parent()
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = GOBLIN
	world.add_child(unit)
	unit.global_position = Vector3(3, 0, 2)
	Corpse.leave(unit)
	unit.free()
	var corpse: Corpse = _corpses(world)[0] if not _corpses(world).is_empty() else null
	check("a dead unit leaves a corpse", corpse != null)
	if corpse == null:
		return
	for i in 20:
		await get_tree().physics_frame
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
	back[0].free()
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
