extends AiTestCase
## A crate or a body is picked up into the bag whole (Carried), keeps what
## it holds through a save, and is put back in the world as itself.

const CRATE: PackedScene = preload("res://systems/interaction_system/props/crate.tscn")
const GOBLIN: UnitDefinition = preload("res://data/units/demons/goblin_rogue.tres")
const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = _spawn_parent()
	var bag: ItemContainer = PartyManager.inventory
	var ada: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(4, 0, 4))
	var pick_up: InteractionOption = load(GroundItem.PICK_UP_PATH)

	var crate: MovableProp = CRATE.instantiate()
	world.add_child(crate)
	crate.place_at(ada.global_position + Vector3(1.0, 0, 0))
	# Just set down it is still moving (MovableProp.let_go): no Pick up until it lies still.
	while crate.is_moving():
		await get_tree().physics_frame
	var stash: StashComponent = StashComponent.find_on(crate)
	if stash:
		stash.roll_loot()
		stash.put(ItemInstance.new(SWORD))
	var held: int = stash._get_inventory().get_container().items().size() if stash else 0
	check("a crate offers Pick up", crate.get_interactions(ada).has(pick_up))
	# Held, the wheel turns it about the next axis once the axis key is pressed.
	var held_crate := PropDrag.new(crate, ada, 1)
	world.add_child(held_crate)
	var tipped: bool = held_crate.next_axis()
	held_crate.turn(3.0)
	var lying: Transform3D = crate.resting_transform(Vector3(6, 0, 4), held_crate.turned_basis())
	check("a held crate tips over on the next axis and still rests on the floor", tipped
			and absf(lying.basis.y.angle_to(Vector3.UP) - 3.0 * PropDrag.TURN_STEP) < 0.01
			and absf(crate._bottom_under(lying.basis) + lying.origin.y) < 0.001, str(lying))
	held_crate.free()
	pick_up.execute(ada, crate)
	var item: ItemInstance = _carried_in(bag)
	check("picked up, it is in the bag and out of the world", item != null and not crate.is_inside_tree())
	if item == null:
		return
	check("as a 2x2 thing under its own name", item.size() == Vector2i(2, 2) and item.display_name() != "Carried thing")
	check("holding what it held", held > 0 and item.carried.contents != null and item.carried.contents.items().size() == held)
	check("it can't go inside itself", item.carried.holds(item.carried))

	# Through a save of the bag.
	var again: ItemInstance = ItemInstance.from_dict(str_to_var(var_to_str(item.to_dict())))
	check("a save keeps it and what it holds", again.carried != null and again.size() == Vector2i(2, 2)
			and again.carried.contents.items().size() == held)
	bag.remove(item)
	# Something put in it while it is carried goes down with it.
	again.carried.contents.add(ItemInstance.new(SWORD))
	held += 1

	# Put down, from the saved copy: the same crate, saved with its area.
	var spot: Vector3 = ada.global_position + Vector3(0, 0, 2.0)
	var put: MovableProp = again.carried.put_down(world, spot) as MovableProp
	var its: StashComponent = StashComponent.find_on(put) if put else null
	check("put down, it is a crate again where it was put", put != null and put.scene_file_path == CRATE.resource_path
			and Vector2(put.global_position.x - spot.x, put.global_position.z - spot.z).length() < 0.05)
	check("with what it held", its != null and its._get_inventory().get_container().items().size() == held)
	var saved: Array = str_to_var(var_to_str(MovableProp.records(world)))
	check("the area records the crate that was put down", saved.size() == 1)
	if put:
		var was: Transform3D = put.transform
		put.free()
		MovableProp.restore(world, saved)
		var back: Array = world.find_children("*", "MovableProp", true, false)
		check("and brings it back where it stood", back.size() == 1 and back[0].placed and back[0].transform.is_equal_approx(was)
				and StashComponent.find_on(back[0])._get_inventory().get_container().items().size() == held)
		for prop in back:
			prop.free()

	# A body: 3 wide by 2 tall for a man-sized one, back with its body and what it held.
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = GOBLIN
	world.add_child(unit)
	unit.global_position = ada.global_position + Vector3(-1.0, 0, 0)
	Corpse.leave(unit)
	_spawned.append(unit)
	var corpse: Corpse = null
	for child in world.get_children():
		if child is Corpse:
			corpse = child
	var frames := 0
	while corpse and corpse.is_physics_processing() and frames < 400:
		await get_tree().physics_frame
		frames += 1
	if StashComponent.find_on(corpse) == null:
		corpse._hold([] as Array[ItemInstance])
	StashComponent.find_on(corpse).put(ItemInstance.new(SWORD))
	var corpse_held: int = StashComponent.find_on(corpse)._get_inventory().get_container().items().size()
	await _a_body_is_dragged(world, corpse, ada)
	# It fell where the ragdoll took it: stand by it.
	ada.global_position = corpse.global_position + Vector3(0.8, 0, 0)
	check("a body offers Pick up", corpse.get_interactions(ada).has(pick_up))
	corpse.size_modifier = 1
	check("a bigger body takes more room", Carried.of(corpse).cells == Vector2i(5, 3), str(Carried.of(corpse).cells))
	corpse.size_modifier = 0
	pick_up.execute(ada, corpse)
	var body_item: ItemInstance = _carried_in(bag)
	check("a man-sized body is carried 3 wide by 2 tall", body_item != null and body_item.size() == Vector2i(3, 2)
			and body_item.carried.contents.items().size() == corpse_held,
			"%s, holds %s of %d, corpse %s from ada" % [body_item.size() if body_item else "none",
			body_item.carried.contents.items().size() if body_item and body_item.carried.contents else -1, corpse_held,
			corpse.global_position - ada.global_position if is_instance_valid(corpse) else "gone"])
	if body_item:
		bag.remove(body_item)
		var twin: ItemInstance = ItemInstance.from_dict(str_to_var(var_to_str(body_item.to_dict())))
		# While placing, it is shown as the body it is, not a box.
		var ghost: Node3D = twin.carried.make_visual()
		world.add_child(ghost)
		var clothed := false
		for mesh: MeshInstance3D in ghost.find_children("*", "MeshInstance3D", true, false):
			clothed = clothed or mesh.skeleton != NodePath("")
		check("its placing ghost is the body itself", ghost.find_children("*", "Skeleton3D", true, false).size() > 0
				and clothed and ghost.find_children("*", "Corpse", true, false).is_empty())
		ghost.free()
		var laid: Corpse = twin.carried.put_down_by(ada) as Corpse
		check("put down, it is a body again with what it held", laid != null and laid.has_body()
				and StashComponent.find_on(laid) != null
				and StashComponent.find_on(laid)._get_inventory().get_container().items().size() == corpse_held)
		if laid:
			laid.free()
	_a_changed_copy_stays_changed(world, ada.global_position + Vector3(2.0, 0, 2.0))
	await _a_thrown_crate_leaves_from_in_front(world, bag, ada)
	WorldManager.record_area_states()


