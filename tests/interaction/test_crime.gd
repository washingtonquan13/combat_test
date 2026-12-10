extends AiTestCase
## Ownership and crime (Owned, CrimeManager, docs/systems/crime.md): a
## stolen item keeps who it was taken from through a save; the owner, not
## a stranger, witnesses; a seen crime is a confrontation, where handing
## the goods back returns them and warns; a second crime while warned is
## a fight. Unseen, a theft in the open is noticed on the owner's next
## turn; they forget after SEARCH_ROUNDS, or confront a thief they spot.
## Where a Jail keeps order, the witness calls a guard, who does the
## talking; coming quietly locks the thief up with the goods as evidence
## until the sentence is served and the door opens.

const OWNER := &"crime_test_owner"


func run() -> void:
	_a_stolen_item_saves_its_owner()
	_a_stolen_crate_is_stolen_with_what_it_holds()
	await _a_seen_crime_is_confronted()
	FlagManager.clear_flag(CrimeManager.WARNED_FLAG + String(OWNER))
	await _an_unseen_theft_is_noticed()
	FlagManager.clear_flag(CrimeManager.WARNED_FLAG + String(OWNER))
	await _a_bribe_then_a_dead_owner()
	FlagManager.clear_flag(CrimeManager.WARNED_FLAG + String(OWNER))
	_trespass_is_warned_then_fought()
	FlagManager.clear_flag(CrimeManager.WARNED_FLAG + String(OWNER))
	await _a_guard_comes_and_jails_the_thief()


func _a_stolen_item_saves_its_owner() -> void:
	var item: ItemInstance = ItemInstance.from_dict({"id": &"healing_potion"})
	item.owner_id = OWNER
	CrimeManager.mark_stolen(item, item.owner_id)
	var back: ItemInstance = ItemInstance.from_dict(item.to_dict())
	check("a stolen item is nobody's and says whose it was, through a save",
			back.owner_id == &"" and back.stolen_from == OWNER)


func _a_stolen_crate_is_stolen_with_what_it_holds() -> void:
	var thief: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	PartyManager.add_member(thief)
	var crate: MovableProp = load("res://systems/interaction_system/props/crate.tscn").instantiate()
	thief.get_parent().add_child(crate)
	Owned.set_owner_of(crate, OWNER)
	var cup: ItemInstance = ItemInstance.from_dict({"id": &"healing_potion"})
	StashComponent.find_on(crate).put(cup)
	var item: ItemInstance = Carried.of(crate).as_item()
	var crime: Dictionary = CrimeManager.took_thing(thief, crate, item)
	var held: Array = item.carried.contents.items()
	check("a crate carried off is stolen, and so is all it holds",
			crime.get("kind") == CrimeManager.THEFT and item.stolen_from == OWNER and not held.is_empty()
			and held.all(func(h: ItemInstance) -> bool: return h.stolen_from == OWNER and h.owner_id == &""),
			"%s, %d held" % [item.stolen_from, held.size()])
	check("it is worth what it holds", CrimeManager.worth_of(item) >= Shop.value_of_one(cup) and Shop.value_of_one(cup) > 0,
			str(CrimeManager.worth_of(item)))
	check("thrown from the bag it is a crime again", CrimeManager.threw_stolen(thief, item).get("kind") == CrimeManager.MOVE)
	crate.queue_free()
	PartyManager.remove_member(thief)
	free_spawned()


func _a_seen_crime_is_confronted() -> void:
	var thief: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var owner: Unit = spawn_unit(&"neutral", 10, 10, 20, [melee()], Vector3(0.0, 0.0, 2.0))
	var stranger: Unit = spawn_unit(&"bandit", 10, 10, 20, [melee()], Vector3(2.0, 0.0, 0.0))
	owner.persistent_id = OWNER
	owner.look_at(thief.global_position, Vector3.UP, true)
	stranger.look_at(thief.global_position, Vector3.UP, true)
	PartyManager.add_member(thief)
	FlagManager.clear_flag(CrimeManager.WARNED_FLAG + String(OWNER))

	var cup: ItemInstance = ItemInstance.from_dict({"id": &"healing_potion"})
	var crime: Dictionary = CrimeManager.took_item(thief, cup, OWNER)
	check("the owner sees it; a stranger doesn't care", crime.get("witnesses", []) == [owner],
			str(crime.get("witnesses")))
	PartyManager.inventory.add(cup)

	await thief.get_tree().process_frame
	var talk: Conversation = Conversations.current
	check("and confronts the thief, no fight", talk != null and talk.cast.get("npc") == owner
			and talk.cast.get("player") == thief and not owner.in_combat())
	if talk:
		var give_back: StringName = await _choice_saying(talk, "take it back")
		talk.choose(give_back)
		for i in 200:
			if talk.ended:
				break
			talk.complete()
			talk.advance()
			await thief.get_tree().process_frame
	check("giving it back puts it in the owner's pockets, theirs again",
			not PartyManager.inventory.has_instance(cup) and owner.pockets().items().has(cup)
			and cup.owner_id == OWNER and cup.stolen_from == &"")
	check("and lets the thief off, warned", CrimeManager.is_warned(OWNER) and not owner.in_combat())

	CrimeManager.commit(CrimeManager.THEFT, thief, OWNER, "cup")
	await thief.get_tree().process_frame
	check("seen again while warned: a fight, no talk", Conversations.current == null
			and owner.in_combat() and owner.is_hostile_to(thief))

	for encounter in CombatManager.encounters.duplicate():
		if is_instance_valid(encounter) and encounter.is_running:
			encounter.finish(&"")
	PartyManager.remove_member(thief)
	free_spawned()


