extends AiTestCase
## An item with a Wearable shows on a Vitruvian body, in place of the ordinary garment that it covers, and the ordinary one
## is back when it comes off: whatever the order, on a copy of the body, on the corpse, and on the corpse from a save.

const PERSON := "res://data/units/npcs/vitruvian_w6.tres"
const COAT := EquipSlot.Slot.CHEST_ARMOR
const HANDS := EquipSlot.Slot.GLOVES
const ITEMS := {
	&"coat": [COAT, "res://data/items/padded_coat.tres"],
	&"belt": [EquipSlot.Slot.BELT, "res://data/items/leather_belt.tres"],
	&"wool": [EquipSlot.Slot.LEGS, "res://data/items/wool_trousers.tres"],
	&"boots": [EquipSlot.Slot.BOOTS, "res://data/items/leather_boots.tres"],
	&"vambraces": [HANDS, "res://data/items/leather_vambraces.tres"],
	&"gauntlets": [HANDS, "res://data/items/leather_gauntlets.tres"],
}


func wants_world() -> bool:
	return true


func run() -> void:
	if not DirAccess.dir_exists_absolute("res://assets/wearables/padded/w6"):
		print("  (no baked outfit in this checkout: nothing to look at)")
		return
	var world: Node = _spawn_parent()
	for old in world.find_children("*", "Corpse", true, false):
		old.free()
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = load(PERSON)
	world.add_child(unit)
	_spawned.append(unit)
	await get_tree().process_frame
	var model := unit.get_node("CharacterModel") as CharacterModel
	var bare := _seen(model)
	check("in ordinary clothes to begin with", _wears(bare, ["Shirt", "Trousers", "Boots"], ["PaddedBody"]), str(bare))

	for piece: StringName in [&"coat", &"belt", &"wool", &"boots", &"vambraces"]:
		_put_on(unit, piece)
	await get_tree().process_frame
	var full := _seen(model)
	check("the outfit shows in place of the ordinary clothes", _wears(full,
			["PaddedBody", "ChestStraps", "SleeveFull", "BeltSlim", "Buckle", "Leggings", "LeatherBoots", "Vambrace", "Body1Left", "Body2Left"],
			["Shirt", "Trousers", "Boots", "Body1", "Body2", "Gauntlet"]), str(full))
	check("lit as the body is", (model.find_child("PaddedBody", true, false) as MeshInstance3D).layers == Unit.RENDER_LAYER)
	_put_on(unit, &"gauntlets")
	await get_tree().process_frame
	check("gauntlets take the vambraces' place, and the hands'", _wears(_seen(model), ["Gauntlet", "SleeveFull"], ["Vambrace", "Body2"]), str(_seen(model)))

	# The skirt moves with the legs, and the correction shapes of what is new are among those the body drives.
	var skeleton := model.get_node("Body/GeneralSkeleton") as Skeleton3D
	var flap := skeleton.find_bone("Skirt00_0")
	var movers := skeleton.get_children().filter(func(node: Node) -> bool: return node is SkeletonModifier3D)
	check("the skirt has bones, and moves them after all that moves the legs", flap >= 0
			and movers[-1].name == &"VitruvianBody" and movers[-2] is SkirtSwing, str(movers))
	var coat := model.find_child("PaddedBody", true, false)
	var drives := 0
	for fix: Dictionary in movers[-1]._fixes:
		for shape: Array in fix.worn:
			drives += shape.filter(func(one: Array) -> bool: return one[0] == coat).size()
	check("the coat's correction shapes are driven", drives == (coat as MeshInstance3D).mesh.get_blend_shape_count() and drives > 0, str(drives))

	full = _seen(model)
	var copy := StandIn.raise(unit, Vector3(4, 0, 0), Vector3.FORWARD)
	await get_tree().process_frame
	check("a copy of the body wears the same", _seen(copy.body()) == full, str(_seen(copy.body())))
	copy.strike()

	# Any order on and off ends in what those pieces look like together, held out of the world or not.
	var dice := RandomNumberGenerator.new()
	dice.seed = 1
	var looks := {}
	var strays := 0
	for i in 40:
		var piece: StringName = ITEMS.keys()[dice.randi() % ITEMS.size()]
		if i == 20:
			world.remove_child(unit)
		if i == 30:
			world.add_child(unit)
		if dice.randf() < 0.5:
			_put_on(unit, piece)
		else:
			unit.unequip_item(ITEMS[piece][0])
		var worn := ITEMS.keys().filter(func(p: StringName) -> bool: return _has_on(unit, p))
		if unit.is_inside_tree():
			await get_tree().process_frame
			if looks.get_or_add(worn, _seen(model)) != _seen(model):
				strays += 1
	check("the order makes no difference", strays == 0 and looks.size() > 5, "%d of %d differ" % [strays, looks.size()])
	for slot: int in [COAT, HANDS, EquipSlot.Slot.BELT, EquipSlot.Slot.LEGS, EquipSlot.Slot.BOOTS]:
		unit.unequip_item(slot)
	await get_tree().process_frame
	check("everything off, the ordinary clothes are back", _seen(model) == bare, str(_seen(model)))

	# A person it was never made for keeps the ordinary clothes.
	var strange := (load(ITEMS[&"coat"][1]) as GearItem).duplicate() as GearItem
	strange.wearable = strange.wearable.duplicate()
	strange.wearable.folder = "res://assets/wearables/nobody"
	unit.equip_item(COAT, ItemInstance.new(strange))
	await get_tree().process_frame
	check("an item with no files for this body leaves the ordinary clothes on", _seen(model) == bare, str(_seen(model)))

	for piece: StringName in [&"coat", &"belt", &"wool", &"boots", &"gauntlets"]:
		_put_on(unit, piece)
	await get_tree().process_frame
	full = _seen(model)
	Corpse.leave(unit)
	var corpse: Corpse = world.find_children("*", "Corpse", true, false)[0]
	check("a corpse keeps the outfit on", _seen(corpse.get_node("CharacterModel")) == full)
	for i in 400:
		if not corpse.is_physics_processing():
			break
		await get_tree().physics_frame
	var saved: Array = str_to_var(var_to_str(Corpse.records(world)))
	corpse.free()
	Corpse.restore(world, saved)
	await get_tree().process_frame
	corpse = world.find_children("*", "Corpse", true, false)[0]
	check("and so does the corpse from a save", _seen(corpse.get_node("CharacterModel")) == full, str(_seen(corpse.get_node("CharacterModel"))))
	corpse.free()


func _put_on(unit: Unit, piece: StringName) -> void:
	unit.equip_item(ITEMS[piece][0], ItemInstance.new(load(ITEMS[piece][1])))


func _has_on(unit: Unit, piece: StringName) -> bool:
	var item := unit.get_equipped_item(ITEMS[piece][0])
	return item != null and item.definition.resource_path == ITEMS[piece][1]


## The names of the meshes on the body that are drawn.
func _seen(model: Node) -> Array:
	var out: Array = []
	for mesh in model.get_node("Body/GeneralSkeleton").get_children():
		if mesh is MeshInstance3D and mesh.is_visible_in_tree():
			out.append(String(mesh.name))
	out.sort()
	return out


## All of `these` and none of `those`. A part of the body cut in pieces counts by its first name: Body2Under85 is Body2.
func _wears(seen: Array, these: Array, those: Array) -> bool:
	var names := seen.map(func(n: String) -> String: return n.get_slice("Under", 0))
	return these.all(func(n: String) -> bool: return n in names) and not those.any(func(n: String) -> bool: return n in names)
