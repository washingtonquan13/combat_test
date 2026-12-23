extends Node
## Autoload singleton. Register as "MusicManager" under
## Project > Project Settings > AutoLoad, AFTER Music and WorldManager.
##
## Decides WHAT plays and WHEN; the sfzplayer director (the `Music`
## autoload) and music/transitions.json decide HOW. This file never fades,
## times or loads anything itself: it turns where the game has settled (the
## world on screen, a fight in it, a negotiation) into Music.go_to() calls,
## and the table says whether that lands on the next bar, the next section,
## or through the outgoing piece's ending.
##
## An area's music is named per area and moment — "<area id>.<moment>" — and
## derived, never stored: an AreaDefinition does not say what it plays,
## the table does, under a name built from the area's own id. So a new
## area gets its music by adding three entries to the table and nothing
## else. An area the table does not know stays on whatever is already
## playing, with a warning; AreaValidator reports the gap ahead of time.
##
## The story can play something else in an area's place: a cue in
## music/cues.json names a piece for an area and moment while some flags hold
## (see MusicCues) - the valley's fights while the goblins raid it. A fight
## keeps the piece it started with to its end, however the story moves on
## during it. A cutscene on screen plays its own (CinematicStage.music) over
## all of it.
##
## The game rules that survived from the WAV-stem system, unchanged:
## combat music only for a fight in the world on SCREEN, the fight's music
## comes back after a negotiation, and the title screen has its own piece
## (see main_menu.gd).
##
## What is held in memory ahead of time is decided here too. Preloading
## stops at compiled scores (no samples): a whole ensemble held in the
## background for a fight that may never come doubled the music's memory.
## The one exception is a fight that is plausibly about to start - a hostile
## within its own sight range of the party, in the world on screen. Then the
## area's combat ensemble is loaded, so the fight's music still starts on the
## next bar, and let go again once no hostile has been in range for
## RELEASE_AFTER. Detection itself gives no warning: becoming AWARE of a
## hostile starts the fight in the same scan.

## Every piece of music asked of the director, in order, before it is
## checked against the table. What the game wanted, whatever the director
## then does with it.
signal requested(music: String)

const EXPLORATION: StringName = &"exploration"
const COMBAT: StringName = &"combat"
const NEGOTIATION: StringName = &"negotiation"
const MAIN_MENU: String = "main_menu"

## Seconds between a transition landing and the next likely music starting
## to load. An ensemble load is every layer parsing at once, and landing is
## when the area or the fight it scores is starting too: the two together are
## a hitch on a small machine that either alone is not.
const PRELOAD_DELAY := 3.0

## Names already reported missing. An area without music asks again on
## every world load and fight, and the first warning says all there is.
var _reported_missing: Dictionary[String, bool] = {}

## How often the party's surroundings are checked for a likely fight. Slower
## than DetectionManager's sweep on purpose: a load takes longer than this.
const THREAT_POLL := 0.5
## Seconds with no hostile in range before a held combat ensemble is let go.
## Long enough that walking along the edge of a camp does not load and
## unload it over and over.
const RELEASE_AFTER := 10.0
## Once held, the range that keeps it held: a little past the range that
## loaded it, for the same reason.
const RELEASE_REACH := 1.25

## Exploration music's intensity follows the same question, graded: how near
## the nearest hostile is. 1 within APPROACH_REACH of its sight range - a
## camp up ahead; 2 inside its sight range, where it could spot you. It
## rises on the next bar; it falls one level at a time, and only after
## CALM_AFTER with nothing as tense, so stepping in and out of a guard's
## range does not pump the music.
const APPROACH_REACH := 2.0
const CALM_AFTER := 8.0

