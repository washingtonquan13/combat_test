extends Node
## Autoload singleton. Register as "DetectionManager" under
## Project > Project Settings > AutoLoad, after CombatManager and
## FactionRelations (it calls both).
##
## Answers the question nothing in this project could answer before: does
## that NPC know you are there? Until now an NPC noticed exactly one thing
## — a single-target ability landing on it (see
## UnitCombat._maybe_trigger_combat) — so a party could walk through a camp
## untouched until it chose to swing first.
##
## Deliberately built ON TOP of the existing entry point rather than beside
## it. Reaching AWARE of a hostile calls the same
## CombatManager.start_combat_from_hostile_act() that being attacked does,
## so faction escalation and the aggro pull keep working unchanged and
## there is exactly one way a fight begins.
##
## SCANNING, not watching. A timed sweep (SCAN_INTERVAL) rather than a
## per-frame check or a pile of Area3D sensors: detection is a gameplay
## question that resolves on human timescales, the pair count is small,
## and a raycast per pair per frame would be real cost for no perceptible
## difference.
##
## Runs in every mode, skipping observers already in a fight; while one
## is running, _draw_in_latecomers first pulls in anyone standing in it,
## whichever side they are on.
##
## THE RULES (BG3's, in 3d6 roll-under). An observer can spot a party
## member only if it is within max_sight_range, inside the vision cone
## (no circle where facing stops mattering: BG3 has none), and has line
## of sight. Then, by how obscured the subject's feet are (obscurity_at):
##   not sneaking  spotted, unless HEAVY.
##   sneaking      HEAVY: unseen. CLEAR: spotted, however close.
##                 LIGHT: a Quick Contest of the sneaker's Stealth
##                 against the observer's Perception, once per 6 s round
##                 (see _wins_stealth_contest).
## Dark Vision lowers darkness and shadow one tier for that observer.
##
## WHO REACTS. A hostile that spots a party member starts a fight
## (_react_to). A non-hostile (a neutral, townsfolk) that spots one
## sneaking warns it off instead (_warn_off): a line over its head, and the
## sneaker stands up. Seen walking openly, a non-hostile does nothing.

## How often the sweep runs. Slow enough to be free, fast enough that
## walking into view resolves in well under a second.
const SCAN_INTERVAL: float = 0.2

## How far a fight carries: anyone hostile to a combatant within this
## joins it (_draw_in_latecomers), by way of the mouth for one in a pit
## (Space.hears). Ignores facing and line of sight — this
## is BG3's "shouting range," and it is why a brawl in the next room
## brings people running while one across the map does not.
const HEARING_RADIUS: float = 22.0

## Obstruction mask for the sight raycast: targeting's layer, read by the
## sight rules (SightTags, _sight_blockers), so a movable crate is looked
## past (BG3: stacked crates are cover, never a blind). The ray leaves the
## observer's own eye (CharacterModel.Anchor.EYE), not a fixed 1.5 m: a
## dragon looks over a wall a man can't.
const OBSTRUCTION_MASK: int = 1

## Seconds before the same non-hostile warns anyone off again.
const WARN_COOLDOWN: float = 15.0

## Emitted whenever a unit's awareness escalates, for UI and debugging.
signal awareness_changed(observer: Unit, subject: Unit, state: UnitAwareness.State)

var _elapsed: float = 0.0
## Set false by tests, which drive scan() directly rather than waiting on
## wall-clock time — a suite that sleeps is a suite nobody runs.
var enabled: bool = true


func _ready() -> void:
	CombatManager.combat_ended_in_world.connect(_on_combat_ended_in_world)
	RoundClock.round_passed.connect(_on_round_passed)


func _physics_process(delta: float) -> void:
	if not enabled:
		return
	_elapsed += delta
	if _elapsed < SCAN_INTERVAL:
		return
	_elapsed -= SCAN_INTERVAL
	scan()