## Thrown out of the bag, a crate comes out a step in front of the
## thrower toward where it is aimed, not under their feet.
func _a_thrown_crate_leaves_from_in_front(world: Node, bag: ItemContainer, ada: Unit) -> void:
	var crate: MovableProp = CRATE.instantiate()
	world.add_child(crate)
	crate.place_at(ada.global_position + Vector3(-1.0, 0, 0))
	while crate.is_moving():
		await get_tree().physics_frame
	(load(GroundItem.PICK_UP_PATH) as InteractionOption).execute(ada, crate)
	var item: ItemInstance = _carried_in(bag)
	if item == null:
		check("a crate picked up to throw", false)
		return
	var out: Array[Vector3] = []
	var seen := func(node: Node) -> void:
		if node is MovableProp:
			out.append((node as Node3D).global_position)
	world.child_entered_tree.connect(seen)
	for _frame in 600:
		if ada.can_act():
			break
		await get_tree().process_frame
	ada.has_attacked = false
	var throw: ThrowAbility = ThrowAbility.bound(ada, item, bag)
	var spot: Vector3 = ada.global_position + Vector3(0, 0, minf(3.0, throw.targeting.max_range * 0.8))
	await ada.use_ability(throw, spot)
	world.child_entered_tree.disconnect(seen)
	var off: Vector3 = out[0] - ada.global_position if out.size() > 0 else Vector3.ZERO
	check("thrown, a crate leaves from in front of the thrower, toward the spot", out.size() == 1
			and Vector2(off.x, off.z).length() > ada.radius and off.z > 0.5,
			"%s, %d seen, in bag %s, range %.1f" % [off, out.size(), bag.items().has(item), throw.targeting.max_range])


