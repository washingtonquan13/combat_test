extends AiTestCase
## The mouse on a way out of the area (ExitHover) outlines its opening and
## nothing else of it, and names the place it leads to; off it, or with
## something else going on, all of it goes. A left click travels, walking up
## first.

const ROUTER_SCRIPT: GDScript = preload("res://systems/indicator_system/ground_click_target.gd")


func wants_world() -> bool:
	return true


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3.ZERO)
	SelectionManager.select(ada, false)
	var way_out: Node3D = load("res://world/shelter/kit/stairs_up.tscn").instantiate()
	var exit := AreaExit.new()
	exit.target_area = &"goblin_quarry"
	way_out.add_child(exit)
	_root.add_child(way_out)
	way_out.global_position = Vector3(0, 0, -8)
	var chest := InteractableProp.new()
	_root.add_child(chest)
	var router: ClickRouter = ROUTER_SCRIPT.new()
	_spawn_parent().add_child(router)
	router.set_process(false)
	var hover := ExitHover.new()
	_root.add_child(hover)
	hover.set_process(false)
	await get_tree().physics_frame

	router.cursor = Cursor.new()
	router.cursor.interactable = way_out
	hover._process(0.0)
	var opening := ExitOpening.find_on(way_out)
	check("the mouse on a way out lights it", hover.shown == way_out)
	check("its opening is outlined in white", UnitOutline.is_marked(opening)
			and opening.get_instance_shader_parameter(UnitOutline.PARAMETER) == ExitHover.COLOR)
	check("the rest of it isn't", not UnitOutline.is_marked(way_out.get_node("Mesh")))
	check("the opening itself is on no camera's layers but the outline's", opening.layers & ~UnitOutline.MASK_BIT == 0)
	var place: String = AreaDatabase.find(&"goblin_quarry").display_name
	check("the place is named by the cursor and on top", hover._tag.visible and hover._tag.text == place
			and hover._title.visible and hover._title.text == place)

	router.cursor.interactable = chest
	hover._process(0.0)
	check("a thing that leads nowhere doesn't light", hover.shown == null and not hover._title.visible)
	check("and the opening goes dark", not UnitOutline.is_marked(opening))

	router.cursor.interactable = way_out
	GameMode.set_process(false)
	var screen := ScreenProp.new()
	ScreenProp.active = screen
	hover._process(0.0)
	check("nothing lights while a screen or a scene has the player", hover.shown == null)
	ScreenProp.active = null
	screen.free()
	GameMode.set_process(true)

	hover._process(0.0)
	way_out.free()
	router.cursor.interactable = null
	hover._process(0.0)
	check("one freed while lit leaves nothing behind", hover.shown == null and hover._lit.is_empty() and not hover._tag.visible)

	for verb: String in ["travel", "stairs_up", "stairs_down"]:
		var option: InteractionOption = load("res://data/interactions/%s.tres" % verb)
		check("%s runs on a left click, from close by" % verb, option.on_click and option.reach > 0.0)
