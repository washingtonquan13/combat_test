extends AiTestCase
## Sneaking goes down on a knee, gets up off it, walks and comes to rest on
## it again, each its own clip, and none of it costs the unit its point or
## its orders: it goes at once, ends where it was sent, and a new order cuts
## in on the stop.

var _u: Unit
var _seen: Array[String] = []


func run() -> void:
	_u = load("res://systems/unit_system/unit.tscn").instantiate()
	var body := UnitDefinition.new()
	body.model_scene = load("res://scenes/character_models/cc_male_model.tscn")
	_u.definition = body
	_spawn_parent().add_child(_u)
	_spawned.append(_u)
	_u.faction = &"player"
	_u.global_position = Vector3(-6, 0, 0)
	await _frames(5)
	if _u.animator().locomotion == null:
		check("SETUP: the unit has a locomotion set", false)
		return
	_seen.clear()
	_u.sneaking = true
	await _frames(90)
	check("it goes down, then holds low", _seen == ["crouch_in", "crouch_idle"], str(_seen))

	_seen.clear()
	var from: Vector3 = _u.global_position
	_u.move_to(from + Vector3(6, 0, 0))
	await _frames(1)
	var route: float = _u.remaining_distance() + _u.global_position.distance_to(from)
	await _frames(35)
	check("it is on its way within 0.6 s", _u.global_position.distance_to(from) > 0.2)
	await _until_still()
	check("up, along and down again, each by its clip",
		_seen == ["crouch_start", "crouch_walk", "crouch_stop", "crouch_idle"], str(_seen))
	check_equalf("it ends on its point", _u.global_position.distance_to(from), route, 0.02)

	_seen.clear()
	_u.move_to(from)
	for i in 600:
		if _shown() == "crouch_stop":
			break
		await _frames(1)
	await _frames(15)
	_u.move_to(from + Vector3(0, 0, 5))
	await _frames(3)
	check("an order cuts in on the stop", _shown() == "crouch_walk", _shown())
	await _until_still()

	_seen.clear()
	_u.sneaking = false
	await _frames(120)
	check("it stands up", _seen == ["crouch_out", "idle"], str(_seen))

	var sword := ItemInstance.new(load("res://data/items/iron_sword.tres"))
	_u.equip_item(EquipSlot.hand_slot(_u.active_weapon_set, false), sword)
	_u.set_weapons_sheathed(false)
	await _frames(60)
	check("SETUP: it stands in the sword's guard", _shown() == "Stance_Sword", _shown())
	_seen.clear()
	_u.sneaking = true
	await _frames(90)
	check("weapon in hand it goes down the same", _seen == ["crouch_in", "crouch_idle"], str(_seen))
	_seen.clear()
	_u.sneaking = false
	await _frames(120)
	check("and gets up into its guard", _seen == ["crouch_out", "Stance_Sword"], str(_seen))
	free_spawned()


func _shown() -> String:
	return String(_u.animator().playback.current_animation).get_slice("/", 1)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
		if _shown() != "" and (_seen.is_empty() or _seen[-1] != _shown()):
			_seen.append(_shown())


func _until_still() -> void:
	for i in 900:
		await _frames(1)
		if not _u.is_moving() and _shown() == "crouch_idle":
			return
