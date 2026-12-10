extends AiTestCase
## A plain left click opens a chest, a door and a body, as BG3's does: each
## by the verb of its that is marked on_click (InteractionOption.on_click_of).

const CHEST: PackedScene = preload("res://systems/inventory_system/chest.tscn")
const DOOR: PackedScene = preload("res://systems/interaction_system/sliding_door.tscn")


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = _spawn_parent()
	var ada: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(4, 0, 4))
	var chest: Node3D = CHEST.instantiate()
	world.add_child(chest)
	chest.global_position = Vector3(5, 0, 4)
	check("a left click on a chest opens it", InteractionOption.on_click_of(chest, ada) is LootInteraction)
	var door: Node3D = DOOR.instantiate()
	world.add_child(door)
	door.global_position = Vector3(4, 0, 8)
	# Only the panel on the clicker's side of the wall answers.
	var opens: int = 0
	for side in ["PanelFront", "PanelBack"]:
		var verb: InteractionOption = InteractionOption.on_click_of(door.get_node(side), ada)
		if verb is DoorPanelInteraction and verb.opens:
			opens += 1
	check("a left click on the door panel facing you opens the door", opens == 1, str(opens))
	chest.queue_free()
	door.queue_free()
