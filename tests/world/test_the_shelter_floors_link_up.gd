extends AiTestCase
## The shelter's eleven floors (Floor 1 down to B10) join up: taking the
## stairs down lands at the next floor's stairs up and back, Floor 1's
## stairs up lead out to the overworld, B10 has no stairs down, and every
## floor's elevator offers all eleven and has a spot to land on.
##
## Landings are worked out the way WorldManager does on arrival, from the
## floor's scene before it enters the tree (_resolve_entry_spawn_point).

const FLOORS: Array[StringName] = [&"shelter", &"shelter_b1", &"shelter_b2", &"shelter_b3",
	&"shelter_b4", &"shelter_b5", &"shelter_b6", &"shelter_b7", &"shelter_b8", &"shelter_b9",
	&"shelter_b10"]


func run() -> void:
	var scenes := {}
	for id in FLOORS:
		var area: AreaDefinition = load("res://data/areas/%s.tres" % id)
		scenes[id] = (load(area.scene_path) as PackedScene).instantiate()

	var wrong: Array[String] = []
	for i in FLOORS.size():
		var here: Node = scenes[FLOORS[i]]
		var above: StringName = &"overworld" if i == 0 else FLOORS[i - 1]
		if _landing(here, above) != "StairsUp/ArrivalPoint":
			wrong.append("%s from %s lands at %s" % [FLOORS[i], above, _landing(here, above)])
		if i + 1 < FLOORS.size() and _landing(here, FLOORS[i + 1]) != "StairsDown/ArrivalPoint":
			wrong.append("%s from %s lands at %s" % [FLOORS[i], FLOORS[i + 1], _landing(here, FLOORS[i + 1])])
	check("each floor's stairs land at the stairs that lead back", wrong.is_empty(), ", ".join(wrong))
	check("B10 is the bottom: no stairs down",
		scenes[&"shelter_b10"].get_node_or_null("StairsDown") == null)

	var lifts: Array[String] = []
	for id in FLOORS:
		var here: GameArea = scenes[id]
		var landing: Node3D = here.get_spawn_point(ElevatorInteraction.ARRIVAL)
		var buttons: Array[StringName] = []
		for option in here.get_node("Elevator").interactions:
			if option is ElevatorInteraction:
				buttons.append(option.floor_area)
		if landing == null or landing.name != ElevatorInteraction.ARRIVAL or buttons != FLOORS:
			lifts.append("%s: landing %s, buttons %s" % [id, landing, buttons])
	check("every floor's elevator offers all eleven and has a landing", lifts.is_empty(),
		", ".join(lifts))

	for scene in scenes.values():
		scene.free()


func _landing(world: Node, from_area: StringName) -> String:
	return String(WorldManager._resolve_entry_spawn_point(world, &"", from_area))
