extends AiTestCase
## Someone standing on the overworld map talks the way a negotiation does:
## the map's own talk band opens over a map that does not move, and the
## people talking are Characters only. The NPC's Character is built from
## its definition, and the party's comes from the travelling group, which
## has no bodies. The party's icon holds still while they talk. The band
## closes when the talk ends, and also when a load pulls the world out
## from under it.
##
## Real scenes are instanced bare under the suite's root: an avatar, the
## NPC and the band. There is no MainRoot and no world load.

const PLACEHOLDER: String = "res://data/units/npcs/placeholder.tres"


func run() -> void:
	var saved_groups: Array[PartyGroup] = PartyManager.groups.duplicate()
	var saved_active: PartyGroup = PartyManager.active_group
	var group := PartyGroup.new()
	var record := PartyMemberData.new()
	record.display_name = "Traveller"
	record.faction = &"player"
	record.is_leader = true
	var traveller: Character = group.add_record(record)
	PartyManager.groups = [group]
	PartyManager.active_group = group

	var panel: Control = preload("res://ui/map_talk_panel.tscn").instantiate()
	_root.add_child(panel)
	var avatar: OverworldAvatar = preload("res://world/overworld_avatar.tscn").instantiate()
	_root.add_child(avatar)
	avatar.active = true
	var npc: OverworldNpc = preload("res://world/overworld_npc.tscn").instantiate()
	npc.definition = load(PLACEHOLDER)
	_root.add_child(npc)
	npc.global_position = Vector3(2.0, 0.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame

	npc.activate()
	var c: Conversation = Conversations.current
	check("talking to the NPC opens a map_talk conversation", c != null and c.presentation == &"map_talk",
		"none" if c == null else String(c.presentation))
	if c == null:
		_restore(saved_groups, saved_active, [panel, avatar, npc, traveller])
		return
	check("on the placeholder's own tree", c._root != null and c._root.id == "placeholder_hub",
		"rooted at %s" % (c._root.id if c._root else "nothing"))
	check("the party speaks as its travelling Character", c.character_of("player") == traveller)
	var them: Character = c.character_of("npc")
	check("the NPC is a Character with no body, named by its definition",
		them != null and them.body == null and them.display_name == "The Placeholder")
	check("the band is up", panel.is_visible_in_tree())
	var stood: Vector3 = avatar.global_position
	Input.action_press("camera_pan_forward")
	await get_tree().create_timer(0.3).timeout
	Input.action_release("camera_pan_forward")
	check("a held key does not walk the party off while it talks",
		avatar.global_position.distance_to(stood) < 0.05,
		"moved %.2f" % avatar.global_position.distance_to(stood))
	await get_tree().process_frame
	var choices: String = (panel.get_node("%ChoicesText") as RichTextLabel).get_parsed_text()
	check("and lists the menu once the intro has been read on", choices.contains("Who are you supposed to be?")
		or choices.contains("Continue"), choices)

	# Talk to the end through the band's own rows: Continue past the intro
	# if it is showing, then the menu's last row.
	for _i in 6:
		if c.ended:
			break
		var ids: Array[StringName] = panel._current_ids
		if ids.is_empty():
			await get_tree().process_frame
			continue
		panel._on_meta_clicked(ids.size() - 1)
		await get_tree().process_frame
	check("the last row ends the talk", c.ended)
	check("and the band goes with it", not panel.is_visible_in_tree())
	check("leaving no conversation running", Conversations.current == null)

	# Pulled out from under: a load starting ends it, and the band closes.
	npc.activate()
	check("SETUP: a second talk opened", Conversations.current != null)
	WorldManager.world_loading.emit(null)
	check("a load ends the talk", Conversations.current == null)
	await get_tree().process_frame
	check("and closes the band", not panel.is_visible_in_tree())

	_restore(saved_groups, saved_active, [panel, avatar, npc, traveller])


func _restore(groups: Array[PartyGroup], active: PartyGroup, nodes: Array) -> void:
	Conversations.abort()
	UIStack.close_all()
	PartyManager.groups = groups
	PartyManager.active_group = active
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()
	await get_tree().process_frame
