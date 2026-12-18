extends Node
## LAB CHECK runner: runs water_orb_ability_case.gd the way tests/
## test_runner.gd runs a suite, headless, then quits 0/1.

func _ready() -> void:
	await get_tree().process_frame
	SaveManager.autosaves_enabled = false
	var script: GDScript = load("res://tools/water_lab/water_orb/check/water_orb_ability_case.gd")
	if script == null or not script.can_instantiate():
		print("water orb ability check: case failed to load")
		get_tree().quit(1)
		return
	var case: AiTestCase = script.new()
	add_child(case)
	await case.setup()
	await case.run()
	for f in case.failures:
		print("  FAIL - %s" % f)
	print("water orb ability check: %d passed, %d failed" % [case.passes, case.failures.size()])
	await case.teardown()
	get_tree().quit(0 if case.failures.is_empty() else 1)