func _an_unseen_theft_is_noticed() -> void:
	var thief: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var owner: Unit = spawn_unit(&"neutral", 10, 10, 20, [melee()], Vector3(0.0, 0.0, 2.0))
	owner.persistent_id = OWNER
	owner.look_at(Vector3(0.0, 0.0, 4.0), Vector3.UP, true)
	PartyManager.add_member(thief)

	var cup: ItemInstance = ItemInstance.from_dict({"id": &"healing_potion"})
	var crime: Dictionary = CrimeManager.took_item(thief, cup, OWNER)
	PartyManager.inventory.add(cup)
	check("taken behind the owner's back: unseen, not noticed yet",
			crime.get("witnesses", [1]).is_empty() and not CrimeManager.is_searching(OWNER))
	RoundClock.tick()
	check("on their next turn they find it gone and look out", CrimeManager.is_searching(OWNER))
	for i in CrimeManager.SEARCH_ROUNDS:
		RoundClock.tick()
	check("and forget after the search", not CrimeManager.is_searching(OWNER))

	var plate: ItemInstance = ItemInstance.from_dict({"id": &"healing_potion"})
	CrimeManager.took_item(thief, plate, OWNER)
	PartyManager.inventory.add(plate)
	RoundClock.tick()
	owner.look_at(thief.global_position, Vector3.UP, true)
	for i in 90:
		if Conversations.current:
			break
		await get_tree().physics_frame
	var talk: Conversation = Conversations.current
	check("searching, they spot the thief with it and confront them",
			talk != null and talk.cast.get("npc") == owner and not CrimeManager.is_searching(OWNER))
	if talk:
		talk.choose(await _choice_saying(talk, "take it back"))
		for i in 200:
			if talk.ended:
				break
			talk.complete()
			talk.advance()
			await get_tree().process_frame
	for item in PartyManager.inventory.items():
		if item == cup:
			PartyManager.inventory.remove(cup)
	PartyManager.remove_member(thief)
	free_spawned()


func _a_bribe_then_a_dead_owner() -> void:
	var thief: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var owner: Unit = spawn_unit(&"neutral", 10, 10, 20, [melee()], Vector3(0.0, 0.0, 2.0))
	owner.persistent_id = OWNER
	owner.look_at(thief.global_position, Vector3.UP, true)
	PartyManager.add_member(thief)
	var gold_was: int = CurrencyManager.gold
	CurrencyManager.add_gold(100)

	var cup: ItemInstance = ItemInstance.from_dict({"id": &"healing_potion"})
	CrimeManager.took_item(thief, cup, OWNER)
	PartyManager.inventory.add(cup)
	await get_tree().process_frame
	var talk: Conversation = Conversations.current
	var price: int = CrimeManager.bribe_price()
	check("the bribe is the floor or the goods' worth, whichever is more",
			price == maxi(CrimeManager.BRIBE_FLOOR, cup.definition.value), str(price))
	if talk:
		talk.choose(await _choice_saying(talk, "Buy yourself"))
		for i in 200:
			if talk.ended:
				break
			talk.complete()
			talk.advance()
			await get_tree().process_frame
	check("paid, they look away: gold spent, goods kept, the party warned",
			CurrencyManager.gold == gold_was + 100 - price and PartyManager.inventory.has_instance(cup)
			and CrimeManager.is_warned(OWNER) and not owner.in_combat(),
			"gold %d->%d price %d kept %s warned %s fight %s talk %s" % [gold_was + 100, CurrencyManager.gold, price,
			PartyManager.inventory.has_instance(cup), CrimeManager.is_warned(OWNER), owner.in_combat(),
			talk.current_node.id if talk and talk.current_node else "none"])
	owner.die()
	check("killed, the owner forgets: the warning is gone", not CrimeManager.is_warned(OWNER))

	PartyManager.inventory.remove(cup)
	CurrencyManager.gold = gold_was
	PartyManager.remove_member(thief)
	free_spawned()


func _trespass_is_warned_then_fought() -> void:
	var thief: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var owner: Unit = spawn_unit(&"neutral", 10, 10, 20, [melee()], Vector3(0.0, 0.0, 3.0))
	owner.persistent_id = OWNER
	owner.look_at(thief.global_position, Vector3.UP, true)
	PartyManager.add_member(thief)
	var area := TrespassArea.new()
	area.owner_id = OWNER
	area.size = Vector3(2.0, 4.0, 2.0)
	owner.get_parent().add_child(area)
	area.global_position = thief.global_position

	area.look()
	check("seen trespassing, they are warned off, no fight",
			area.has_warned(thief) and not owner.in_combat())
	area._warned[thief] = TrespassArea.GRACE_ROUNDS * RoundClock.ROUND_SECONDS
	area.look()
	check("still there after the grace, it's a fight", owner.in_combat())

	area.queue_free()
	PartyManager.remove_member(thief)
	free_spawned()