## A fight whose music has moods (`moods` in the transitions table) opens on
## the even one and follows fight_balance() through them, note by note: see
## MOODS. A mood is entered at its line and left MOOD_SLACK nearer to even, so
## a fight hanging on a line does not flicker. A blow that darkens it does so
## the moment it lands. Good news waits its turn: a blow brightens the music
## no sooner than BRIGHTER_DWELL after it last turned, and it is looked at
## again when that is up. Anything slower than a blow (healing, a foe walking
## in) waits MOOD_DWELL.
const EVEN := "even"
## From lost to won, and the balance each two of them meet at.
const MOODS: Array[String] = ["losing", "sinking", EVEN, "rising", "winning"]
const MOOD_LINES: Array[float] = [-0.35, -0.12, 0.12, 0.35]
const MOOD_SLACK := 0.06
const MOOD_DWELL := 3.0
const BRIGHTER_DWELL := 8.0
## How far the party's own trouble pulls the balance down, over what its lost
## HP already does: this much if all of them were down. Without it dead foes
## outweighed a party being killed. One at IN_TROUBLE of full HP or less counts
## half of one down, and the leader counts for two.
const TROUBLE_PULL := 0.55
const IN_TROUBLE := 1.0 / 3.0
## The least time between two big blows the music marks as big; one sooner is
## marked as a small one. One of the party going down or dying is always big,
## unless the blow that did it has only just been marked (FALL_GAP).
const HIT_GAP := 6.0
const FALL_GAP := 1.5
## A small blow is marked when it takes at least this share of full HP, and
## not within this many seconds of the last mark.
const LIGHT_BLOW := 0.1
const LIGHT_GAP := 1.5

var _poll_elapsed := 0.0
## When a hostile was last in range, in ticks_msec.
var _threat_seen_msec := 0
## When the music's current intensity was last called for, in ticks_msec.
var _level_seen_msec := 0


## Between SaveManager.load_started and load_finished: the game is passing
## through states nobody saved, and none of them is asked for.
var _loading := false

## The music of a scene that finished asking for it to carry on (see
## CinematicStage.music_carries_on), until the game next asks for anything.
var _carried := ""

var _cues: MusicCues
## Every flag a cue reads: only a change to one of those is a reason to look
## again (AreaState writes flags all the time).
var _cue_flags: Dictionary[String, bool] = {}
## The piece each fight started with, by the Encounter's instance id.
var _fight_music: Dictionary[int, String] = {}
## Everyone who has stood in the watched fight, by instance id: {unit, full
## HP, whether it is a foe}. The dead leave the turn order and still count.
var _roster: Dictionary[int, Dictionary] = {}
var _roster_fight := 0
## Game time in seconds, and when on it the fight's music last turned, last
## marked a big blow, and last marked any.
var _clock := 0.0
var _turned_at := -BRIGHTER_DWELL
var _marked_at := -HIT_GAP
var _struck_at := -HIT_GAP


func _ready() -> void:
	CombatManager.combat_started.connect(_on_combat_started)
	CombatManager.combat_ended.connect(_reconcile.unbind(1))
	CombatManager.unit_joined_combat.connect(_enrol_watched.unbind(1))
	Conversations.began.connect(_reconcile.unbind(1))
	Conversations.ended.connect(_reconcile.unbind(1))
	# Every change of the world on screen emits this: a door walked through,
	# a world that stayed loaded re-entered, a switch to a group standing
	# somewhere else. world_loaded comes after it for a new world and says
	# nothing more about where the player is.
	WorldManager.world_focused.connect(_reconcile.unbind(1))
	CinematicDirector.scene_started.connect(_on_scene_started)
	CinematicDirector.scene_finished.connect(_on_scene_finished)
	SaveManager.load_started.connect(_on_load_started.unbind(1))
	SaveManager.load_finished.connect(_on_load_finished.unbind(3))
	_cues = MusicCues.load_from()
	_cue_flags = _cues.flags_read()
	FlagManager.flag_changed.connect(_on_flag_changed)
	Music.preload_hold = SfzMusicDirector.Hold.SCORES
	# The game's target for resident sample audio, so the director's meter
	# warns when a load goes past it (its own default is 768 MB).
	Music.memory_budget = 256 << 20
	# The title's music is not preloaded here: its ensemble is hundreds of MB
	# held from boot, alongside everything else the game is loading, for a
	# screen that asks for it seconds later anyway. It loads when asked.


## On the physics tick, like DetectionManager's sweep: unit positions are
## settled there, and the two read the same state.
func _physics_process(delta: float) -> void:
	_clock += delta
	_poll_elapsed += delta
	if _poll_elapsed < THREAT_POLL:
		return
	_poll_elapsed = 0.0
	_hold_combat_if_near()
	_follow_threat()
	_follow_fight()


