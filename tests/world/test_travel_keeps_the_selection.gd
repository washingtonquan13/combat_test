extends AiTestCase
## Whoever was selected when the party left an area is who is selected
## when it arrives in the next one, even across the overworld, where the
## bodies are freed and new ones built on the way back.

const HOME := &"test_arena"
const OVERWORLD := &"overworld"

var _host: Control
var _saved_host: Control = null
var _saved_attention: Array[Node] = []
var _snapshot: Dictionary = {}


func run() -> void:
	_saved_host = WorldManager._world_host
	_saved_attention = WorldManager._attention_nodes.duplicate()
	_host = Control.new()
	_root.add_child(_host)
	WorldManager.register_world_host(_host)
	var none: Array[Node] = []
	WorldManager.register_attention_nodes(none)
	_snapshot = {"flags": FlagManager.save_state(), "party": PartyManager.save_state()}

	WorldManager.load_area(HOME)
	await get_tree().process_frame
	var group: PartyGroup = PartyManager.active_group
	if group and group.live_units().size() == 1:
		var record := PartyMemberData.new()
		record.display_name = "Second"
		record.faction = &"player"
		var second: Unit = PartyManager.spawn_member(record, WorldManager.current_world(), group.live_units()[0])
		group.units.append(second)
		PartyManager.add_member(second, group)
	var members: Array[Unit] = group.live_units() if group else []
	if members.size() < 2:
		check("SETUP: a party of two or more in the arena", false, "%d" % members.size())
		_restore()
		return
	var picked: Character = members[1].character
	SelectionManager.select(members[1])

	WorldManager.load_area(OVERWORLD)
	await get_tree().process_frame
	WorldManager.load_area(HOME)
	await get_tree().process_frame

	var selected: Array[Unit] = SelectionManager.selected_units
	check("the same member is selected after the round trip",
		selected.size() == 1 and is_instance_valid(selected[0]) and selected[0].character == picked,
		"%d selected" % selected.size())
	_restore()


func _restore() -> void:
	SelectionManager.deselect_all()
	WorldManager.discard_worlds()
	FlagManager.load_state(_snapshot.get("flags", {}))
	PartyManager.load_state(_snapshot.get("party", {}))
	while PartyManager.groups.size() > 1:
		PartyManager.groups[0].absorb(PartyManager.groups[1])
		PartyManager.groups.remove_at(1)
	if not PartyManager.groups.is_empty():
		PartyManager.active_group = PartyManager.groups[0]
	WorldManager._world_host = _saved_host
	WorldManager._attention_nodes = _saved_attention
	if is_instance_valid(_host):
		_host.queue_free()
