extends AiTestCase
## The whole way from a fight to its music: a fight in an area whose combat
## music has moods opens even, marks blows by their size, turns with the very
## blow that decides it, and hands back when the fight ends.
##
## The bare fixture world under the quarry's name: the music asks for nothing
## else of an area.

const FIGHT := "goblin_quarry.combat"

var _area: AreaDefinition
var _own_id: StringName


func wants_world() -> bool:
	return true


func run() -> void:
	_area = WorldManager.current_area()
	_own_id = _area.id
	_area.id = &"goblin_quarry"
	await _follow_a_fight()
	_area.id = _own_id
	await Music.silence(0.0)


func _follow_a_fight() -> void:
	var player: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var foes: Array[Unit] = []
	for x in 3:
		foes.append(spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3(x * 2.0, 0.0, 6.0)))
	var fight: Encounter = CombatManager.start_combat([player, foes[0], foes[1], foes[2]] as Array[Unit])
	await _until(func() -> bool: return Music.area == FIGHT and not Music.is_busy())
	check("the fight opens even", Music.area == FIGHT and Music.mood() == "even", Music.area)
	if Music.area != FIGHT:
		return
	await _until(func() -> bool: return Music._beside.values()[0]["players"].size() == Music.HITS_READY)
	# The foes fight back in their own time: each blow here is looked at in the
	# frame it lands in.
	Music._hit_spans.clear()
	Music._accent = {}
	foes[1].take_damage(1)
	MusicManager._sound_blows()
	check("a scratch is not marked", Music._hit_spans.is_empty())
	foes[1].take_damage(5)
	MusicManager._sound_blows()
	check("a fair blow is, as a small one", Music._hit_spans.size() == 1
		and Music._accent.is_empty())
	Music._hit_spans.clear()
	_spawned.erase(foes[0])
	foes[0].take_damage(999)
	MusicManager._sound_blows()
	check("a killing blow is marked big", not Music._accent.is_empty())
	check("and turns the music with it", Music.mood() == "rising" or Music.mood() == "winning",
		"%s %.2f" % [Music.mood(), MusicManager.fight_balance()])

	player.set_pool(StatIds.HP, 3)
	player.take_damage(1)
	check("the party nearly gone is losing, that same moment", Music.mood() == "losing",
		"%s %.2f" % [Music.mood(), MusicManager.fight_balance()])
	MusicManager._reconcile()
	await get_tree().create_timer(0.3).timeout
	check("asking again leaves it there", Music.mood() == "losing", Music.mood())

	CombatManager.end_combat(&"player", fight)
	# Foes left standing here would start another.
	free_spawned()
	check("and goes out as it was", Music.mood() == "losing", Music.mood())
	await _until(func() -> bool: return Music.area == "goblin_quarry.exploration" and not Music.is_busy())
	check("the end of the fight hands back to exploration",
		Music.area == "goblin_quarry.exploration", Music.area)


func _until(done: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while not done.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