## Moves the exploration music's intensity to threat_level() (see
## APPROACH_REACH). The director's own intensity is the level in force, so a
## restored save starts from what it saved.
func _follow_threat() -> void:
	if _loading or wanted_moment() != EXPLORATION or WorldManager.current_area() == null \
			or _scene_music() != "":
		return
	var level := threat_level()
	var now := Time.get_ticks_msec()
	var current: int = Music.intensity
	if level >= current:
		_level_seen_msec = now
		if level > current:
			Music.set_intensity(level)
	elif now - _level_seen_msec > CALM_AFTER * 1000.0:
		_level_seen_msec = now
		Music.set_intensity(current - 1)


## How tense the world on screen is for the party: 2, 1 or 0 (see
## APPROACH_REACH).
func threat_level() -> int:
	var nearest := INF
	for pair in _hostile_pairs():
		var other: Unit = pair[0]
		nearest = minf(nearest, other.distance_to(pair[1]) / maxf(other.max_sight_range, 0.001))
	if nearest <= 1.0:
		return 2
	return 1 if nearest <= APPROACH_REACH else 0


## Turns the fight's music to how the fight is going, where it has moods.
## `struck`: a blow has just landed, and the music does not wait.
func _follow_fight(struck: bool = false) -> void:
	if not _loading and WorldManager.current_area() != null and wanted_moment() == COMBAT:
		_enrol_watched()
	if not _fight_music_is_on() or Music.mood() == "":
		return
	var mood := mood_now(Music.mood(), _clock - _turned_at, struck)
	if mood != Music.mood() and Music.set_mood(mood) >= 0.0:
		_turned_at = _clock


## The mood the watched fight should be in, coming from `mood`, which it has
## been in for `held` seconds.
func mood_now(mood: String, held: float, struck: bool) -> String:
	var next := mood_of(fight_balance(), mood)
	var brighter := MOODS.find(next) > MOODS.find(mood)
	if held < (BRIGHTER_DWELL if brighter else (0.0 if struck else MOOD_DWELL)):
		return mood
	return next


## Whether what is heard is the watched fight's own music.
func _fight_music_is_on() -> bool:
	var area := WorldManager.current_area()
	return not _loading and Music.table != null and area != null and _scene_music() == "" \
		and wanted_moment() == COMBAT and Music.area == music_for(area.id, COMBAT)


## The mood for a fight at `balance`, coming from `mood`.
static func mood_of(balance: float, mood: String) -> String:
	var was := maxi(MOODS.find(mood), 0) if mood != "" else MOODS.find(EVEN)
	var even := MOODS.find(EVEN)
	var now := 0
	for i in MOOD_LINES.size():
		# The line is nearer even for a mood already on its far side.
		var line := MOOD_LINES[i]
		if i < even and was <= i:
			line += MOOD_SLACK
		elif i >= even and was > i:
			line -= MOOD_SLACK
		if balance > line or (i >= even and is_equal_approx(balance, line)):
			now = i + 1
	return MOODS[now]


## How the watched fight stands, from -1 (lost) to 1 (won): the share of its
## HP the party's side has left, less the share the foes have. Someone down
## or dead has none, and so does a foe that left; a friend that left is not
## counted. The party's trouble comes off that: see TROUBLE_PULL.
func fight_balance() -> float:
	var fight := CombatManager.watched_fight()
	if fight == null:
		return 0.0
	var left := {true: 0.0, false: 0.0}
	var full := {true: 0.0, false: 0.0}
	var trouble := 0.0
	var party := 0.0
	for entry in _roster.values():
		var unit: Unit = entry["unit"] if is_instance_valid(entry["unit"]) else null
		var foe: bool = entry["foe"]
		var here := unit != null and not unit.has_died and fight.turn_order.has(unit)
		if not here and not foe and unit != null and not unit.has_died:
			continue
		full[foe] += entry["full"]
		var hp := 0.0
		if here and not unit.is_downed():
			hp = clampf(unit.get_pool(StatIds.HP), 0.0, entry["full"])
		left[foe] += hp
		if not foe:
			var counts: float = entry["counts"]
			party += counts
			if hp <= 0.0:
				trouble += counts
			elif hp <= entry["full"] * IN_TROUBLE:
				trouble += counts * 0.5
	if full[true] <= 0.0 or full[false] <= 0.0:
		return 0.0
	return maxf(left[false] / full[false] - left[true] / full[true] - TROUBLE_PULL * trouble / party, -1.0)


