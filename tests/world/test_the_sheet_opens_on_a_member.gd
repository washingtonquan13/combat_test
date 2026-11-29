extends AiTestCase
## The character sheet (C) opens on a party member whenever one is alive
## in this world, not only on one who may act right now: an empty
## selection, or the selection on a downed ally, used to open it blank.


func run() -> void:
	var saved_groups: Array[PartyGroup] = PartyManager.groups.duplicate()
	var saved_active: PartyGroup = PartyManager.active_group
	var saved_leader: Unit = PartyManager.leader
	var saved_selection: Array[Unit] = SelectionManager.selected_units.duplicate()
	PartyManager.groups = [] as Array[PartyGroup]
	PartyManager.active_group = null
	PartyManager.leader = null

	var a: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	var b: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(2.0, 0.0, 0.0))
	PartyManager.add_member(a)
	PartyManager.add_member(b)
	var sheet := PartyOverview.new()

	SelectionManager.selected_units = [] as Array[Unit]
	check("nothing selected: the first member", sheet._member_to_show() == a.character)

	b.apply_status(UnitCombat.downed_status())
	SelectionManager.selected_units = [b] as Array[Unit]
	check("a downed ally selected: that ally", sheet._member_to_show() == b.character)

	SelectionManager.selected_units = [] as Array[Unit]
	sheet._shown = b.character
	check("nothing selected: the one last shown", sheet._member_to_show() == b.character)

	sheet.free()
	SelectionManager.selected_units = saved_selection
	PartyManager.groups = saved_groups
	PartyManager.active_group = saved_active
	PartyManager.leader = saved_leader
	free_spawned()
