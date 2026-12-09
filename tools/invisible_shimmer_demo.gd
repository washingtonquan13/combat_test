extends "res://tools/sneak_crouch_demo.gd"
## Still of an invisible party member's shimmer - NOT a test. The leader
## turns Invisible beside a visible ally.
##
##   GODOT=<patched exe> tools/render_movie.sh res://tools/invisible_shimmer_demo.tscn recordings/bg3/invisible_shimmer.avi


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	SelectionManager.select(_hero)
	_follow(4.0)
	await _wait(1.5)
	_hero.apply_status(load("res://data/statuses/invisible.tres"))
	await _wait(2.5)
	get_tree().quit()