func _a_guard_comes_and_jails_the_thief() -> void:
	for encounter in CombatManager.encounters.duplicate():
		if is_instance_valid(encounter) and encounter.is_running:
			encounter.finish(&"")
	# The trespass check's units are freed at the end of this frame; until
	# then its owner, fighting, still answers to OWNER.
	await get_tree().process_frame
	var thief: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var owner: Unit = spawn_unit(&"neutral", 10, 10, 20, [melee()], Vector3(0.0, 0.0, 2.0))
	var guard: Unit = spawn_unit(&"neutral", 10, 10, 20, [melee()], Vector3(6.0, 0.0, 0.0))
	owner.persistent_id = OWNER
	guard.persistent_id = &"crime_test_guard"
	thief.persistent_id = &"crime_test_thief"
	owner.look_at(thief.global_position, Vector3.UP, true)
	PartyManager.add_member(thief)
	var jail: Jail = load("res://systems/crime_system/jail_cell.tscn").instantiate()
	jail.owner_ids = [OWNER]
	jail.guard_ids = [guard.persistent_id]
	owner.get_parent().add_child(jail)
	jail.global_position = Vector3(20.0, 0.0, 0.0)
	await get_tree().physics_frame  # The new bodies reach the physics space.

	var cup: ItemInstance = ItemInstance.from_dict({"id": &"healing_potion"})
	CrimeManager.took_item(thief, cup, OWNER)
	PartyManager.inventory.add(cup)
	await get_tree().process_frame
	check("the owner calls a guard rather than talking",
			Conversations.current == null and CrimeManager.summoned_guard() == guard,
			"talk %s summoned %s jail %s near %s owner_fight %s" % [Conversations.current, CrimeManager.summoned_guard(),
			Jail.for_owner(owner, OWNER), jail.guard_near(thief.global_position), owner.in_combat()])
	CrimeManager._summoned.t = CrimeManager.GUARD_COME_SECONDS
	for i in 30:
		if Conversations.current:
			break
		await get_tree().physics_frame
	var talk: Conversation = Conversations.current
	check("the guard does the talking", talk != null and talk.cast.get("npc") == guard)
	if talk:
		talk.choose(await _choice_saying(talk, "come quietly"))
		for i in 200:
			if talk.ended:
				break
			talk.complete()
			talk.advance()
			await get_tree().process_frame
	for i in 600:
		if is_instance_valid(jail.prisoner):
			break
		await get_tree().process_frame
	var chest := StashComponent.find_on(jail.evidence)
	check("coming quietly: locked in the cell, the goods kept as evidence, the owner forgives",
			jail.prisoner == thief and not jail.door.is_open
			and thief.global_position.distance_to(jail.cell.global_position) < 1.5
			and not PartyManager.inventory.has_instance(cup)
			and chest != null and chest.inventory.get_container().has_instance(cup)
			and not CrimeManager.is_warned(OWNER),
			"prisoner %s open %s dist %.2f kept %s" % [jail.prisoner, jail.door.is_open,
			thief.global_position.distance_to(jail.cell.global_position),
			PartyManager.inventory.has_instance(cup)])
	# A save and load mid-sentence: the area is rebuilt from its saved
	# state before it enters the tree, and the party comes back elsewhere.
	var saved: Dictionary = jail.save_state()
	var spot: Vector3 = jail.global_position
	jail.free()
	thief.global_position = Vector3.ZERO
	jail = load("res://systems/crime_system/jail_cell.tscn").instantiate()
	jail.owner_ids = [OWNER]
	jail.guard_ids = [guard.persistent_id]
	jail.load_state(saved)
	owner.get_parent().add_child(jail)
	jail.global_position = spot
	await get_tree().physics_frame
	await get_tree().physics_frame
	var lock := Lock.find_on(jail.door)
	check("a load mid-sentence keeps the prisoner in a locked cell, time still to serve",
			jail.prisoner == thief and not jail.door.is_open and lock.locked
			and thief.global_position.distance_to(jail.cell.global_position) < 1.5
			and jail.seconds_left() > 0.0,
			"saved %s prisoner %s open %s locked %s dist %.2f" % [saved, jail.prisoner, jail.door.is_open,
			lock.locked, thief.global_position.distance_to(jail.cell.global_position)])
	jail._left = 0.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("the sentence served, the door opens", jail.prisoner == null and jail.door.is_open)

	jail.queue_free()
	PartyManager.remove_member(thief)
	free_spawned()


## Shows every line, as a presenter would, until a choice saying `text`
## is offered; its id, or &"" if none ever is.
func _choice_saying(talk: Conversation, text: String) -> StringName:
	for i in 200:
		if talk.waiting.is_empty():
			for choice in talk.snapshot().choices:
				if not choice.get("builtin", false) and text in String(choice.text):
					return choice.id
		talk.complete()
		talk.advance()
		await get_tree().process_frame
	return &""