## One full sweep. Public so tests (and any future "look again now"
## trigger, like a loud noise) can force one without waiting.
func scan() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	# Nobody notices anything while a cutscene plays: units walked into
	# view by the scene must not start a fight before it ends. The caller
	# starts that fight itself once play() returns.
	if CinematicDirector.is_active():
		return

	var units: Array[Unit] = UnitQuery.living_units(tree)
	if units.size() < 2:
		return

	if CombatManager.any_combat_running():
		_draw_in_latecomers(units)
		_check_hidden(units)

	for observer in units:
		# The player's own units don't roll to notice anything. Detection
		# exists to decide what the WORLD does about the player; a party
		# member spotting a goblin is the player's job to act on, and
		# making it mechanical would start fights the player didn't pick.
		#
		# That restraint is about STARTING a fight, though — see
		# _draw_in_latecomers for joining one, which applies to both sides.
		if observer.is_player_controlled():
			continue
		# Already fighting — its perception is that encounter's problem,
		# not this sweep's.
		if observer.in_combat():
			continue

		# Read once per observer: the eye rides a bone, and asking for it
		# per subject was most of a sweep's cost.
		var eye: Vector3 = observer.anchor(CharacterModel.Anchor.EYE)
		for subject in units:
			if subject == observer or not subject.is_player_controlled():
				continue
			# Same world only. The sweep itself is global (one manager for
			# however many worlds are loaded), but perception is not — an
			# NPC in one area has no business noticing someone in another,
			# and with two worlds authored around the same origin they can
			# be metres apart in raw coordinates.
			if subject.get_world_3d() != observer.get_world_3d():
				continue
			# A non-hostile catching a sneaker warns it off, even one it
			# already knows (seen walking): rolled here only, since a lost
			# contest is rolled afresh each call.
			if subject.is_sneaking() and not observer.is_hostile_to(subject) 					and not CombatManager.combat_running_in_world_of(observer):
				if _catches_sneaker(observer, subject, eye):
					break
				continue
			if _consider(observer, subject, eye):
				break


## Anyone standing in an ongoing fight who isn't yet part of it — either
## side — gets pulled in.
##
## Written as its own pass because the main loop above deliberately never
## treats a party member as an observer, and that exclusion was silently
## doing double duty: it correctly stops the party from starting fights on
## its own, but it also meant a player unit left out of a fight could
## stand in the middle of one indefinitely, unable to join. Walking a
## straggler over to the battle did nothing.
##
## Joining is not the same decision as attacking. Being in a brawl is a
## fact about where you are standing, not a choice about whom to fight, so
## it applies symmetrically and needs no roll — which is also why this
## sits outside the perception machinery rather than inside it.
func _draw_in_latecomers(units: Array[Unit]) -> void:
	for unit in units:
		if unit.in_combat():
			continue

		# Whichever fight it actually walked into — not "the" fight, since
		# there may be several running and joining the wrong one would drop
		# a unit into a battle happening somewhere else entirely.
		# ALL of them, not the focused world's: a unit standing in a world
		# nobody is watching still walks into its own fights.
		for encounter in CombatManager.all_encounters():
			if not is_instance_valid(encounter) or not encounter.is_running:
				continue
			var joined: bool = false
			for combatant in encounter.turn_order:
				if not is_instance_valid(combatant) or not combatant.is_alive():
					continue
				# Only somebody's enemy joins. A neutral bystander standing
				# in the middle of a fight it has no stake in stays one.
				# Same world FIRST, before any distance is measured. Every
				# area in this project is authored around the origin, so raw
				# distance says a unit two areas away is standing on top of
				# the fight — and it would be pulled into a battle in a world
				# it is not in, which then makes it impossible for a fight to
				# start where it actually is, since it already counts as
				# fighting.
				if not combatant.is_inside_tree() or not unit.is_inside_tree():
					continue
				if combatant.get_world_3d() != unit.get_world_3d():
					continue
				if not unit.is_hostile_to(combatant):
					continue
				if not Space.hears(unit, combatant, HEARING_RADIUS):
					continue
				SystemLog.print("%s joins the fight." % LogFormat.unit_name(unit))
				CombatManager.add_unit_to_combat(unit, null, encounter)
				joined = true
				break
			if joined:
				break


## Resolves one observer/subject pair, returning true if awareness
## escalated (so the caller can stop looking — one thing noticed is enough
## to act on this tick).
func _consider(observer: Unit, subject: Unit, eye: Vector3) -> bool:
	var awareness: UnitAwareness = observer.awareness()
	if awareness.is_aware_of(subject):
		# Already knows. Keep the breadcrumb current, but nothing new
		# happens — and specifically don't re-trigger combat.
		awareness.notice(subject)
		return false

	if not _spots(observer, subject, eye):
		return false

	if not awareness.notice(subject):
		return false

	awareness_changed.emit(observer, subject, awareness.state)

	_react_to(observer, subject)
	return true


