extends AiTestCase
## A pressure plate (Trap) casts its ability on whoever stands on it, once,
## sets off the traps linked to it, and stays spent through a save. An
## ON_USE trap goes off when the prop is used, not when it is examined.

const PLATE: PackedScene = preload("res://systems/interaction_system/props/pressure_plate.tscn")


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 30, [melee()], Vector3(5, 0, 0))
	var plate: Node3D = PLATE.instantiate()
	_root.add_child(plate)
	plate.global_position = Vector3.ZERO
	var vent: Node3D = PLATE.instantiate()
	_root.add_child(vent)
	vent.global_position = Vector3(20, 0, 0)
	var trap: Trap = Trap.find_on(plate)
	var linked: Trap = Trap.find_on(vent)
	trap.linked = [trap.get_path_to(vent)]
	var times: Array[int] = [0]
	trap.triggered.connect(func(_by: Unit) -> void: times[0] += 1)
	await get_tree().physics_frame

	ada.global_position = Vector3(0.9, 0, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("beside the plate, nothing", trap.is_live())

	var before: int = ada.get_pool(StatIds.HP)
	ada.global_position = Vector3(0.2, 0, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("stepping on it sets it off", trap.fired)
	check("its fireball hurts who stood there", ada.get_pool(StatIds.HP) < before)
	check("the linked trap went off with it", linked.fired)
	check("it is plain to see now", not Hidden.conceals(plate))

	# Counted, not read off HP: the fire it leaves burns on its own clock.
	ada.global_position = Vector3(5, 0, 0)
	await get_tree().physics_frame
	ada.global_position = Vector3(0.2, 0, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("it goes off only once", times[0] == 1)

	var copy: Node3D = PLATE.instantiate()
	_root.add_child(copy)
	Trap.find_on(copy).load_state(trap.save_state())
	check("spent survives a save", not Trap.find_on(copy).is_live())

	var chest: Node3D = PLATE.instantiate()
	_root.add_child(chest)
	chest.global_position = Vector3(-20, 0, 0)
	var on_use: Trap = Trap.find_on(chest)
	on_use.trigger = Trap.Trigger.ON_USE
	check("examining doesn't spring it", not ExamineInteraction.new().springs_traps())
	Trap.sprung_by_use(chest, ada)
	check("using it does", on_use.fired)
