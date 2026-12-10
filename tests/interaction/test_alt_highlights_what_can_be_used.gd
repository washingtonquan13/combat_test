extends AiTestCase
## Holding Highlight interactables (InteractableHighlight) outlines and
## labels what the active unit could use in view, never a thing the party
## hasn't found, nor one behind a wall; letting go takes it all down, also
## when a lit thing was freed meanwhile. A right click on a label opens
## its thing's menu, as a right click on the thing would.

const ROUTER_SCRIPT: GDScript = preload("res://systems/indicator_system/ground_click_target.gd")
const STASH: PackedScene = preload("res://systems/interaction_system/props/hidden_stash.tscn")


## A world the player commands, so the router is idle, not locked.
func wants_world() -> bool:
	return true


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3.ZERO)
	var camera := Camera3D.new()
	_root.add_child(camera)
	camera.look_at_from_position(Vector3(0, 6, 8), Vector3(0, 0, 0))
	camera.make_current()
	var highlight := InteractableHighlight.new()
	_root.add_child(highlight)
	highlight.set_process(false)

	var hidden_one: Node3D = _stash(Vector3(-2, 0, 0), false)
	var found_one: Node3D = _stash(Vector3(2, 0, 0), true)
	var walled: Node3D = _stash(Vector3(0, 0, -4), true)
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 0.3)
	shape.shape = box
	wall.add_child(shape)
	_root.add_child(wall)
	wall.global_position = Vector3(0, 1, -3)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var lit: Array[Node3D] = highlight.candidates(camera, ada)
	check("a found stash in view lights", lit.has(found_one))
	check("an unfound one never does", not lit.has(hidden_one))
	check("nor one behind a wall", not lit.has(walled))

	highlight._show(lit)
	var mesh: MeshInstance3D = InteractableHighlight._meshes(found_one)[0]
	check("it is outlined in the highlight colour", UnitOutline.is_marked(mesh)
			and mesh.get_instance_shader_parameter(UnitOutline.PARAMETER) == InteractableHighlight.COLOR)
	check("and named", InteractableHighlight.label_of(found_one) != "" and highlight._labels.has(found_one))

	var router: ClickRouter = ROUTER_SCRIPT.new()
	_spawn_parent().add_child(router)
	router.set_process(false)
	SelectionManager.select(ada, false)
	var label: Label = highlight._labels[found_one]
	check("a label takes the mouse but lets a turned-down click through",
			label.mouse_filter == Control.MOUSE_FILTER_PASS)
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	highlight._on_label_input(right, label, found_one)
	check("a right click on the label opens its thing's menu", InteractionMenu.is_open())
	InteractionMenu.close()
	router.queue_free()

	highlight.clear()
	check("letting go takes the outline off", not UnitOutline.is_marked(mesh))
	check("and the label", highlight._labels.is_empty())

	# A lit thing freed while lit (an item picked up) must not jam it.
	highlight._show(lit)
	found_one.free()
	highlight.clear()
	check("a lit thing going away leaves nothing behind", highlight._labels.is_empty()
			and highlight._lit.is_empty() and highlight.shown.is_empty())
	check("and the outline list forgets it", not UnitOutline.any_shown(highlight.get_world_3d()))


func _stash(at: Vector3, found: bool) -> Node3D:
	var stash: Node3D = STASH.instantiate()
	_root.add_child(stash)
	stash.global_position = at
	var hidden: Hidden = Hidden.find_on(stash)
	hidden.set_physics_process(false)
	hidden.found = found
	return stash
