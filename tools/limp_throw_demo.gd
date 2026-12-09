extends "res://tools/props_physics_demo.gd"
## Recorded showcase - NOT a test. A thrown living unit flies limp along
## the throw's arc (LimpBody), lies where it landed, then gets up; one
## the landing kills stays down as a corpse.

const MALE: PackedScene = preload("res://scenes/character_models/cc_male_model.tscn")


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	_hero.set_base_stat(StatIds.DX, 16)
	_hero.set_base_stat(StatIds.ST, 25)
	SelectionManager.select(_hero)
	_origin = _hero.global_position
	_ahead = _hero.visual_forward()
	_right = _ahead.cross(Vector3.UP)

	var first: Unit = _friend(_at(-1.1, 0.5), 300)
	var second: Unit = _friend(_at(-1.1, -0.5), 300)
	second.definition.model_scene = MALE
	var third: Unit = _friend(_at(-0.3, 1.2), 1)
	await _wait(1.5)

	_say("A living friend, thrown. It goes limp along the throw's arc")
	await _watch(first, 2.5)
	_toss(first, _at(-4.5, 2.0))
	await _watch(first, 1.5)
	_say("It lies where it landed, then gets up")
	await _stood(first)
	await _watch(first, 1.5)

	_say("Another, thrown the other way")
	await _watch(second, 2.0)
	_toss(second, _at(-4.5, -2.5))
	await _watch(second, 1.5)
	await _stood(second)
	await _watch(second, 1.5)

	_hero.move_to(third.global_position + (_hero.global_position - third.global_position).normalized() * 1.0)
	while _hero.is_moving():
		await get_tree().process_frame
	_say("One with 1 HP: the landing kills it, and it stays down as a corpse")
	var last: Vector3 = _at(-2.5, 5.0)
	await _watch(third, 2.5)
	_toss(third, last)
	var left := 7.0
	while left > 0.0:
		if is_instance_valid(third) and third.is_alive():
			_look(third.global_position + Vector3.UP * 0.6, 6.0)
		await get_tree().process_frame
		left -= get_process_delta_time()
	get_tree().quit()


## Keeps the camera close on a unit.
func _watch(unit: Unit, seconds: float) -> void:
	var left := seconds
	while left > 0.0:
		if is_instance_valid(unit):
			_look(unit.global_position + Vector3.UP * 0.6, 6.0)
		await get_tree().process_frame
		left -= get_process_delta_time()


func _friend(at: Vector3, hp: int) -> Unit:
	var unit: Unit = _dummy(0.0, 0.0)
	unit.set_base_stat(StatIds.HP, hp)
	unit.set_pool(StatIds.HP, hp)
	unit.global_position = at
	return unit


func _toss(unit: Unit, at: Vector3) -> void:
	var refusal: String = ThrowAbility.refusal_for_thing(_hero, unit)
	if refusal != "":
		print("== NOTE: throw refused: ", refusal)
	_hero.reset_turn_actions()
	_hero.use_ability(ThrowAbility.bound_thing(_hero, unit), at)


func _stood(unit: Unit) -> void:
	var waited := 0.0
	while waited < 10.0 and is_instance_valid(unit) and unit.is_busy():
		_look(unit.global_position + Vector3.UP * 0.6, 6.0)
		await get_tree().process_frame
		waited += get_process_delta_time()
	print("== (stood after %.1f s, alive %s)" % [waited, is_instance_valid(unit) and unit.is_alive()])