## Does observer spot subject on this sweep? The rules are in the header.
##
## Only a sneaker in shadow is rolled for, and only once a round: the
## result is kept in the observer's UnitAwareness.hidden_from until
## RoundClock's next round_passed, so sweeping five times a second does
## not turn one contest into thirty.
## assume_sneaking: judge subject as if it sneaks (Hide rolls before the
## unit crouches).
func _spots(observer: Unit, subject: Unit, eye: Vector3, assume_sneaking: bool = false) -> bool:
	# A sleeper sees nothing (Unit.is_asleep).
	if observer.is_asleep():
		return false
	# No one sees an invisible unit (Unit.is_invisible): it goes unnoticed,
	# and Hide from it always holds.
	if subject.is_invisible():
		return false
	var distance: float = observer.distance_to(subject)
	if distance > observer.max_sight_range:
		return false

	if not _within_cone(observer, subject):
		return false

	if not LineOfSight.can_see_from(observer, eye, subject, OBSTRUCTION_MASK, _sight_blockers(observer)):
		return false

	var obscurity: UnitAwareness.Obscurity = obscurity_for(observer, subject)
	if obscurity == UnitAwareness.Obscurity.HEAVY:
		return false
	var sneaking: bool = assume_sneaking or subject.is_sneaking()
	if not sneaking or obscurity == UnitAwareness.Obscurity.CLEAR:
		return true

	var hidden_from: Dictionary = observer.awareness().hidden_from
	var key: int = subject.get_instance_id()
	if hidden_from.has(key):
		return false
	if _wins_stealth_contest(subject, observer):
		hidden_from[key] = true
		return false
	return true


## HIDE (BG3's Hide action, HideEffect; the status is HiddenBehavior's).
## Hidden only exists in a fight: out of one, Hide is sneaking's toggle.

static var _hidden_status: StatusEffect

## The one Hidden status every unit shares (StatusManager matches by
## instance).
static func hidden_status() -> StatusEffect:
	if _hidden_status == null:
		_hidden_status = load("res://data/statuses/hidden.tres")
	return _hidden_status


## Would anyone living and standing in subject's world, outside its own
## side (its faction: for a party member, everyone not in the party,
## neutrals too), spot it now, by _spots? fresh: forget the contests already won against subject first, so
## each of them is rolled again (a new Hide is a new roll).
func spotted_by_any(subject: Unit, fresh: bool = false) -> bool:
	var key: int = subject.get_instance_id()
	for observer in UnitQuery.living_units(get_tree()):
		if observer == subject or observer.is_downed() or observer.faction == subject.faction:
			continue
		if not observer.is_inside_tree() or observer.get_world_3d() != subject.get_world_3d():
			continue
		if fresh:
			observer.awareness().hidden_from.erase(key)
		if _spots(observer, subject, observer.anchor(CharacterModel.Anchor.EYE), true):
			return true
	return false


## Hidden comes off and the unit stands: it attacked, cast, or was spotted.
func reveal(unit: Unit) -> void:
	if not unit.has_status(hidden_status()):
		return
	unit.remove_status(hidden_status())
	unit.sneaking = false
	SystemLog.print("%s is revealed." % LogFormat.unit_name(unit))


## Each Hidden unit in a fight, checked again on every sweep: moving into
## clear light, or losing a new observer's
## contest, reveals it. Contests already won stay won for the fight
## (hidden_from is only cleared by out-of-fight rounds and the fight's end).
func _check_hidden(units: Array[Unit]) -> void:
	for unit in units:
		if unit.in_combat() and unit.is_hidden() and spotted_by_any(unit):
			reveal(unit)


## A GURPS Quick Contest (B348): the sneaker rolls Stealth, the observer
## Perception. True when the sneaker stays hidden.
func _wins_stealth_contest(sneaker: Unit, observer: Unit) -> bool:
	return sneaker_hides(SuccessRoll.roll_vs(_stealth_of(sneaker)),
			SuccessRoll.roll_vs(floori(observer.get_stat(StatIds.PER))))


