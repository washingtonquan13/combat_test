extends AiTestCase
## A fight's music that turns with the fight (transitions.json `moods` and
## `hits`, played by SfzMusicDirector): the quarry's one piece goes from any
## mood to any other on the next beat, and a hit is heard as soon, in the
## chord sounding there.

const FIGHT := "goblin_quarry.combat"
const EPS := 0.005


func run() -> void:
	_every_hit_the_map_names_is_written()
	_a_landing_waits_for_room()
	_moods_hold_on_past_where_they_began()
	_the_balance_counts_the_fallen()
	_the_partys_trouble_comes_first()
	await _the_piece_turns_on_the_next_beat()


func _every_hit_the_map_names_is_written() -> void:
	var map: Dictionary = Music.table.hits(FIGHT)
	var written: Dictionary = _score(map["score"]).sections
	var score := _score("quarry-fight")
	var missing: Array[String] = []
	var levels: Dictionary = map["pieces"]["quarry-fight"]
	for mood: Dictionary in Music.table.moods(FIGHT).values():
		for level: int in [mood["level"], mood["into"]]:
			if not levels.has(str(level)):
				missing.append("level %d" % level)
	for level: String in levels:
		var entry: Dictionary = levels[level]
		for section: String in score.order:
			if section == "end":
				continue
			var chords: Array = entry["chords"].get(section, [])
			if chords.size() * int(map["cell"]) != score.sections[section].bars * score.beats_per_bar:
				missing.append("%s/%s chords" % [level, section])
			var names: Array = map["first"].values() + map["light"].values()
			for slots: Dictionary in entry["hits"].values():
				names.append_array(slots.values())
			for name: String in names:
				for chord: String in chords:
					if not written.has("%s_%s" % [name, chord]):
						missing.append("%s_%s" % [name, chord])
	check("every hit the map can ask for is written", missing.is_empty(), str(missing))


## The loop's second pass reads as the first.
func _a_landing_waits_for_room() -> void:
	var score := _score("quarry-fight")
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
	for ask: Array in [[0.0, "even", "even"], [-0.1, "even", "even"], [-0.2, "even", "sinking"],
			[-0.08, "sinking", "sinking"], [-0.03, "sinking", "even"], [-0.33, "sinking", "sinking"],
			[-0.45, "even", "losing"], [-0.31, "losing", "losing"], [-0.2, "losing", "sinking"],
			[0.1, "even", "even"], [0.2, "even", "rising"], [0.08, "rising", "rising"],
			[0.45, "losing", "winning"], [0.31, "winning", "winning"], [0.0, "winning", "even"]]:
		var got := MusicManager.mood_of(ask[0], ask[1])
		check("from %s at %.2f is %s" % [ask[1], ask[0], ask[2]], got == ask[2], got)


func _the_balance_counts_the_fallen() -> void:
	var player: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var first: Unit = spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3(0.0, 0.0, 3.0))
	var second: Unit = spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3(2.0, 0.0, 3.0))
	var fight: Encounter = CombatManager.start_combat([player, first, second] as Array[Unit])
	check("a fresh fight is level", absf(MusicManager.fight_balance()) < 0.01,
		str(MusicManager.fight_balance()))
	player.set_pool(StatIds.HP, 5)
	check("a party at a quarter of its HP is losing",
		MusicManager.mood_of(MusicManager.fight_balance(), "even") == "losing",
		str(MusicManager.fight_balance()))
	player.set_pool(StatIds.HP, 20)
	first.take_damage(999)
	check("a foe killed counts for the party",
		absf(MusicManager.fight_balance() - 0.5) < 0.01, str(MusicManager.fight_balance()))
	CombatManager.end_combat(&"player", fight)
	free_spawned()