## Enters whoever is in the watched fight on the roster, and listens for the
## blows they take. Who leads is settled as they enter: a dead leader is
## replaced, and still counts as one.
func _enrol_watched() -> void:
	var fight := CombatManager.watched_fight()
	if fight == null:
		return
	if _roster_fight != fight.get_instance_id():
		_roster_fight = fight.get_instance_id()
		_roster.clear()
	for unit in fight.turn_order:
		if not is_instance_valid(unit) or _roster.has(unit.get_instance_id()):
			continue
		_roster[unit.get_instance_id()] = {"unit": unit,
			"full": maxf(unit.get_stat(StatIds.HP), 1.0),
			"foe": FactionRelations.is_hostile(unit.faction, Unit.PLAYER_FACTION),
			"counts": 2.0 if unit == PartyManager.leader else 1.0}
		if not unit.took_damage.is_connected(_on_took_damage):
			unit.took_damage.connect(_on_took_damage)
			unit.healed.connect(_on_healed)
			unit.downed_changed.connect(_on_downed_changed)
			unit.died.connect(_on_died)


## A big blow is a critical, one for more than half of full HP, or one that
## kills. The mood goes first, so the blow is marked in the music it brings.
func _on_took_damage(unit: Unit, amount: int) -> void:
	_follow_fight(true)
	var full: float = maxf(unit.get_stat(StatIds.HP), 1.0)
	if unit.last_hit_critical or amount * 2 > full \
			or (unit.get_pool(StatIds.HP) <= 0 and not unit.uses_downed_rule()):
		_mark_blow(unit)
	elif amount >= full * LIGHT_BLOW:
		_mark_blow(unit, true)


func _on_healed(_unit: Unit, _amount: int) -> void:
	_follow_fight()


func _on_downed_changed(unit: Unit) -> void:
	_follow_fight(true)
	if unit.is_downed():
		_mark_blow(unit, false, FALL_GAP)


## Only one of the party's: a foe's death is the blow that killed it, and a
## summon running out is nobody's.
func _on_died(unit: Unit) -> void:
	_follow_fight(true)
	if unit.uses_downed_rule():
		_mark_blow(unit, false, FALL_GAP)


func _mark_blow(unit: Unit, light: bool = false, gap: float = HIT_GAP) -> void:
	var fight := CombatManager.watched_fight()
	if fight == null or not fight.turn_order.has(unit) \
			or not _roster.has(unit.get_instance_id()) or not _fight_music_is_on():
		return
	var kind := "strike" if _roster[unit.get_instance_id()]["foe"] else "wound"
	if not light and _clock - _marked_at >= gap and Music.hit(kind) >= 0.0:
		_marked_at = _clock
		_struck_at = _clock
	elif _clock - _struck_at >= LIGHT_GAP and Music.hit(kind, true) >= 0.0:
		_struck_at = _clock


## Holds the area's combat ensemble while a fight is plausibly about to
## start, and lets go of it once one is not (see the header). Only while
## exploring: in a fight or a negotiation, _go() owns what is preloaded.
func _hold_combat_if_near() -> void:
	if _loading or wanted_moment() != EXPLORATION or Music.is_busy() or _scene_music() != "":
		return
	var area: AreaDefinition = WorldManager.current_area()
	if area == null or not Music.table:
		return
	var combat := music_for(area.id, COMBAT)
	if not Music.table.has_area(combat):
		return
	var held: String = Music.preloaded()
	var now := Time.get_ticks_msec()
	if a_hostile_is_in_range(RELEASE_REACH if held != "" else 1.0):
		_threat_seen_msec = now
		if held != combat:
			Music.preload_area(combat, SfzMusicDirector.Hold.ENSEMBLE)
	elif held != "" and now - _threat_seen_msec > RELEASE_AFTER * 1000.0:
		Music.release_preload()


