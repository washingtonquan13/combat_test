extends "res://tools/breakable_demo.gd"
## Recorded showcase of corpses and loot piles surviving a save — NOT a
## test. One goblin dies and comes to rest, a crate with a sword in it is
## broken, a second goblin dies and the game is saved while it is still in
## the air. After the load: the first lies as it lay, the second finishes
## its fall, the pile is still there. Last, a lying corpse is lifted and
## let go, the way one put down or thrown will be. Record it the same way
## as item_layer_demo.

const GOBLIN: UnitDefinition = preload("res://data/units/demons/goblin_rogue.tres")
const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")
const SLOT: String = "corpse_save_demo"


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	SelectionManager.select(_hero)
	var first_spot: Vector3 = _spot(-4.0, -1.5)
	var second_spot: Vector3 = _spot(-4.0, 1.5)
	var crate_spot: Vector3 = _spot(-5.5, 0.0)
	var middle: Vector3 = _spot(-4.5, 0.0)
	var first: Unit = _goblin(first_spot)
	first.equip_item(MAIN, ItemInstance.new(SWORD))
	var second: Unit = _goblin(second_spot)
	var crate: Node3D = _crate(-5.5, 0.0)
	var stash: StashComponent = Corpse.STASH_SCENE.instantiate()
	crate.add_child(stash)
	stash.put(ItemInstance.new(SWORD))
	_frame(middle, 4.5)
	_say("Two goblins (one carries a sword) and a crate with a sword in it")
	await _wait(3.0)

	_say("The first goblin dies and falls")
	first.die()
	await _settled(6.0)
	await _wait(1.0)
	var lying: Corpse = _corpse_near(first_spot)
	_check("the first goblin left a corpse", lying != null)
	var pose: Dictionary = lying._pose_record() if lying else {}
	var where: Vector3 = lying.global_position if lying else Vector3.ZERO
	var held: StashComponent = StashComponent.find_on(lying) if lying else null
	print("first corpse: stash %s, items %d, pick %s" % [held != null,
			held.inventory.get_container().items().size() if held else 0, lying.get_node_or_null("PickArea") != null])

	_say("The crate is broken: its sword is left as a pile")
	await _wait(1.0)
	Breakable.of(crate).break_apart()
	await _wait(2.5)
	_check("the crate left a loot pile", _piles().size() == 1)

	_say("The second goblin dies. Save while it is still in the air")
	await _wait(1.5)
	second.die()
	for i in 12:
		await get_tree().physics_frame
	var falling: Corpse = _corpse_near(second_spot)
	_check("the second goblin is still falling", falling != null and falling.is_physics_processing())
	_check("saved", SaveManager.save("corpse demo", SLOT))
	_say("Saved mid-fall. Load it again")
	await _wait(0.4)
	_check("loaded", SaveManager.load_file(SaveManager.slot_path(SLOT)))
	for i in 10:
		await get_tree().process_frame
	_hero = PartyManager.leader
	_frame(middle, 4.5)
	_say("After the load: the second goblin goes on falling from where it was")
	var again: Corpse = _corpse_near(second_spot)
	_check("the falling corpse came back still falling", again != null and again.is_physics_processing())
	await _settled(6.0)
	_check("and came to rest", again != null and not again.is_physics_processing())
	await _wait(2.0)

	lying = _corpse_near(first_spot)
	_say("The first goblin lies exactly as it lay")
	_check("the settled corpse is where it was", lying != null and lying.global_position.distance_to(where) < 0.01)
	_check("in the same pose", lying != null and _pose_gap(lying._pose_record(), pose) < 0.01)
	held = StashComponent.find_on(lying) if lying else null
	print("after load: stash %s, items %d, pose gap %f" % [held != null,
			held.inventory.get_container().items().size() if held else 0, _pose_gap(lying._pose_record(), pose) if lying else -1.0])
	_check("still holding its loot, and clickable", held != null and not held.inventory.get_container().items().is_empty()
			and lying.get_node_or_null("PickArea") != null)
	await _wait(3.0)

	var piles: Array = _piles()
	_say("The loot pile is still there with its sword")
	var box: StashComponent = StashComponent.find_on(piles[0]) if piles.size() == 1 else null
	_check("the loot pile came back", box != null and box.inventory.get_container().items().size() == 1)
	if box:
		_frame(piles[0].global_position, 4.0)
	await _wait(3.5)

	_frame(middle, 4.5)
	_say("A corpse let go in the air goes limp again (what a dropped or thrown one will do)")
	await _wait(2.0)
	if lying:
		lying.global_position += Vector3(0.0, 1.6, 0.0)
		_check("the lying corpse falls again", lying.fall_again((second_spot - first_spot).normalized() * 2.5))
		await _settled(6.0)
		_check("and rests on the ground", lying.global_position.y < where.y + 0.6)
	await _wait(3.5)
	SaveManager.delete_save(SaveManager.slot_path(SLOT))
	get_tree().quit()


func _goblin(at: Vector3) -> Unit:
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = GOBLIN
	WorldManager.spawn_parent().add_child(unit)
	unit.faction = _hero.faction
	unit.global_position = at
	return unit


func _frame(point: Vector3, distance: float) -> void:
	if not is_instance_valid(_marker):
		_marker = Node3D.new()
	super(point, distance)


func _corpses() -> Array:
	return get_tree().root.find_children("*", "Node3D", true, false).filter(
			func(n: Node) -> bool: return n is Corpse and n.is_inside_tree() and not n.is_queued_for_deletion())


func _piles() -> Array:
	return get_tree().root.find_children("*", "Node3D", true, false).filter(
			func(n: Node) -> bool: return n is LootPile and n.is_inside_tree() and not n.is_queued_for_deletion())


func _corpse_near(point: Vector3) -> Corpse:
	var best: Corpse = null
	for corpse: Corpse in _corpses():
		if corpse.global_position.distance_to(point) < 3.0 and (best == null
				or corpse.global_position.distance_to(point) < best.global_position.distance_to(point)):
			best = corpse
	return best


## Waits until no corpse is still falling.
func _settled(limit: float) -> void:
	var waited := 0.0
	await get_tree().physics_frame
	while waited < limit and _corpses().any(func(c: Corpse) -> bool: return c.is_physics_processing()):
		await get_tree().physics_frame
		waited += 1.0 / 60.0


## The largest difference between two pose records; 1000 when they do
## not hold the same bones.
func _pose_gap(a: Dictionary, b: Dictionary) -> float:
	var gap := 0.0
	if a.keys() != b.keys():
		return 1000.0
	for skeleton in a:
		var mine: Dictionary = a[skeleton]
		var theirs: Dictionary = b[skeleton]
		for bone in mine:
			if not theirs.has(bone):
				print("pose: %s only after" % bone)
				return 1000.0
			gap = maxf(gap, (mine[bone][0] as Vector3).distance_to(theirs[bone][0]))
			gap = maxf(gap, (mine[bone][1] as Quaternion).angle_to(theirs[bone][1]))
		for bone in theirs:
			if not mine.has(bone):
				print("pose: %s only before" % bone)
				return 1000.0
	return gap