## Dead foes do not drown out a party being killed, bad news is heard at once,
## and good news waits.
func _the_partys_trouble_comes_first() -> void:
	var party: Array[Unit] = [spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO),
		spawn_unit(&"player", 10, 12, 20, [melee()], Vector3(2.0, 0.0, 0.0)),
		spawn_unit(&"player", 10, 12, 20, [melee()], Vector3(4.0, 0.0, 0.0))]
	var foes: Array[Unit] = [spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3(0.0, 0.0, 6.0)),
		spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3(2.0, 0.0, 6.0))]
	var fight: Encounter = CombatManager.start_combat(party + foes)
	MusicManager._enrol_watched()
	foes[0].set_pool(StatIds.HP, 0)
	check("half the foes gone is winning",
		MusicManager.mood_of(MusicManager.fight_balance(), "even") == "winning", str(MusicManager.fight_balance()))
	party[0].set_pool(StatIds.HP, 0)
	party[1].set_pool(StatIds.HP, 5)
	check("two of the three nearly gone is losing all the same",
		MusicManager.mood_of(MusicManager.fight_balance(), "winning") == "losing", str(MusicManager.fight_balance()))
	CombatManager.end_combat(&"player", fight)
	free_spawned()


func _the_piece_turns_on_the_next_beat() -> void:
	var ok: bool = await Music.go_to(FIGHT)
	check("the fight's music starts, even", ok and Music.is_playing() and Music.mood() == "even")
	if not ok:
		return
	var clock := Music.conductor()
	var player := Music.foreground()
	await _until(func() -> bool: return Music._beside.values()[0]["players"].size() == Music.HITS_READY)
	var soon := clock.lead() + 0.35
	var bar := 6.0 * 60.0 / 396.0
	for mood: String in ["losing", "winning", "even", "sinking", "losing", "rising"]:
		var before := player.intensity_at(clock.now() - player.origin())
		var wait := Music.set_mood(mood)
		check("%s is heard at once" % mood, wait > 0.0 and wait < soon, "%.2f s" % wait)
		var at := clock.now() + wait - player.origin()
		check("on a beat", SfzMusicDirector._spot(player.score, at)["wait"] < EPS)
		check("and not before", player.intensity_at(at - 0.1) == before)
		var level: int = Music.table.mood(FIGHT, mood)["level"]
		check("its melody in by the next bar", player.intensity_at(at + bar) == level
			and Music.mood() == mood, "%d" % player.intensity_at(at + bar))
		await get_tree().create_timer(1.3).timeout
	check("asking for the same again does nothing", Music.set_mood("rising") == 0.0)
	check("no such mood", Music.set_mood("bored") < 0.0)
	Music.set_mood("losing")
	Music.set_mood("winning", "chord")
	check("a mood can wait for the harmony to change", Music.mood() == "winning")
	await _until(func() -> bool: return Music._mood_wanted == "")
	var lands: float = player._levels[-1][0]
	check("and comes in with it", Music._mood_wanted == "" and int(SfzMusicDirector._spot(player.score, lands + 0.01)["beat"]) % 12 in [0, 1]
		and SfzMusicDirector._spot(player.score, lands)["wait"] < EPS, str(SfzMusicDirector._spot(player.score, lands)))
	check("nothing is too small to weigh", Music.hit("strike", 0.05) < 0.0)

	var wait: float = Music.hit("strike")
	check("a strike is heard at once", wait > 0.0 and wait < soon, "%.2f s" % wait)
	var accent: Dictionary = Music._accent.duplicate()
	Music.hit("wound", 0.75)
	check("and a second makes it bigger, rather than landing on top of it", Music._accent["span"] == accent["span"]
		and Music._accent["weight"] > accent["weight"] and accent["player"].intensity == 2)
	await get_tree().create_timer(2.6).timeout
	wait = Music.hit("wound", 0.2)
	check("so is a small blow", wait > 0.0 and wait < soon, "%.2f s" % wait)
	# A note or two can wait on the disk; none may be asked for too late.
	check("nothing was refused or asked for late", clock._clamped.is_empty()
		and not clock._warned.has("!dropped"), str(clock._clamped))
	check("the fight can be left", await Music.go_to("goblin_quarry.negotiation"))
	check("its hits went with it", Music._ringing.is_empty() and Music._beside.is_empty())
	await Music.silence(0.0)


func _until(done: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 40000
	while not done.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _score(id: String) -> SfzScore:
	return SfzScoreParser.parse_file(SfzSettings.score_path(id))
