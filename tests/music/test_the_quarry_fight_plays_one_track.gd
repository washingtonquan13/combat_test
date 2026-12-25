extends AiTestCase
## The quarry's fights play one fixed loop, `quarry-losing`: it starts with the
## fight, does not turn with it, marks no blows, loops, and hands back at the end.
##
## The bare fixture world under the quarry's name: the music asks for nothing
## else of an area.

const FIGHT := "goblin_quarry.combat"


func wants_world() -> bool:
	return true


func run() -> void:
	var area := WorldManager.current_area()
	var own_id := area.id
	area.id = &"goblin_quarry"
	await _play_a_fight()
	area.id = own_id
	await Music.silence(0.0)


func _play_a_fight() -> void:
	var player: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var foes: Array[Unit] = []
	for x in 3:
		foes.append(spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3(x * 2.0, 0.0, 6.0)))
	var fight: Encounter = CombatManager.start_combat([player, foes[0], foes[1], foes[2]] as Array[Unit])
	await _until(func() -> bool: return Music.area == FIGHT and not Music.is_busy())
	check("the fight has its music", Music.area == FIGHT and Music.is_playing(), Music.area)
	if Music.area != FIGHT:
		return
	var score: SfzScore = Music.foreground().score
	check("it is the approved loop", score.title == "Quarry Fight, Losing", score.title)
	check("which loops, at about 44 seconds", absf(score.loop_length() - 43.64) < 0.1, str(score.loop_length()))
	_spawned.erase(foes[0])
	foes[0].take_damage(999)
	player.set_pool(StatIds.HP, 3)
	player.take_damage(1)
	MusicManager._sound_blows()
	await get_tree().create_timer(0.3).timeout
	check("blows leave it alone", Music.foreground().score == score
		and Music.intensity == 0 and Music.mood() == "" and Music._hit_spans.is_empty())
	CombatManager.end_combat(&"player", fight)
	# Foes left standing here would start another.
	free_spawned()
	await _until(func() -> bool: return Music.area == "goblin_quarry.exploration" and not Music.is_busy())
	check("the end of the fight hands back to exploration",
		Music.area == "goblin_quarry.exploration", Music.area)


func _until(done: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while not done.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