## A body is dragged like a movable prop: the ghost is the body, and it
## is thrown to where the ghost was.
func _a_body_is_dragged(world: Node, corpse: Corpse, ada: Unit) -> void:
	ada.global_position = corpse.global_position + Vector3(0.8, 0, 0)
	var weight: float = corpse.body_weight_lb
	corpse.body_weight_lb = ada.basic_lift() * 10.0
	check("a body too heavy to lift is not dragged", corpse.refusal_for(ada) == "Too heavy to lift", corpse.refusal_for(ada))
	corpse.body_weight_lb = 1.0
	check("a body can be dragged", PropDrag.can_drag(corpse) and corpse.refusal_for(ada) == "", corpse.refusal_for(ada))
	var drag := PropDrag.new(corpse, ada, 1)
	world.add_child(drag)
	var to: Vector3 = corpse.global_position + Vector3(0, 0, 1.0)
	drag.turn(2.0)
	drag.follow(to)
	check("its ghost is the body, where the cursor is", drag.valid
			and drag.find_children("*", "Skeleton3D", true, false).size() > 0
			and drag.global_position.is_equal_approx(to))
	var dropped: bool = drag.drop()
	drag.free()
	# It is thrown there limp, so it comes to rest near the spot, not on it.
	var frames := 0
	while (corpse.in_flight or corpse.is_physics_processing()) and frames < 900:
		await get_tree().physics_frame
		frames += 1
	check("dropped, it is thrown there and comes to rest by the spot", dropped and not corpse.in_flight
			and corpse.global_position.distance_to(to) < 0.75,
			"%s from the spot" % (corpse.global_position - to))
	corpse.body_weight_lb = weight


## What an area changed on one copy of a crate is still changed after a
## trip through the bag and a save.
func _a_changed_copy_stays_changed(world: Node, spot: Vector3) -> void:
	var path := "user://carried_tweak_area.tscn"
	var area := Node3D.new()
	area.name = "TweakArea"
	var odd: MovableProp = CRATE.instantiate()
	odd.name = "Odd"
	area.add_child(odd)
	odd.owner = area
	odd.set_meta("tag", "odd one")
	var extra := Node3D.new()
	extra.name = "Extra"
	extra.position = Vector3(0, 1, 0)
	odd.add_child(extra)
	extra.owner = area
	var packed := PackedScene.new()
	packed.pack(area)
	ResourceSaver.save(packed, path)
	area.free()
	var live: Node3D = (load(path) as PackedScene).instantiate()
	world.add_child(live)
	var carried: Carried = Carried.of(live.get_node("Odd"))
	Carried.lift(live.get_node("Odd"))
	var put: MovableProp = Carried.from_dict(str_to_var(var_to_str(carried.to_dict()))).put_down(world, spot) as MovableProp
	check("a crate its area changed is put down still changed", put != null and put.get_meta("tag", "") == "odd one"
			and put.get_node_or_null("Extra") != null and (put.get_node("Extra") as Node3D).position.y == 1.0)
	var again: MovableProp = Carried.of(put)._make_prop() if put else null
	check("and stays so however often it is carried", again != null and again.get_meta("tag", "") == "odd one"
			and again.get_node_or_null("Extra") != null)
	if again:
		again.free()
	if put:
		put.free()
	live.free()
	DirAccess.remove_absolute(path)


func _carried_in(bag: ItemContainer) -> ItemInstance:
	for item in bag.items():
		if item.carried:
			return item
	return null
