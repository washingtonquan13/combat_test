extends AiTestCase
## A fight's music that turns with the fight (transitions.json `turns` and
## `hits`, played by SfzMusicDirector): the quarry's three pieces hand over on
## one loaded ensemble, on a section, and a hit lands only where the piece
## has room for it, in the chord sounding there.

const EVEN := "goblin_quarry.combat"
const LOSING := EVEN + ".losing"
const WINNING := EVEN + ".winning"
const EPS := 0.005


func run() -> void:
	_every_hit_the_map_names_is_written()
	_a_landing_waits_for_room()
	_moods_hold_on_past_where_they_began()
	_the_balance_counts_the_fallen()
	await _the_pieces_turn_on_one_ensemble()


func _every_hit_the_map_names_is_written() -> void:
	var map: Dictionary = Music.table.hits(EVEN)
	var written: Dictionary = _score(map["score"]).sections
	var missing: Array[String] = []
	for piece: String in map["pieces"]:
		var score := _score(piece)
		var entry: Dictionary = map["pieces"][piece]
		for section: String in entry["chords"]:
			var beats: int = score.sections[section].bars * score.beats_per_bar
			if beats != entry["chords"][section].size() * int(map["cell"]):
				missing.append("%s/%s chords" % [piece, section])
			for kind: String in entry["hits"]:
				for slot: String in entry["hits"][kind]:
					for chord: String in entry["chords"][section]:
						var name := "%s_%s" % [entry["hits"][kind][slot], chord]
						if not written.has(name):
							missing.append(name)
	check("every hit the map can ask for is written", missing.is_empty(), str(missing))


## The loop's second pass reads as the first.
func _a_landing_waits_for_room() -> void:
	var score := _score("quarry-even")
	var beat := 60.0 / 396.0
	var at := SfzMusicDirector._section_at(score, "tune") + 14.5 * beat
	for pass_offset: float in [0.0, score.loop_length()]:
		var spot := SfzMusicDirector._spot(score, at + pass_offset)
		check("halfway through a beat waits half of one", spot["section"] == "tune"
			and spot["beat"] == 14 and absf(spot["wait"] - beat * 0.5) < EPS, str(spot))
	var edge := SfzMusicDirector._spot(score, score.loop_end())
	check("the loop's end is its start again",
		edge["section"] == "tune" and edge["beat"] == 0, str(edge))


func _moods_hold_on_past_where_they_began() -> void:
	check("level is even", MusicManager.mood_of(0.0, "") == "")
	check("a little behind stays even", MusicManager.mood_of(-0.2, "") == "")
	check("well behind is losing", MusicManager.mood_of(-0.4, "") == "losing")
	check("and stays losing a little behind", MusicManager.mood_of(-0.2, "losing") == "losing")
	check("well ahead is winning", MusicManager.mood_of(0.4, "losing") == "winning")


func _the_balance_counts_the_fallen() -> void:
	var player: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var first: Unit = spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3(0.0, 0.0, 3.0))
	var second: Unit = spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3(2.0, 0.0, 3.0))
	var fight: Encounter = CombatManager.start_combat([player, first, second] as Array[Unit])
	check("a fresh fight is level", absf(MusicManager.fight_balance()) < 0.01,
		str(MusicManager.fight_balance()))
	player.set_pool(StatIds.HP, 5)
	check("a party at a quarter of its HP is losing",
		MusicManager.mood_of(MusicManager.fight_balance(), "") == "losing",
		str(MusicManager.fight_balance()))
	player.set_pool(StatIds.HP, 20)
	first.take_damage(999)
	check("a foe killed counts for the party",
		absf(MusicManager.fight_balance() - 0.5) < 0.01, str(MusicManager.fight_balance()))
	CombatManager.end_combat(&"player", fight)
	free_spawned()


func _the_pieces_turn_on_one_ensemble() -> void:
	var ok: bool = await Music.go_to(EVEN)
	check("the fight's music starts", ok and Music.is_playing())
	if not ok:
		return
	var clock := Music.conductor()
	var even := Music.foreground()
	var wait: float = Music.hit("strike")
	check("a strike lands within a bar and a half", wait > 0.0 and wait < 1.6, "%.2f s" % wait)
	var spot := SfzMusicDirector._spot(even.score, clock.now() + wait - even.origin())
	check("on the first or second beat of four",
		spot["wait"] < 0.02 and spot["beat"] % 12 in [0, 4], str(spot))
	check("and a second does not land on top of it", Music.hit("wound") < 0.0)

	check("the music turns", await Music.go_to(LOSING))
	var losing := Music.foreground()
	check("on the same ensemble", Music.conductor() == clock and Music.area == LOSING)
	spot = SfzMusicDirector._spot(even.score, losing.downbeat() - even.origin())
	check("at the end of a section", spot["wait"] < EPS and spot["beat"] == 0, str(spot))
	check("and enters at its sighs",
		absf(losing.started_from() - SfzMusicDirector._section_at(losing.score, "sigh")) < EPS)
	check("one turn at a time", not await Music.go_to(WINNING))
	await _until(func() -> bool: return clock.now() > losing.downbeat() + 3.0)
	check("the piece left has stopped", not is_instance_valid(even) or not even.is_playing())
	check("nothing was refused or late", clock._warned.is_empty(), str(clock._warned))

	check("and turns again", await Music.go_to(WINNING))
	check("and can be left mid-turn", await Music.go_to("goblin_quarry.negotiation"))
	check("the fight's players went with it", Music._ringing.is_empty() and Music._beside.is_empty())
	await Music.silence(0.0)


func _until(done: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 40000
	while not done.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _score(id: String) -> SfzScore:
	return SfzScoreParser.parse_file(SfzSettings.score_path(id))
