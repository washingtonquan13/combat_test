extends AiTestCase
## A broken container throws what it held onto the ground, item by item
## (Breakable._drop_contents); broken while still locked, the fragile
## things in it are lost and the rest drops a rarity. A locked chest is a
## movable, breakable prop that stays locked while it is carried, and a
## body can always be opened.

const CRATE: PackedScene = preload("res://systems/interaction_system/props/crate.tscn")
const CHEST: PackedScene = preload("res://systems/lock_system/locked_chest.tscn")
const GOBLIN: UnitDefinition = preload("res://data/units/demons/goblin_rogue.tres")
const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")
const POTION: ItemDefinition = preload("res://data/items/healing_potion.tres")


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = _spawn_parent()
	var ada: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(4, 0, 4))

	# A crate: everything it held lies on the ground, nothing lost.
	var crate: MovableProp = await _placed(CRATE, world, ada.global_position + Vector3(2, 0, 0))
	_fill(crate, [ItemInstance.new(SWORD), ItemInstance.new(POTION)])
	Breakable.of(crate).take_damage(999)
	await get_tree().process_frame
	var lying: Array[ItemInstance] = _on_ground(world)
	check("a broken crate's contents lie on the ground, each by itself", lying.size() == 2
			and world.find_children("*", "LootPile", true, false).is_empty(), "%d lying" % lying.size())
	_clear_ground(world)

	# A chest broken while locked: the potion is lost, the rest drops a rarity.
	var chest: MovableProp = await _placed(CHEST, world, ada.global_position + Vector3(0, 0, 2))
	check("a locked chest can be broken, picked up and thrown", Breakable.of(chest) != null
			and chest.get_interactions(ada).has(load(GroundItem.PICK_UP_PATH))
			and chest.get_interactions(ada).has(load(GroundItem.THROW_PATH)))
	var rare: ItemInstance = _sword(GearState.Rarity.RARE, [&"keen", &"balanced", &"of_sight"])
	var magic: ItemInstance = _sword(GearState.Rarity.MAGIC, [&"keen"])
	_fill(chest, [rare, magic, ItemInstance.new(POTION)])
	Breakable.of(chest).take_damage(999)
	await get_tree().process_frame
	lying = _on_ground(world)
	check("broken while locked, the potion in it is lost", lying.size() == 2 and not lying.any(func(i): return i.definition == POTION),
			"%d lying" % lying.size())
	check("a rare thing comes out magic, with one prefix and one suffix", rare.gear.rarity == GearState.Rarity.MAGIC
			and rare.gear.affixes.size() == 2 and rare.gear.affixes[0].kind != rare.gear.affixes[1].kind,
			"%d affixes" % rare.gear.affixes.size())
	check("a magic thing comes out normal", magic.gear.rarity == GearState.Rarity.NORMAL and magic.gear.affixes.is_empty())
	_clear_ground(world)

	# Unlocked first, nothing is harmed.
	chest = await _placed(CHEST, world, ada.global_position + Vector3(0, 0, 2))
	rare = _sword(GearState.Rarity.RARE, [&"keen", &"balanced", &"of_sight"])
	_fill(chest, [rare, ItemInstance.new(POTION)])
	Lock.find_on(chest).unlock()
	Breakable.of(chest).take_damage(999)
	await get_tree().process_frame
	check("broken once unlocked, nothing in it is harmed", _on_ground(world).size() == 2 and rare.gear.rarity == GearState.Rarity.RARE
			and rare.gear.affixes.size() == 3)
	_clear_ground(world)

	# Carried, a locked chest stays locked, and is still locked put down.
	chest = await _placed(CHEST, world, ada.global_position + Vector3(0, 0, 2))
	_fill(chest, [ItemInstance.new(SWORD)])
	var carried: Carried = Carried.of(chest)
	check("a locked chest in the bag is still locked", carried != null and carried.is_locked())
	chest.free()
	var put: MovableProp = carried.put_down(world, ada.global_position + Vector3(0, 0, 2)) as MovableProp
	check("and still locked when it is put down", put != null and Lock.find_on(put).locked)
	if put:
		Lock.find_on(put).unlock()
		check("unlocked, it is carried open", not Carried.of(put).is_locked())
		put.free()

	# A body opens whether or not it dropped anything, and stays openable emptied.
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = GOBLIN
	world.add_child(unit)
	unit.global_position = ada.global_position + Vector3(-1.5, 0, 0)
	Corpse.leave(unit)
	_spawned.append(unit)
	var corpse: Corpse = null
	for child in world.get_children():
		if child is Corpse:
			corpse = child
	var stash: StashComponent = StashComponent.find_on(corpse) if corpse else null
	check("a body has something to open", stash != null)
	if stash:
		for item in stash.inventory.get_container().items():
			stash.inventory.get_container().remove(item)
		corpse._on_stash_closed()
		check("emptied, a body can still be opened and filled", StashComponent.find_on(corpse) == stash
				and not corpse.interactions.is_empty() and stash.put(ItemInstance.new(SWORD)))
	free_spawned()


func _placed(scene: PackedScene, world: Node, at: Vector3) -> MovableProp:
	var prop: MovableProp = scene.instantiate()
	world.add_child(prop)
	prop.place_at(at)
	while prop.is_moving():
		await get_tree().physics_frame
	return prop


## Puts exactly `items` in `prop`, and nothing rolled.
func _fill(prop: Node, items: Array) -> void:
	var stash: StashComponent = StashComponent.find_on(prop)
	stash._rolled = true
	for item: ItemInstance in items:
		stash.put(item)


func _sword(rarity: GearState.Rarity, affixes: Array) -> ItemInstance:
	var item := ItemInstance.new(SWORD)
	item.gear.rarity = rarity
	for id: StringName in affixes:
		item.gear.affixes.append(AffixDatabase.find(id))
	item.gear.identified = false
	return item


func _on_ground(world: Node) -> Array[ItemInstance]:
	var found: Array[ItemInstance] = []
	for ground: GroundItem in world.find_children("*", "GroundItem", true, false):
		if not ground.is_queued_for_deletion():
			found.append(ground.instance)
	return found


func _clear_ground(world: Node) -> void:
	for ground in world.find_children("*", "GroundItem", true, false):
		ground.free()
