extends Node
## A fight in the quarry's pit camp with nothing drawn, as fast as the
## computer can: the game's own AI plays both sides with everyone's own
## stats, and a pause before each of the party's turns stands for the player
## thinking. Writes what the music would be told - moods and blows, by
## MusicManager's rules - for tools/compose/fight_render.py (sfpp_test) to
## play a score to.
##
##   GODOT --headless --path . --fixed-fps 30 --audio-driver Dummy \
##     res://tools/fight_music_sim.tscn -- --out=FILE.json [--seed=1]

const MainRootScene: PackedScene = preload("res://MainRoot.tscn")
const WATCHMAN: UnitDefinition = preload("res://data/units/npcs/quarry_watchman.tres")
const CAPTAIN: UnitDefinition = preload("res://data/units/npcs/bandit_captain.tres")
const ARCHER: UnitDefinition = preload("res://data/units/npcs/bandit_archer.tres")
const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")
const LONGEST := 240.0
const THINKING := Vector2(1.5, 4.0)

var _opt := {"seed": "1", "out": "user://fight.json"}
var _time := 0.0
var _began := -1.0
var _mood := MusicManager.EVEN
var _turned := -100.0
var _events: Array[Dictionary] = []
var _party: Array[Unit] = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var p := a.trim_prefix("--").split("=")
		_opt[p[0]] = p[1]
	add_child(MainRootScene.instantiate())
	_run.call_deferred()


func _process(delta: float) -> void:
	_time += delta
	if _began >= 0.0:
		_follow(false)


func _run() -> void:
	await _wait(1.0)
	get_tree().get_first_node_in_group("main_menu")._on_start_pressed()
	await _wait(1.0)
	var creation: Node = get_tree().get_first_node_in_group("character_creation")
	creation._on_auto_fill_pressed()
	await _wait(0.5)
	creation.start_area = &"goblin_quarry"
	creation._on_confirm_pressed()
	await WorldManager.world_focused
	seed(int(_opt["seed"]))
	Engine.physics_ticks_per_second = 30 # half as many steps, near twice as fast
	# No music in here either: loading it is slow.
	MusicManager._loading = true
	Music.silence(0.0)
	var world: Node = WorldManager.current_world()
	world.get_node("CampAmbushTrigger").free()
	CombatManager.turn_started.disconnect(CombatAi._on_turn_started)
	CombatManager.turn_started.connect(_on_turn)

	var hero: Unit = PartyManager.leader
	var middle := Vector3(0.0, -5.9, -41.5)
	hero.global_position = middle
	hero.equip_item(EquipSlot.Slot.SET_1_MAIN_HAND, ItemInstance.new(SWORD))
	_party = [hero, _spawn(WATCHMAN, middle + Vector3(-2.2, 0, 0.6)), _spawn(WATCHMAN, middle + Vector3(2.2, 0, 0.6))]
	for unit in _party:
		unit.faction = &"player"
		if not PartyManager.is_member(unit):
			PartyManager.add_member(unit)
	world.get_node("GoblinShaman").global_position = Vector3(4.5, -5.9, -47.0)
	var foes: Array[Unit] = [world.get_node("Hobgoblin"), world.get_node("GoblinRogue"), world.get_node("GoblinShaman"),
		_spawn(CAPTAIN, Vector3(0.0, -5.9, -47.0)), _spawn(ARCHER, Vector3(-3.0, -5.9, -48.0))]
	foes.resize(int(_opt.get("foes", "3")))
	CombatAi.ai_factions.append(&"player")
	if CombatManager.watched_fight() == null:
		CombatManager.start_combat(_party + foes)
	_began = _time
	MusicManager._enrol_watched()
	for unit in _party + foes:
		print("SIM %s HP %d ST %d DX %d HT %d" % [unit.display_name, unit.get_stat(StatIds.HP), unit.get_stat(StatIds.ST),
			unit.get_stat(StatIds.DX), unit.get_stat(StatIds.HT)])
		unit.took_damage.connect(_on_damage)
		unit.healed.connect(func(_u: Unit, _n: int) -> void: _follow(false))
		unit.downed_changed.connect(func(u: Unit) -> void:
			_follow(true)
			if u.is_downed():
				_blow(u, true, "%s goes down" % u.display_name, true))
		unit.died.connect(func(u: Unit) -> void:
			_follow(true)
			if u.uses_downed_rule():
				_blow(u, true, "%s dies" % u.display_name, true))
	var told := 0
	print("SIM fight starts, wall %.1f s" % (Time.get_ticks_msec() / 1000.0))
	while _time - _began < LONGEST and CombatManager.watched_fight() != null:
		await get_tree().process_frame
		MusicManager._enrol_watched()
		if int(_time - _began) / 20 > told:
			told += 1
			print("SIM at %.0f s, wall %.1f s, frame %.1f ms, step %.1f ms, cap %d" % [_time - _began, Time.get_ticks_msec() / 1000.0,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Engine.max_fps])
	var length := _time - _began
	var file := FileAccess.open(_opt["out"], FileAccess.WRITE)
	file.store_string(JSON.stringify({"seconds": length, "hit_gap": MusicManager.HIT_GAP, "fall_gap": MusicManager.FALL_GAP,
		"light_gap": MusicManager.LIGHT_GAP, "finished": CombatManager.watched_fight() == null, "events": _events}, " "))
	file.close()
	print("SIM DONE seed %s: %.1f s, finished %s, %d events, last mood %s" % [_opt["seed"], length,
		CombatManager.watched_fight() == null, _events.size(), _mood])
	get_tree().quit()


func _on_turn(unit: Unit) -> void:
	if unit in _party:
		await _wait(randf_range(THINKING.x, THINKING.y))
		if not is_instance_valid(unit) or unit.is_downed():
			CombatManager.end_turn(unit)
			return
	CombatAi._on_turn_started(unit)


func _on_damage(unit: Unit, amount: int) -> void:
	_follow(true)
	var full: float = maxf(unit.get_stat(StatIds.HP), 1.0)
	var says := "%s takes %d of %d%s" % [unit.display_name, amount, full, ", critical" if unit.last_hit_critical else ""]
	if unit.last_hit_critical or amount * 2 > full or (unit.get_pool(StatIds.HP) <= 0 and not unit.uses_downed_rule()):
		_blow(unit, true, says)
	elif amount >= full * MusicManager.LIGHT_BLOW:
		_blow(unit, false, says)


func _follow(struck: bool) -> void:
	if CombatManager.watched_fight() == null:
		return
	var now := MusicManager.mood_now(_mood, _time - _turned, struck)
	if now != _mood:
		_mood = now
		_turned = _time
		_events.append({"at": _time - _began, "mood": now, "balance": MusicManager.fight_balance()})


func _blow(unit: Unit, big: bool, says: String, fell: bool = false) -> void:
	_events.append({"at": _time - _began, "blow": "wound" if unit in _party else "strike", "big": big, "fell": fell, "says": says})


func _spawn(definition: UnitDefinition, at: Vector3) -> Unit:
	var unit: Unit = definition.unit_scene.instantiate()
	unit.definition = definition
	WorldManager.spawn_parent().add_child(unit)
	unit.global_position = at
	return unit


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