## Whether any living hostile in the world on screen is within its own sight
## range (times `reach`) of a party member there: the distance at which
## DetectionManager starts rolling, so the earliest a fight can begin.
func a_hostile_is_in_range(reach: float = 1.0) -> bool:
	for pair in _hostile_pairs():
		var other: Unit = pair[0]
		if other.distance_to(pair[1]) <= other.max_sight_range * reach:
			return true
	return false


## Every [hostile, party member] pair of living units in the same world, in
## the world on screen.
func _hostile_pairs() -> Array[Array]:
	var context: WorldContext = WorldManager.context()
	var party: Array[Unit] = []
	var others: Array[Unit] = []
	for unit in UnitQuery.living_units(get_tree()):
		if context != null and not context.contains(unit):
			continue
		if unit.is_player_controlled():
			party.append(unit)
		else:
			others.append(unit)
	var pairs: Array[Array] = []
	for other in others:
		for member in party:
			if other.get_world_3d() == member.get_world_3d() and other.is_hostile_to(member):
				pairs.append([other, member])
	return pairs


## The director's name for an area's music at a moment. The one place the
## naming convention lives; AreaValidator asks it too.
static func music_area(area_id: StringName, moment: StringName) -> String:
	return "%s.%s" % [area_id, moment]


## The title screen calls this when it shows. The music itself comes from
## _reconcile(), which knows to wait out a load.
func play_main_menu() -> void:
	_reconcile()


## A restore builds and focuses every area the party stands in, one after
## another, the saved one last. Answered step by step, each of those areas'
## music was asked for in turn - and the director never takes back a
## transition it has begun, so each one played before the next. None of them
## is where the player is until the load says so.
func _on_load_started() -> void:
	_loading = true


## Successful or not, the load is over and the game is wherever it left it.
func _on_load_finished() -> void:
	_loading = false
	_reconcile()


## Only a fight in the world on SCREEN cannot wait for a phrase to end. Fights
## run in worlds the player is not looking at (see WorldManager residency),
## and wanted_moment() already leaves those out.
func _on_combat_started(turn_order: Array[Unit]) -> void:
	_enrol_watched()
	_reconcile(_is_on_screen(turn_order))


## A cue's flag moved: the story is somewhere else, and so may the music be.
func _on_flag_changed(flag_name: String) -> void:
	if _cue_flags.has(flag_name):
		_reconcile()


## A scene scored to music asks for it, and holds its first frame until that
## music's downbeat has sounded: the score and the timeline start together
## however long the ensemble took to load. A scene with no music changes
## nothing.
func _on_scene_started(stage: PackedScene) -> void:
	var music: String = CinematicStage.authored(stage, &"music", "")
	if music == "":
		return
	_reconcile()
	if Music.table and Music.table.has_area(music):
		CinematicDirector.hold_start(func() -> bool:
			return Music.area == music and Music.is_playing() and Music.position() >= 0.0)


## Its music hands back to wherever the game is - unless the scene finished
## and its music carries on into whatever the game asks for next.
func _on_scene_finished(stage: PackedScene, completed: bool) -> void:
	var music: String = CinematicStage.authored(stage, &"music", "")
	if music == "":
		return
	if completed and CinematicStage.authored(stage, &"music_carries_on", false):
		_carried = music
		return
	_reconcile()


## True when any of these units is in the world being looked at. No world
## loaded means nowhere else to be, so everything counts.
func _is_on_screen(units: Array[Unit]) -> bool:
	var context: WorldContext = WorldManager.context()
	if context == null:
		return true
	for unit in units:
		if is_instance_valid(unit) and context.contains(unit):
			return true
	return false


## The music the game wants, derived from where it is, never from which signal
## arrived: so the order signals arrive in cannot matter (a negotiation that
## ends a fight reports the fight's end first), and the same state asked twice
## is the same music, which the director leaves playing.
func _reconcile(urgent: bool = false) -> void:
	if _loading:
		return
	# Whatever is asked for now is what carried music was waiting for.
	_carried = ""
	var area: AreaDefinition = WorldManager.current_area()
	if area == null:
		# No world: the front end. The title has music of its own;
		# character creation keeps whatever was playing.
		if GameMode.current_mode() == GameMode.Mode.MAIN_MENU:
			_go(MAIN_MENU)
		return
	var scored := _scene_music()
	if scored != "":
		# A scene mostly ends in a fight where it is staged.
		_go(scored, urgent, music_for(area.id, COMBAT))
		return
	var moment := wanted_moment()
	_go(music_for(area.id, moment), urgent, _next_likely(area.id, moment))