## The Quick Contest's verdict on two SuccessRoll.roll_vs results. A
## critical failure on Stealth is always spotted, a critical success always
## hides, and a critical success on Perception always spots. Otherwise, if
## only one side succeeds it wins; if both succeed or both fail, the larger
## margin wins (succeeded by more, or failed by less). A tie leaves the
## sneaker hidden: nothing changes.
static func sneaker_hides(stealth: Dictionary, perception: Dictionary) -> bool:
	if stealth.critical_failure:
		return false
	if stealth.critical_success:
		return true
	if perception.critical_success:
		return false
	if stealth.success != perception.success:
		return stealth.success
	return stealth.margin >= perception.margin


## Is subject inside observer's forward vision?
##
## Uses Unit.visual_forward(), never a raw -basis.z: the real rig carries
## facing_offset_degrees = 180, so the two point in opposite directions and
## the naive version produces a unit that can only see behind itself.
func _within_cone(observer: Unit, subject: Unit) -> bool:
	var to_subject: Vector3 = subject.global_position - observer.global_position
	to_subject.y = 0.0
	if to_subject.length() < 0.01:
		return true
	var forward: Vector3 = observer.visual_forward()
	forward.y = 0.0
	if forward.length() < 0.01:
		return true
	var angle: float = rad_to_deg(forward.normalized().angle_to(to_subject.normalized()))
	return angle <= observer.vision_cone_degrees * 0.5


## The sneaker's Stealth skill level: what it rolls against in the
## contest. A unit that can't use Stealth at all rolls against 0, which
## only a critical success (3 or 4) passes.
func _stealth_of(subject: Unit) -> int:
	var result: SkillCheckResult = SkillCalculator.get_skill_level(subject.character, "Stealth")
	return result.skill_level if result.can_use_skill else 0


## How obscured point is in context, before anyone's eyes are considered:
## HEAVY inside a sight-blocking cloud (fog, darkness), LIGHT in shadow
## (Shadows.is_shadowed: the sun's, a darkness cloud's, or a unit's),
## CLEAR otherwise. An area with no shadow-casting sun has no sun shadow,
## so it reads CLEAR everywhere outside clouds. `ignore` is left out of the
## unit shadows, so a unit's own body doesn't shade its feet.
func obscurity_at(point: Vector3, context: WorldContext, ignore: Unit = null) -> UnitAwareness.Obscurity:
	var cloud: Surface = SurfaceManager.cloud_at(point + Vector3.UP * Shadows.LIFT, context, ignore)
	if cloud and cloud.blocks_sight:
		return UnitAwareness.Obscurity.HEAVY
	if Shadows.is_shadowed(point, context, ignore):
		return UnitAwareness.Obscurity.LIGHT
	return UnitAwareness.Obscurity.CLEAR


## How obscured subject is to observer: obscurity_at its feet, one tier
## lighter for an observer with Dark Vision when the cause is dark (a
## darkness cloud or shadow). Fog is not dark, and Dark Vision does
## nothing for it.
func obscurity_for(observer: Unit, subject: Unit) -> UnitAwareness.Obscurity:
	var context: WorldContext = WorldManager.context_for(subject)
	var at: UnitAwareness.Obscurity = obscurity_at(subject.global_position, context, subject)
	if not observer.dark_vision:
		return at
	match at:
		UnitAwareness.Obscurity.HEAVY:
			var cloud: Surface = SurfaceManager.cloud_at(subject.global_position + Vector3.UP * Shadows.LIFT, context, subject)
			return UnitAwareness.Obscurity.LIGHT if cloud.is_darkness() else at
		UnitAwareness.Obscurity.LIGHT:
			return UnitAwareness.Obscurity.CLEAR
	return at


## What actually happens when an NPC identifies someone.
##
## Routed through the SAME entry point being attacked uses, so there is
## exactly one path into combat and faction escalation behaves identically
## whether you were spotted or you swung first.
func _react_to(observer: Unit, subject: Unit) -> void:
	if not observer.is_hostile_to(subject):
		# Noticing a neutral is not a reason to attack it. This is what
		# keeps a town from erupting because a guard looked at you.
		return

	if CombatManager.combat_running_in_world_of(observer):
		# Joining an ongoing fight is _draw_in_latecomers' job — it covers
		# both sides and runs before this, so anything close enough is
		# already in by the time perception gets a look.
		#
		# IN THIS WORLD, not anywhere. Asked globally, a battle in one area
		# stopped anything from ever starting a fight in any other — the
		# sandbox turning a local rule into a global one without the rule
		# changing.
		return

	CombatManager.start_combat_from_hostile_act(observer, subject)


