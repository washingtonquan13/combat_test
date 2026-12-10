extends AiTestCase
## Ownership and crime (Owned, CrimeManager, docs/systems/crime.md): a
## stolen item keeps who it was taken from through a save; the owner, not
## a stranger, witnesses; a seen crime is a confrontation, where handing
## the goods back returns them and warns; a second crime while warned is
## a fight.

const OWNER := &"crime_test_owner"


func run() -> void:
	_a_stolen_item_saves_its_owner()
	await _a_seen_crime_is_confronted()
	FlagManager.clear_flag(CrimeManager.WARNED_FLAG + String(OWNER))


func _a_stolen_item_saves_its_owner() -> void:
	var item: ItemInstance = ItemInstance.from_dict({"id": &"healing_potion"})
	item.owner_id = OWNER
	CrimeManager.mark_stolen(item, item.owner_id)
	var back: ItemInstance = ItemInstance.from_dict(item.to_dict())
	check("a stolen item is nobody's and says whose it was, through a save",
			back.owner_id == &"" and back.stolen_from == OWNER)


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