## What plays in this area at this moment: what a cue says, while the story
## is where one holds, or else the area's own music (music_area()). A fight on
## screen answers COMBAT with the piece it started with, so a fight scored to
## the raid stays scored to it when the raid is broken partway through it;
## a fight restored from a save starts with whatever holds then.
func music_for(area_id: StringName, moment: StringName) -> String:
	var fight: Encounter = CombatManager.watched_fight() if moment == COMBAT else null
	if fight != null and _fight_music.has(fight.get_instance_id()):
		return _fight_music[fight.get_instance_id()]
	var music: String = _cues.music_for(area_id, moment, FlagManager.has_flag) if _cues else ""
	if music == "":
		music = music_area(area_id, moment)
	if fight != null:
		_forget_finished_fights()
		_fight_music[fight.get_instance_id()] = music
	return music


func _forget_finished_fights() -> void:
	for id in _fight_music.keys():
		var encounter := instance_from_id(id) as Encounter
		if encounter == null or not encounter.is_running:
			_fight_music.erase(id)


## The moment the game is in, from live state alone. Only a negotiation has
## music of its own; an ordinary dialogue leaves whatever the moment is. A
## split party can be in two fights at once, and only one in the world on
## screen is scored.
func wanted_moment() -> StringName:
	var c: Conversation = Conversations.current
	if c != null and c.presentation == &"negotiation":
		return NEGOTIATION
	if CombatManager.a_watched_fight_is_running():
		return COMBAT
	return EXPLORATION


## The music of a scene on screen, of one this arrival is about to play, or
## of one carried on past its end. While there is one it is what plays, and
## the area's music for the moment waits. Asking for an arriving scene's
## music before the scene starts is the point: the director never takes back
## a transition it has begun, so the area's own piece, asked for first, would
## play before the scene's could.
func _scene_music() -> String:
	if CinematicDirector.is_active():
		return CinematicStage.authored(CinematicDirector.current_scene(), &"music", "")
	if _carried != "":
		return _carried
	var world := WorldManager.current_world() as GameArea
	if world != null:
		return CinematicStage.authored(world.arrival_scene(), &"music", "")
	return ""


## What the game may ask for next from here, loaded in the background so it
## starts on the next bar instead of after an ensemble load: a fight can
## break out anywhere, and a negotiation only happens inside one.
func _next_likely(area_id: StringName, moment: StringName) -> String:
	match moment:
		EXPLORATION:
			return music_for(area_id, COMBAT)
		COMBAT:
			return music_for(area_id, NEGOTIATION)
		NEGOTIATION:
			# Loading the negotiation's ensemble unloaded the fight's, and a
			# negotiation mostly ends back in the fight.
			return music_for(area_id, COMBAT)
	return ""


## go_to() queues behind a transition under way and only the latest request
## waits, so this is fire-and-forget. The preload follows the transition
## rather than racing it: the director refuses to preload mid-transition. It
## also waits PRELOAD_DELAY, and does not happen at all if the music has
## moved on meanwhile - the preload is for what may follow this music.
func _go(music: String, urgent: bool = false, preload_next: String = "") -> void:
	requested.emit(music)
	if not Music.table or not Music.table.has_area(music):
		if not _reported_missing.has(music):
			_reported_missing[music] = true
			push_warning("MusicManager: no music called '%s' in the transitions table" % music)
		return
	# Intensity belongs to the piece it was raised in: a fight's music starts
	# at its own 0, and so does the exploration music the fight ends back in.
	# The same piece asked for again keeps it, and the one being left goes out
	# as it was: a fight just won still sounds won.
	if Music.area != music:
		Music.set_intensity(0, "next")
	if not await Music.go_to(music, urgent):
		return
	if preload_next == "" or not Music.table.has_area(preload_next):
		return
	await get_tree().create_timer(PRELOAD_DELAY).timeout
	if Music.area == music and not Music.is_busy():
		Music.preload_area(preload_next)