## Observer instance id -> ticks (msec) it last warned someone off.
var _warned_at: Dictionary = {}


## A non-hostile looks for a sneaking party member (out of a fight: in
## one, Hidden is the fight's). Spotted, it is noticed as any sighting is
## and the sneaker is warned off (_warn_off). True when spotted.
func _catches_sneaker(observer: Unit, subject: Unit, eye: Vector3) -> bool:
	if not _spots(observer, subject, eye):
		return false
	_notices(observer, subject)
	_warn_off(observer, subject)
	return true


## Observer catches subject in the act, seen or not (a pickpocket's failed
## lift, PickpocketInteraction): it notices subject as any sighting does,
## and subject stands up and comes out of hiding. What the observer does
## about it is the caller's to decide.
func catch_in_the_act(observer: Unit, subject: Unit) -> void:
	_notices(observer, subject)
	subject.sneaking = false
	reveal(subject)


## Whether observer spots subject now, from its eyes (_spots): what makes
## a witness to a crime (CrimeManager.witnesses_of).
func sees(observer: Unit, subject: Unit) -> bool:
	return _spots(observer, subject, observer.anchor(CharacterModel.Anchor.EYE))


## Observer is now aware of subject (a witness to its crime).
func notices(observer: Unit, subject: Unit) -> void:
	_notices(observer, subject)


## Observer is now aware of subject; awareness_changed says so if it is news.
func _notices(observer: Unit, subject: Unit) -> void:
	var awareness: UnitAwareness = observer.awareness()
	if awareness.notice(subject):
		awareness_changed.emit(observer, subject, awareness.state)


## A line over the observer's head, and the sneaker stands up (no longer
## sneaking). No fight. Not twice from one observer within WARN_COOLDOWN.
func _warn_off(observer: Unit, subject: Unit) -> void:
	var last: Variant = _warned_at.get(observer.get_instance_id())
	if last != null and Time.get_ticks_msec() - int(last) < WARN_COOLDOWN * 1000.0:
		return
	_warned_at[observer.get_instance_id()] = Time.get_ticks_msec()
	subject.sneaking = false
	Barks.say(observer, &"warn_off")
	SystemLog.print("%s warns %s off." % [LogFormat.unit_name(observer), LogFormat.unit_name(subject)])


## Everyone forgets when the fight is over, so the next encounter starts
## fresh instead of with every survivor permanently alerted to everyone
## they have ever seen.
## Only where the fight was. Every unit in every world forgetting
## because a battle ended somewhere else means an ambush two areas away
## is quietly undone by an unrelated skirmish finishing.
##
## Scoped by the ENDED FIGHT's world, not the focused one: the fight
## that ended may well be in a world nobody was watching, which is the
## whole reason the encounter has to remember where it was.
func _on_combat_ended_in_world(world: World3D) -> void:
	for unit in UnitQuery.living_units(get_tree()):
		if world != null and unit.is_inside_tree() and unit.get_world_3d() != world:
			continue
		unit.awareness().reset()
		# Hidden is a fight's; the unit keeps sneaking.
		unit.remove_status(hidden_status())


## A new round in context: every Stealth contest won there is spent, so
## each sneaker still in shadow is rolled against afresh.
func _on_round_passed(context: WorldContext) -> void:
	for unit in UnitQuery.living_units(get_tree()):
		if WorldManager.context_for(unit) == context:
			unit.awareness().hidden_from.clear()


## SightTags blocker boxes, gathered once a frame per world (_sight_blockers).
var _blockers: Dictionary = {}
var _blockers_frame: int = -1


func _sight_blockers(observer: Unit) -> Array[AABB]:
	var frame: int = Engine.get_process_frames()
	if frame != _blockers_frame:
		_blockers.clear()
		_blockers_frame = frame
	var world: World3D = observer.get_world_3d()
	if not _blockers.has(world):
		var boxes: Array[AABB] = SightTags.blocker_boxes(get_tree(), world)
		_blockers[world] = boxes
	return _blockers[world]
