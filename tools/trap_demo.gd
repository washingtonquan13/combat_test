extends "res://tools/item_layer_demo.gd"
## Recorded walkthrough of the quarry's traps - NOT a test. Boots into the
## quarry, walks the leader up to the hidden fire plate until Perception
## finds it, shows the route going round it, disarms it with a toolkit on
## the odds wheel, then walks across the tripwire nobody has found so it
## goes off.
##
## The plate gets +10 to be found, the wire -30 so it stays hidden, and the
## disarm dice are seeded to succeed, so the recording doesn't depend on
## luck; the authored values are untouched.


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	var hero: Unit = PartyManager.leader
	SelectionManager.select(hero)
	var quarry: Node = hero.get_parent()
	while quarry and quarry.get_node_or_null(^"FirePlate") == null:
		quarry = quarry.get_parent()
	var plate: Node3D = quarry.get_node(^"FirePlate")
	var wire: Node3D = quarry.get_node(^"WebTripwire")
	var plate_trap: Trap = Trap.find_on(plate)
	var wire_trap: Trap = Trap.find_on(wire)
	var plate_hidden: Hidden = Hidden.find_on(plate)
	Hidden.find_on(wire).modifier -= 30
	plate_hidden.modifier += 10
	_check("both traps start live and hidden", plate_trap.is_live() and wire_trap.is_live() and Hidden.conceals(plate) and Hidden.conceals(wire))

	# Only the leader walks: the rest wait out of the way.
	for unit in UnitQuery.living_units(get_tree()):
		if unit.is_player_controlled() and unit != hero:
			unit.global_position = Vector3(-6, 0, 40)
	hero.global_position = plate.global_position + Vector3(0, 0, -7.0)
	await _wait(2.0)
	var camera: Camera3D = hero.get_viewport().get_camera_3d()

	_say("A pressure plate hides on this path. Walk up and Perception rolls")
	hero.move_to(plate.global_position + Vector3(0, 0, -2.5))
	var waited := 0.0
	while not plate_hidden.found and waited < 10.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_check("Perception found the plate", plate_hidden.found)
	_check("and it didn't go off", not plate_trap.fired)
	await _wait(3.0)

	_say("Known now: a route past it goes round")
	var beyond := plate.global_position + Vector3(0, 0, 3.5)
	await _glide(camera.unproject_position(beyond), 0, 30)
	await _wait(1.5)
	hero.move_to(beyond)
	await _wait(4.0)
	_check("walked past without setting it off", not plate_trap.fired)

	_say("Disarm it: a toolkit and a Traps roll on the odds wheel")
	var kit := DisarmTrapInteraction.TOOLKIT
	if not PartyManager.inventory.has(kit):
		PartyManager.inventory.add(ItemInstance.new(kit, 1))
	hero.move_to(plate.global_position + Vector3(0, 0, 1.2))
	await _wait(2.0)
	var disarm := DisarmTrapInteraction.new()
	var target: int = SkillCalculator.get_skill_level(hero.character, DisarmTrapInteraction.SKILL).skill_level
	disarm.rng = _seeded(target)
	disarm.execute(hero, plate)
	# The wheel waits for the player: click Roll, watch it spin, click Continue.
	await _wait(1.5)
	await _press_wheel_button()
	await _wait(4.5)
	await _press_wheel_button()
	await _wait(0.5)
	_check("the plate is disarmed", plate_trap.disarmed and not plate_trap.fired)
	await _wait(2.5)

	_say("A tripwire nobody has spotted")
	hero.move_to(wire.global_position + Vector3(2.0, 0, 0))
	waited = 0.0
	while not wire_trap.fired and waited < 20.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_check("crossing the wire sets it off", wire_trap.fired)
	await _wait(4.0)
	print("DEMO RESULT: %d/%d passed" % [_passed, _passed + _failed.size()])
	for what in _failed:
		print("  failed: ", what)
	get_tree().quit()


## Clicks the odds wheel's Roll / Continue button.
func _press_wheel_button() -> void:
	var wheel: SkillCheckWheelPopup = SkillCheckWheelPopup._shown
	var button: Button = wheel._continue_button
	_check("the wheel shows its button", wheel.visible and button.is_visible_in_tree())
	var at: Vector2 = button.get_global_transform_with_canvas() * (button.size * 0.5)
	if button.get_viewport().get_visible_rect().size.x < 400:
		button.pressed.emit()  # headless window is 64 px: nothing to click on
		return
	await _glide(at, 0, 20)
	await _click(at)


## Dice that succeed rolled against target.
func _seeded(target: int) -> RandomNumberGenerator:
	for seed in 1000:
		var probe := RandomNumberGenerator.new()
		probe.seed = seed
		if SuccessRoll.roll_vs(target, probe).success:
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			return rng
	return null
