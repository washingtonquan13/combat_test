extends "res://tools/item_layer_demo.gd"
## Recorded walkthrough of hidden things being found - NOT a test. Boots
## into the quarry (neither thing is in reach of the arrival point), puts
## the party a few metres short of the hidden stash,
## shows the stash is scenery (no hover, no menu), walks up until someone's
## Perception finds it (overhead line, blue glow, log line), opens its menu,
## then does the same for the secret lever and pulls it to unlock the chest.
##
## Both things get +10 to be found so the recording doesn't depend on the
## dice; the authored values are untouched.


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	var hero: Unit = PartyManager.leader
	SelectionManager.select(hero)
	var quarry: Node = hero.get_parent()
	while quarry and quarry.get_node_or_null(^"HiddenStash") == null:
		quarry = quarry.get_parent()
	var stash: Node3D = quarry.get_node(^"HiddenStash")
	var lever_prop: Node3D = quarry.get_node(^"SecretLever")
	var chest: Node3D = quarry.get_node(^"LockedChest")
	var stash_hidden := Hidden.find_on(stash)
	var lever_hidden := Hidden.find_on(lever_prop)
	stash_hidden.modifier += 10
	lever_hidden.modifier += 10

	# Neither is in reach of where the party arrives: they start unfound.
	_check("arrival: neither is found yet", not stash_hidden.found and not lever_hidden.found)
	var start := stash.global_position + Vector3(0.0, 0.0, -6.5)
	var party: Array[Unit] = []
	for unit in UnitQuery.living_units(get_tree()):
		if unit.is_player_controlled():
			party.append(unit)
	for i in party.size():
		party[i].global_position = start + Vector3((i - (party.size() - 1) * 0.5) * 1.2, 0.0, -1.0 * mini(i, 1))
	await _wait(2.5)

	_say("A hidden stash by the well: just scenery for now")
	var camera: Camera3D = hero.get_viewport().get_camera_3d()
	var aim := camera.unproject_position(stash.global_position + Vector3(0, 0.3, 0))
	await _glide(aim, 0, 30)
	await _wait(1.0)
	_check("unfound: the stash is concealed", Hidden.conceals(stash))
	await _click(aim, MOUSE_BUTTON_RIGHT)
	await _wait(1.0)
	_check("unfound: right-click opens no menu", not InteractionMenu._popup.visible)

	_say("Walk closer: whoever is in reach and sees it rolls Perception")
	hero.move_to(stash.global_position + Vector3(0.0, 0.0, -2.5))
	var waited := 0.0
	while not stash_hidden.found and waited < 10.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_check("the stash was found", stash_hidden.found)
	await _wait(3.0)

	_say("Found: it can be used now")
	aim = camera.unproject_position(stash.global_position + Vector3(0, 0.3, 0))
	await _glide(aim, 0, 20)
	await _click(aim, MOUSE_BUTTON_RIGHT)
	await _wait(2.0)
	_check("found: the menu opens", InteractionMenu._popup.visible)
	InteractionMenu._popup.hide()
	await _wait(0.5)

	_say("A secret lever by the locked chest")
	hero.move_to(lever_prop.global_position + Vector3(-2.0, 0.0, -1.5))
	waited = 0.0
	while not lever_hidden.found and waited < 12.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_check("the lever was found", lever_hidden.found)
	await _wait(3.0)

	_say("Pull it: the chest unlocks")
	PullLeverInteraction.new().execute(hero, lever_prop)
	await _wait(1.5)
	var lock := Lock.find_on(chest)
	_check("the chest is unlocked", lock == null or not lock.locked)
	await _wait(1.5)
	print("DEMO RESULT: %d/%d passed" % [_passed, _passed + _failed.size()])
	for what in _failed:
		print("  failed: ", what)
	get_tree().quit()
