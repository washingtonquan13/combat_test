extends AiTestCase
## The whole way from a fight to its music: a fight in an area whose combat
## music has moods opens on the even piece, marks a killing blow, turns when
## the party is nearly gone, and hands back when the fight ends.
##
## The bare fixture world under the quarry's name: the music asks for nothing
## else of an area.

const EVEN := "goblin_quarry.combat"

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
	await _until(func() -> bool: return Music.area == EVEN and not Music.is_busy())
	check("the fight opens on the even piece", Music.area == EVEN, Music.area)
	if Music.area != EVEN:
		return
	foes[1].take_damage(1)
	check("a scratch is not marked", Music._hit_spans.is_empty())
	_spawned.erase(foes[0])
	foes[0].take_damage(999)
	check("a killing blow is", Music._hit_spans.size() == 1)
	# The foes are fighting too: whatever they have just landed is let ring out.
	await _until(func() -> bool: return Music._hit_spans.all(func(s: Vector2) -> bool:
		return s.y < Music.conductor().now()) and Music._beside.size() == 3)
	MusicManager._marked_at = -100.0
	player.take_damage(1, true)
	check("so is a critical one taken", MusicManager._marked_at >= 0.0)

	player.set_pool(StatIds.HP, 2)
	await get_tree().create_timer(1.2).timeout
	check("no turn right after the start", Music.area == EVEN, Music.area)
	MusicManager._turned_at -= MusicManager.MOOD_DWELL
	await _until(func() -> bool: return Music.area != EVEN)
	check("the party nearly gone turns it to losing", Music.area == EVEN + ".losing", Music.area)
	# Past the handover, when another turn would be taken again.
	await _until(func() -> bool: return Music.conductor().now() > Music._turn_at \
		and Music._beside.size() == 3)
	MusicManager._reconcile()
	await get_tree().create_timer(0.3).timeout
	check("asking again leaves it there", Music.area == EVEN + ".losing", Music.area)

	CombatManager.end_combat(&"player", fight)
	await _until(func() -> bool: return Music.area == "goblin_quarry.exploration" and not Music.is_busy())
	check("the end of the fight hands back to exploration",
		Music.area == "goblin_quarry.exploration", Music.area)
	free_spawned()


func _until(done: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while not done.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
