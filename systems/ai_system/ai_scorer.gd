class_name AiScorer
extends RefCounted
## Replaces CombatAI's old hardcoded "nearest hostile + default_ability"
## baseline with a scored decision: enumerate every (ability, target)
## candidate this unit could take right now — its own attack abilities
## against every hostile, plus whatever its authored ai_behaviors
## propose (see AiBehavior.propose) — filter out anything it can't
## actually do this turn, and return the single best-scoring AiPlan.
## Stateless static funcs, same convention as UnitQuery/RoutePlanner/
## SuccessRoll: this is pure computation over whatever unit/tree it's
## handed, not an owned component.
##
## Smartness (Unit.ai_smartness) gates WHICH FACTORS are considered, not
## how much noise is added to a good answer — a "dumb" unit picks the
## best action among a NARROWER set of considerations, it never picks a
## worse action on purpose. This is deliberate: randomly degrading a good
## decision reads as broken AI, while a unit that simply doesn't notice
## an opportunity (finishing a kill, conserving FP) reads as naive,
## which is a much more forgiving kind of "not perfect."
##
##   0 Feral    — nearest hostile, default_ability() only. The literal
##                old baseline, byte-for-byte, so existing content is
##                completely unaffected by this rewrite unless a species
##                is deliberately authored above this tier.
##   1 Basic    — considers every attack ability's own expected damage,
##                so it picks the ABILITY that hits hardest rather than
##                always abilities[0].
##   2 Tactical (default) — clamps overkill, rewards a lethal hit, and
##                weights toward finishing a nearly-dead target.
##   3 Cunning  — also conserves FP (won't spend its last cast if that
##                leaves it unable to sustain something already running,
##                e.g. Flying's own upkeep — see FpDrainBehavior).
##
## A plan's score has two independent halves, scored separately and then
## added — WHAT it does and WHERE it leaves this unit standing:
##
##   action   — _score_plan: expected damage/heal, kill value, overkill
##              clamping, plus whatever bias the proposing behavior set.
##   position — _apply_positional_value: the change in score_position()
##              between where the unit stands now and where the plan ends
##              it up — the negated sustained_incoming_threat().
##
## Both are in the same currency (HP, over KILL_HORIZON_TURNS), and BOTH
## are applied by this file to every candidate. A behavior says where it
## wants to be and what it wants to do; it never prices either itself.
##
## The split exists because two real bugs came out of not having it.
## Earlier iterations assumed altitude reasoning "fell out for free"
## because AltitudeAdvantageBehavior shifts the to-hit number — it does,
## but that shift caps at +4 and is second-order next to simply being out
## of a melee attacker's reach. Fixing that by having each flight
## behavior call incoming_threat() itself then produced the second bug: a
## wounded flyer ground-fled rather than flying away, because within a
## SINGLE turn running ten meters is exactly as safe as flying, so the
## two candidates tied and a 0.001 ability-cost tie-breaker decided it.
## Position had to become a shared, sustained, multi-turn term before the
## arithmetic could say what the design always meant. See
## sustained_incoming_threat() and score_position() for each half of that.
##
## Deliberately NOT part of this: generic position enumeration (sampling
## candidate spots for a unit with no positioning behavior authored).
## Anything that sets AiPlan.destination gets priced, so the machinery is
## here, but authored behaviors remain the only source of destinations —
## adding a sampler means unbounded candidate counts and emergent
## movement that's hard to review, and it isn't needed for any current
## content.
##
## Known simplifications, not bugs: this file's own BASELINE enumeration still covers only
## unit-targeted melee/ranged abilities, so ground/area-targeted ones
## (Fireball, Grease) reach the pool solely through AreaTargetBehavior,
## which supplies the candidate POINTS a blanket enumeration has no way
## to guess — _resolve_reach_at_current_altitude closes distance to them
## like any other target; "prefers
## targets that are dangerous," from the original design discussion, is
## no longer a dropped feature — see threat_output() and its use in
## _score_plan's kill-value term, which now prices exactly that.

## How many more turns a fight is assumed to last, for pricing "denying an
## enemy's future output" (killing it) or "losing this unit's own future
## output" (dying) in the same HP currency as every other score — see
## threat_output() and _score_plan's kill-value term below, and the
## survival term in _apply_positional_value. The one deliberately approximate,
## honestly-named magic number left in this file, replacing three
## unrelated ones (KILL_BONUS, FINISH_WEIGHT, FleeBehavior's flat 100.0)
## that each guessed at the same underlying idea in incompatible units.
const KILL_HORIZON_TURNS: float = 3.0
## Turns of damage still credited to a hostile that CAN eventually reach a
## position but needs longer than KILL_HORIZON_TURNS to get there — the
## "it's coming for me eventually" term, and what makes a unit take off
## PREEMPTIVELY rather than only once something is already on top of it.
##
## Without it the horizon is a hard cliff: a pursuer four turns out
## contributes exactly 0.0, so standing on open ground scores identically
## to hovering out of reach and a flyer has no reason to leave the ground
## until it's already in trouble. Deliberately small — a distant threat is
## a real reason to gain altitude, but a much weaker one than an adjacent
## one, and this must never rival the several-turns-of-damage figure a
## genuinely close hostile produces.
const DISTANT_REACHABLE_CREDIT: float = 0.5
## Tier 3 (Cunning) only — see that tier's own header line above.
const FP_RESERVE: int = 1
## Tier-3 nudge against spending FP down to nothing. Narrower than its
## original framing: the expensive half of running dry — the fall itself
## — is now computed exactly, at every tier, by _forced_descent_cost.
## What is left here is only the mild "don't cut it that fine"
## preference, so the two don't double-count.
const FP_CONSERVE_PENALTY: float = 3.0
## Below this, two candidates are considered tied on score and fall
## through to source_priority/enumeration_index instead — see
## _is_better(). Smaller than the 0.001 move/fp cost tie-breaker in
## _score_plan, so a real cost difference still decides before this
## does; exists so float noise never masquerades as a genuine score
## difference.
const SCORE_EPSILON: float = 0.0001
## Every layer in Space.LAYERS, and Space.NAV_LAYER.
const PIT_LAYERS: int = 127 << 23

## score_position() memoized WITHIN a single best_plan() pass only —
## many candidates share a destination (every attack against the same
## target resolves to the same standoff point), and each miss costs a
## full sweep over every hostile's abilities. Unlike SuccessRoll's odds
## cache, which is keyed on a target number and stays valid forever,
## this is keyed on world positions that change the moment anything moves, so
## best_plan()/describe_candidates() clear it on entry rather than
## letting it persist across turns.
static var _position_cache: Dictionary = {}

## unit.plan_route() memoized within one pass, cleared with _position_cache
## and for the same reason. Every candidate against the same target with
## the same reach asks for the same standoff route, and each miss is a
## full find_path().
static var _route_cache: Dictionary = {}

## _way_to() memoized the same way.
static var _way_cache: Dictionary = {}


## unit.plan_route(goal, budget) through this pass's route cache. The key
## is everything the answer reads: the unit and where it stands, the goal,
## the budget, whether it flies and at what altitude (_resolve_reach adopts
## a plan's altitude temporarily), and the occupancy version, so a pass
## that moves anything never reuses a stale route.
static func route(unit: Unit, goal: Vector3, budget: float = INF) -> Dictionary:
	var key: Array = [unit.get_instance_id(), unit.global_position, goal, budget,
		unit.is_flying(), unit.flight_target_altitude, Space.of(unit),
		NavigationGrid.occupancy_version(unit.get_tree(), unit)]
	var cached: Variant = _route_cache.get(key)
	if cached != null:
		return cached
	var planned: Dictionary = unit.plan_route(goal, budget)
	_route_cache[key] = planned
	return planned


## Runs `what` with unit standing at position, in the space that point is in
## for it (Space.of_point), then puts it back. The one way a question about
## somewhere the unit is not yet gets asked here.
static func _standing_at(unit: Unit, position: Vector3, what: Callable) -> Variant:
	var space: int = Space.of_point(position, unit)
	var previous_position: Vector3 = unit.global_position
	unit.global_position = position
	var answer: Variant = Space.as_if(unit, space, what)
	unit.global_position = previous_position
	return answer


## Whether two units can have anything to do with each other: always in one
## space, and across a pit's mouth when the one outside is on the ground the
## mouth is in, or can walk up to it. One in the room under a pit is neither.
static func can_meet(a: Unit, b: Unit) -> bool:
	return Space.of(a) == Space.of(b) or (_gets_to_mouth(a, Space.pit(Space.of(b))) and _gets_to_mouth(b, Space.pit(Space.of(a))))


static func _gets_to_mouth(unit: Unit, hole: Pit) -> bool:
	if hole == null:
		return true
	var own: Pit = Space.pit(Space.of(unit))
	if (own if own else unit).global_position.y > hole.global_position.y - 1.0:
		return true
	if own:
		return false
	var rim: Vector3 = _ring(hole, unit, false)[0]
	var path: PackedVector3Array = route(unit, rim).path
	return path.size() >= 2 and path[path.size() - 1].distance_to(rim) < 1.0


## Everyone unit could fight: hostile, noticed, and not under or over it with
## no way between (can_meet).
static func hostiles(unit: Unit) -> Array[Unit]:
	var found: Array[Unit] = []
	for other in UnitQuery.living_units_near(unit):
		if unit.can_target_hostile(other) and can_meet(unit, other):
			found.append(other)
	return found


## UnitQuery.nearest_hostile, among hostiles().
static func nearest_hostile(unit: Unit) -> Unit:
	var nearest: Unit = UnitQuery.nearest_hostile(unit.get_tree(), unit)
	if nearest == null or can_meet(unit, nearest):
		return nearest
	nearest = null
	for other in hostiles(unit):
		if nearest == null or (nearest.is_downed() and not other.is_downed()) \
				or (nearest.is_downed() == other.is_downed() and unit.distance_to(other) < unit.distance_to(nearest)):
			nearest = other
	return nearest


## Eight places at a pit's edge for unit to stand, nearest first: on its floor
## by the wall, or on the ground round the mouth.
static func _ring(hole: Pit, unit: Unit, inside: bool) -> Array[Vector3]:
	var out: float = Pit.RADIUS + (-1.0 if inside else 1.0) * (unit.radius + 0.35)
	var spots: Array[Vector3] = []
	for i in 8:
		var a: float = TAU * i / 8
		spots.append(hole.global_position + Vector3(cos(a) * out, -hole.depth if inside else 0.0, sin(a) * out))
	spots.sort_custom(func(p: Vector3, q: Vector3) -> bool:
		return p.distance_squared_to(unit.global_position) < q.distance_squared_to(unit.global_position))
	return spots


## The single best AiPlan for unit to act on right now, or null if it has
## no living hostile at all (nothing to do — matches the old baseline's
## own "no target, decline" behavior). Never returns a plan for an
## ability this unit can't actually attempt (see _prepare_plan) except
## the pure-movement fallback (see _fallback_plan's own header), which
## intentionally has has_destination set so CombatAI never tries to fire
## it as an attack.
static func best_plan(unit: Unit) -> AiPlan:
	if unit.ai_smartness <= 0:
		return _feral_plan(unit)

	_position_cache.clear()
	_route_cache.clear()
	_way_cache.clear()

	var candidates: Array[AiPlan] = _enumerate_baseline_candidates(unit)
	for behavior in unit.ai_behaviors:
		# BEHAVIOR_SOURCE_PRIORITY stamped here, not by each behavior,
		# so a behavior never has to remember to — a behavior expressing
		# a specific positional intent is strictly more informed than
		# the generic baseline enumeration above, so it should win a
		# genuine score tie (see _is_better).
		var proposed: Array[AiPlan] = behavior.propose(unit)
		for plan in proposed:
			plan.source_priority = BEHAVIOR_SOURCE_PRIORITY
		candidates.append_array(proposed)

	for i in candidates.size():
		candidates[i].enumeration_index = i

	var feasible: Array[AiPlan] = []
	for plan in candidates:
		if _prepare_plan(unit, plan):
			feasible.append(plan)

	if feasible.is_empty():
		return _fallback_plan(unit)

	var best: AiPlan = feasible[0]
	for plan in feasible:
		if _is_better(plan, best):
			best = plan
	return best


## Source priority for a candidate produced by an authored AiBehavior — see
## best_plan's behavior loop and _is_better. Baseline-enumerated candidates
## (_enumerate_baseline_candidates) keep AiPlan.source_priority's default
## of 0.
const BEHAVIOR_SOURCE_PRIORITY: int = 10


## Debug dump of unit's full candidate pool, sorted best-first with each
## plan's score/source_priority/reason — the affordance whose absence
## made both the never-took-off and took-off-but-hovered bugs expensive
## to diagnose (each was worked out by hand-computing scores). Not called
## anywhere in normal play; a debug overlay or console command hooks in
## here.
static func describe_candidates(unit: Unit) -> String:
	_position_cache.clear()
	_route_cache.clear()
	_way_cache.clear()

	var candidates: Array[AiPlan] = _enumerate_baseline_candidates(unit)
	for behavior in unit.ai_behaviors:
		var proposed: Array[AiPlan] = behavior.propose(unit)
		for plan in proposed:
			plan.source_priority = BEHAVIOR_SOURCE_PRIORITY
		candidates.append_array(proposed)
	for i in candidates.size():
		candidates[i].enumeration_index = i

	var feasible: Array[AiPlan] = []
	for plan in candidates:
		if _prepare_plan(unit, plan):
			feasible.append(plan)

	feasible.sort_custom(func(a, b): return _is_better(a, b))

	var lines: PackedStringArray = []
	for plan in feasible:
		var target_name: String = plan.target.get_display_name() if plan.target is Unit else str(plan.target)
		lines.append("%.3f [prio %d] %s -> %s : %s" % [
			plan.score, plan.source_priority,
			plan.ability.ability_name if plan.ability else "(none)",
			target_name, plan.reason
		])
	return "\n".join(lines)


## Deterministic replacement for "does a strictly beat the running best,"
## which used to mean silently, incidentally deciding every tie by array
## order — see this file's own header for the hover bug that caused.
## Resolves, in order: real score difference (beyond SCORE_EPSILON), then
## source_priority (a behavior's specific intent beats the generic
## baseline enumeration), then enumeration_index (lowest wins, so the
## result is reproducible rather than order-dependent).
static func _is_better(a: AiPlan, b: AiPlan) -> bool:
	if absf(a.score - b.score) > SCORE_EPSILON:
		return a.score > b.score
	if a.source_priority != b.source_priority:
		return a.source_priority > b.source_priority
	return a.enumeration_index < b.enumeration_index


## Tier 0 — the exact pre-scorer baseline (UnitQuery.nearest_hostile +
## default_ability()), with none of this file's own reasoning applied at
## all. Kept as a fully separate code path rather than "tier 0 of the
## scored pipeline" specifically so it can never silently drift from the
## literal old behavior as the scored path evolves.
static func _feral_plan(unit: Unit) -> AiPlan:
	var target: Unit = nearest_hostile(unit)
	if not target:
		return null
	var ability: Ability = unit.default_ability()
	if not ability:
		return null
	return AiPlan.new(ability, target)


## Every (attack ability, hostile target) pair worth considering as a
## candidate — the generalized replacement for "abilities[0] against
## nearest hostile." Restricted to MeleeEnemyTargeting/RangedEnemyTargeting
## abilities that actually deal damage (see AbilityEffect.expected_damage):
## a buff/heal/utility ability (Bless, Fly, Land, ...) was never part of
## the old "attack nearest hostile" baseline either, and giving one to a
## unit that should use it is an authored AiBehavior's job (see
## HealWoundedAllyBehavior), not something this blanket enumeration
## should guess at.
static func _enumerate_baseline_candidates(unit: Unit, _tree: SceneTree = null) -> Array[AiPlan]:
	var candidates: Array[AiPlan] = []

	var targets: Array[Unit] = hostiles(unit)
	if targets.is_empty():
		return candidates

	for ability in _damaging_abilities(unit):
		for target in targets:
			candidates.append(AiPlan.new(ability, target))

	return candidates


## Every ability on unit that is a damage-dealing melee/ranged attack —
## the same MeleeEnemyTargeting/RangedEnemyTargeting + expected_damage > 0
## filter _enumerate_baseline_candidates and incoming_threat each used to
## duplicate inline. Factored out once both needed it a third time
## (threat_output below).
static func _damaging_abilities(unit: Unit) -> Array[Ability]:
	var abilities: Array[Ability] = []
	# A weapon made for throwing is thrown through the common Throw
	# action, not an attack row of its own.
	for ability in unit.combat_abilities() + ThrowAbility.held(unit):
		if not ability.targeting:
			continue
		if not ability.targeting.targets_single_enemy():
			continue

		var total_damage: float = 0.0
		for effect in ability.effects:
			total_damage += effect.expected_damage(unit)
		if total_damage <= 0.0:
			continue

		abilities.append(ability)
	return abilities


## Expected damage unit deals per turn with its single best damage-dealing
## ability, against a representative hostile (the nearest one — good
## enough to rank candidates, same spirit as this file's other
## approximations; there is no "the" target before a plan is chosen).
## This is the conversion factor that prices "denying an enemy its future
## turns" (or losing this unit's own) in the same HP currency as every
## other score — see KILL_HORIZON_TURNS.
## Optionally evaluated from a hypothetical position rather than where the
## unit currently stands (same temporary-adopt-and-restore used
## throughout this file) — that's what lets a pure repositioning plan be
## credited for the attacks it will make BETTER from somewhere else, e.g.
## a flyer gaining AltitudeAdvantageBehavior's downward-fire bonus. Pass
## nothing for "from here."
## A Downed unit threatens nothing — it can't act until picked up (see
## latent_threat_output for what it WOULD threaten).
static func threat_output(unit: Unit, position = null) -> float:
	if unit.is_downed():
		return 0.0
	return latent_threat_output(unit, position)


## threat_output regardless of being Downed: what this unit would do once
## back on its feet. The stake in finishing a Downed unit off.
static func latent_threat_output(unit: Unit, position = null) -> float:
	if position != null:
		return _standing_at(unit, position, latent_threat_output.bind(unit))

	var representative: Unit = nearest_hostile(unit)
	var best: float = 0.0
	for ability in _damaging_abilities(unit):
		var total_damage: float = 0.0
		for effect in ability.effects:
			total_damage += effect.expected_damage(unit, representative)
		var chance: float = 1.0
		if ability.requires_to_hit and representative:
			chance = _chance_to_hit(unit, representative, ability)
		best = max(best, total_damage * chance)
	return best


## Hard preconditions, same rules UnitCombat.use_ability() itself
## enforces (attack action, move_cost, fp_cost, ally-target structural
## mismatch — see that file's own doc comments for why each one exists),
## checked here BEFORE spending a turn attempting something that would
## just be refused. Returns false to discard the candidate outright, true
## once the plan is safe to score and possibly execute — resolving reach
## (see _resolve_reach) and scoring (see _score_plan) both happen here so
## a caller only has one "is this usable, and how good" answer to work
## with, not a pipeline of separate calls it needs to run in order.
static func _prepare_plan(unit: Unit, plan: AiPlan) -> bool:
	if not plan or plan.target == null:
		return false
	if not plan.pure_reposition and not plan.ability:
		return false

	if not plan.pure_reposition:
		var ability: Ability = plan.ability
		if ability.attack_action_spent_by(unit) or ability.out_of_ammo(unit):
			return false
		if unit.in_combat() and ability.move_cost > 0.0 and unit.move_remaining < ability.move_cost:
			return false
		if ability.fp_cost > 0.0 and unit.get_pool(StatIds.FP) < ability.fp_cost:
			return false
		if ability.targeting and ability.targeting.requires_ally_target() and plan.target is Unit and unit.is_hostile_to(plan.target):
			return false

	if not _resolve_reach(unit, plan):
		return false

	if not plan.pure_reposition:
		_score_plan(unit, plan)

	# Both remaining terms are applied HERE, to every candidate under one
	# rule, rather than inside _score_plan — which is skipped entirely for
	# a pure_reposition plan (see that branch above). That asymmetry was a
	# real, reproduced bug: a Flee's ground retreat paid no ability-cost
	# tie-breaker while the takeoff competing with it paid 0.001 x (2 move
	# + 1 FP), and since 0.003 is 30x SCORE_EPSILON, _is_better read it as
	# a genuine score difference and the source_priority tie-break never
	# ran. The wounded flyer ran away on foot every single time, decided
	# entirely by a term that exists only to separate two otherwise
	# identical plans.
	_apply_positional_value(unit, plan)

	# A tie-breaker, not a real tactical consideration — deliberately tiny
	# and never gated behind a smartness tier: once overkill is clamped
	# (see _score_plan), a guaranteed-overkill nuke and a guaranteed-
	# overkill basic attack against the same target score identically
	# otherwise, and nothing should ever burn the pricier option to
	# achieve the exact same result. A pure_reposition plan's `ability` is
	# a formality it never actually casts (see AiPlan.pure_reposition), so
	# it correctly contributes 0.0 here rather than being charged for a
	# cast that isn't happening.
	if not plan.pure_reposition:
		plan.score -= 0.001 * (plan.ability.move_cost + plan.ability.fp_cost)

	return true




## Adds how much better (or worse) it is to be standing where this plan
## ENDS than where the unit stands now — see score_position, which is
## safety-only and in the same HP currency as everything else.
##
## A delta rather than an absolute so a plan that doesn't move contributes
## exactly 0.0: standing still is the baseline every repositioning
## candidate is measured against, not a position that needs its own
## defense. Applied after _resolve_reach because THAT is what fills in
## plan.destination for a baseline candidate that has to walk into range
## (an authored behavior sets its own), so by here every plan knows where
## it actually ends up.
static func _apply_positional_value(unit: Unit, plan: AiPlan) -> void:
	var end_position: Vector3 = _plan_end_position(unit, plan)
	if end_position.is_equal_approx(unit.global_position):
		return

	var gain: float = score_position(unit, end_position) - score_position(unit, unit.global_position)

	# Offense BANKED rather than realized. A plan that attacks already
	# collects its positional advantage this turn — _score_plan evaluates
	# _chance_to_hit from this same end position, so altitude's to-hit
	# bonus is in its damage figure already, and crediting it again here
	# would double-count it. A plan that only MOVES (a takeoff, a pure
	# reposition) realizes nothing now; its offensive value is entirely
	# in the turns that follow, which is exactly why a takeoff used to
	# look worthless whenever nothing was currently threatening the unit.
	# Priced over the same horizon, and against the same representative
	# hostile, as every other future-value term in this file.
	if not _realizes_offense_this_turn(unit, plan):
		var offense_gain: float = (
			threat_output(unit, end_position) - threat_output(unit, unit.global_position)
		) * KILL_HORIZON_TURNS
		gain += offense_gain

	# SURVIVAL. Damage avoided (above) is only half of what moving out of
	# danger is worth: a unit that dies also stops contributing anything
	# for the rest of the fight. Exactly symmetric with the kill-value
	# term in _score_plan — killing an enemy denies its future output, and
	# dying forfeits your own — so it's priced the same way, over the same
	# horizon, in the same HP currency.
	#
	# This lived in FleeBehavior as a "death_premium" until the behavior
	# contract was tightened (see AiBehavior's header): it is a fact about
	# how much this unit stands to lose, not an authored preference, so a
	# behavior computing it was a behavior pricing its own plan. As a
	# DELTA it also fixes the flaw that version had — the old absolute
	# premium was added identically to every flee candidate, so fleeing
	# beat attacking even when running changed nothing about the danger.
	gain += threat_output(unit) * KILL_HORIZON_TURNS * (
		_death_probability(unit, unit.global_position) - _death_probability(unit, end_position)
	)

	gain -= _unsustainable_flight_cost(unit, plan, end_position)

	if absf(gain) < SCORE_EPSILON:
		return

	plan.score += gain
	if plan.reason == "":
		plan.reason = "reposition: %+.1f position" % gain
	else:
		plan.reason += " | %+.1f position" % gain


## Rough odds this unit dies before it acts again if it stands at
## position — sustained incoming damage against remaining HP, clamped to
## [0,1]. Reads the cached score_position() rather than re-sweeping every
## hostile, since that is the same figure negated.
static func _death_probability(unit: Unit, position: Vector3) -> float:
	var threat: float = -score_position(unit, position)
	return clampf(threat / max(float(unit.hp_to_death()), 1.0), 0.0, 1.0)


## Whether this plan actually lands an attack this turn, and so has
## already had its positional offense counted by _score_plan — see
## _apply_positional_value's own comment on the double-count this avoids.
static func _realizes_offense_this_turn(unit: Unit, plan: AiPlan) -> bool:
	if plan.pure_reposition or not plan.ability or not plan.target is Unit:
		return false
	for effect in plan.ability.effects:
		if effect.expected_damage(unit) > 0.0:
			return true
	return false


## Where unit actually ends up if this plan is executed — usually just
## plan.destination, but a takeoff is the case that matters and has none.
##
## A takeoff never moves horizontally, so it carries no destination at
## all; its whole effect is a change in ALTITUDE, which is exactly the
## thing position scoring exists to price. Asking the GrantFlightEffect
## for it (lift_target_y, the same call its own apply() climbs to) keeps
## the two from drifting: if scoring guessed a
## different altitude than the ability delivers, the AI would be choosing
## takeoffs on the strength of a benefit it never receives — which is
## precisely what fly.tres's takeoff_height of 1.0 was doing against
## behaviors that scored it as though it reached 8-10m.
##
## Landing is modeled too, via the same downward raycast UnitMovement.
## land() itself uses — this was left out of the first draft on the
## reasoning that the landing branch of the day already gated on nothing
## being able to reach the unit, so the delta would be ~0 by
## construction. Testing proved that wrong in the obvious way: that guard
## asked whether anything could reach the unit UP HERE and never what
## happened once it was down. An Avian hovering two meters over a melee
## brute reads as perfectly safe, lands directly into the brute's reach,
## and is hit for it. Pricing the real landing spot makes the descent
## cost what it actually costs.
static func _plan_end_position(unit: Unit, plan: AiPlan) -> Vector3:
	if plan.has_destination:
		return plan.destination

	if plan.ability:
		for effect in plan.ability.effects:
			if effect is GrantFlightEffect:
				# The same call GrantFlightEffect.apply() climbs to, so
				# scoring can't credit a takeoff with an altitude the
				# ability won't actually deliver.
				var target_y: float = effect.lift_target_y(unit)
				return Vector3(unit.global_position.x, target_y, unit.global_position.z)
			if effect is LandEffect:
				return Vector3(unit.global_position.x, _ground_y_at(unit, unit.global_position), unit.global_position.z)

	return unit.global_position




## Whether unit can actually get into range to act on plan this turn —
## and if not already in range, where it would need to stand. A plan
## that already carries its own destination (an authored positioning
## behavior — see systems/ai_system's flight behaviors) is trusted for
## WHERE to go; this only confirms SOME progress toward it is possible,
## since a repositioning move isn't trying to land in a specific
## ability's range at all. Everything else uses AiScorer.standoff_goal —
## the exact same point CombatAI itself moves toward once this plan is
## chosen, so a candidate that scores as "reachable" here can't disagree
## with what actually happens next.
static func _resolve_reach(unit: Unit, plan: AiPlan) -> bool:
	# A plan may name a flight_altitude the unit hasn't actually adopted
	# yet (HoldRangeBehavior's dive to melee range only makes sense
	# planned against the DIVE altitude, not wherever the unit currently
	# happens to be) — temporarily adopt it for this route
	# query alone, then restore, so scoring one candidate can never leak
	# a fake altitude into any other candidate scored in the same pass.
	# Direct field write, not set_flight_altitude()'s clamped setter: the
	# value being restored was already valid (it's whatever the unit
	# already had), so re-clamping it here would be redundant.
	var previous_altitude: float = unit.flight_target_altitude
	if not is_nan(plan.flight_altitude):
		unit.set_flight_altitude(plan.flight_altitude)

	var reachable: bool = _resolve_reach_at_current_altitude(unit, plan)

	if not is_nan(plan.flight_altitude):
		unit.flight_target_altitude = previous_altitude

	return reachable


static func _resolve_reach_at_current_altitude(unit: Unit, plan: AiPlan) -> bool:
	var budget: float = unit.move_budget()

	# ACT IF YOU CAN, MOVE ONLY IF YOU MUST. An IF_NEEDED destination is
	# just "how I get in range" (see AiPlan.movement_intent), so once the
	# ability is already usable from here the move is pure cost — and,
	# worse, a move the unit may not be able to finish, which is exactly
	# how a flyer spent every turn drifting backwards toward an
	# unreachable altitude instead of shooting the party in front of it.
	#
	# Enforced HERE rather than in each behavior deliberately: this is the
	# rule every positional behavior has to get right, and the one a new
	# one will forget. Stripping the destination centrally means a
	# behavior can only opt OUT of it, by declaring REQUIRED.
	if (plan.has_destination
			and plan.movement_intent == AiPlan.MovementIntent.IF_NEEDED
			and not plan.pure_reposition
			and plan.ability
			and plan.target is Unit
			and plan.ability.is_in_range(unit, plan.target)):
		plan.has_destination = false

	if plan.has_destination:
		_put_on_ground(unit, plan)
		if unit.global_position.distance_to(plan.destination) <= unit.arrival_tolerance:
			return true
		var moving_plan: Dictionary = AiScorer.route(unit, plan.destination, budget)
		if moving_plan.path.size() < 2:
			return false
		# An attack from a place the target can't be seen from is none.
		return plan.pure_reposition or not plan.target is Unit or not plan.ability.targeting \
			or not _is_blocked_at(moving_plan.path[moving_plan.path.size() - 1], unit, plan.target, plan.ability)

	if not plan.ability:
		return false

	if plan.ability.is_in_range(unit, plan.target):
		return true

	if not plan.target is Unit:
		# Ground/area-targeted: walk toward the point until it's in range.
		# Nothing produced these candidates until AreaTargetBehavior did
		# (this file's baseline enumeration covers unit-targeted abilities
		# only, and says so), so "out of scope" used to be an accurate
		# description rather than a limitation — now that a behavior
		# supplies them, refusing to close distance would leave every AoE
		# unusable unless the caster happened to already be in position.
		var point: Vector3 = plan.target
		var approach: float = plan.ability.targeting.approach_range() if plan.ability.targeting else 0.0
		var toward: Vector3 = point - unit.global_position
		var gap: float = toward.length()
		if gap <= 0.001:
			return true
		var point_goal: Vector3 = point - (toward / gap) * max(approach - unit.arrival_tolerance, 0.05)
		var point_route: Dictionary = AiScorer.route(unit, point_goal, budget)
		if point_route.path.size() < 2:
			return false
		var landed: Vector3 = point_route.path[point_route.path.size() - 1]
		if landed.distance_to(point) > approach + 0.05 or _is_blocked_at(landed, unit, point, plan.ability):
			return false
		plan.destination = point_goal
		plan.has_destination = true
		return true

	var stand: Variant = _stand_to_act(unit, plan.target, plan.ability, budget)
	if stand == null:
		return false
	plan.destination = stand
	plan.has_destination = true
	return true


## Where unit can walk to within budget and use ability on target from, or
## null: straight up to it (standoff_goal), else the first place on the way
## round to it, else, across a pit's mouth, beside the target or at the edge.
static func _stand_to_act(unit: Unit, target: Unit, ability: Ability, budget: float) -> Variant:
	var goal: Vector3 = AiScorer.standoff_goal(unit, target, ability)
	if _acts_at_end(unit, goal, target, ability, budget):
		return goal
	var approach: float = ability.targeting.approach_range() if ability.targeting else 0.0
	var flat: Vector3 = target.global_position - unit.global_position
	flat.y = 0.0
	if unit.is_flying() or flat.length() - unit.radius - target.radius - approach > budget \
			or Space.of_point(target.global_position, unit) != Space.of(target):
		return null

	if Space.of(unit) == Space.of(target):
		if LineOfSight.has_clear_shot(unit, target):
			return null # only too far, or no way there
		var planned: Dictionary = AiScorer.route(unit, target.global_position, budget)
		for i in range(1, planned.path.size()):
			if i >= planned.get("climb_first", INF) and i < planned.climb_last:
				continue
			if _acts_from(planned.path[i], unit, target, ability):
				return planned.path[i]
		return null

	var spots: Array[Vector3] = []
	var into: Pit = Space.pit(Space.of(target))
	var standoff: float = goal.distance_to(target.global_position)
	if standoff > Pit.RADIUS * 2.0:
		spots = _ring(into, unit, false) if into else _ring(Space.pit(Space.of(unit)), unit, true)
	else:
		for i in 8:
			spots.append(target.global_position + Vector3(cos(TAU * i / 8), 0.0, sin(TAU * i / 8)) * standoff)
		spots.sort_custom(func(p: Vector3, q: Vector3) -> bool:
			return p.distance_squared_to(unit.global_position) < q.distance_squared_to(unit.global_position))
	for spot in spots:
		# Asked of the place first: a route costs far more than a look.
		if _acts_from(spot, unit, target, ability) and _acts_at_end(unit, spot, target, ability, budget):
			return spot
	return null


static func _acts_at_end(unit: Unit, goal: Vector3, target: Unit, ability: Ability, budget: float) -> bool:
	var path: PackedVector3Array = AiScorer.route(unit, goal, budget).path
	return path.size() >= 2 and _acts_from(path[path.size() - 1], unit, target, ability)


## Whether ability would get to target from a place unit is not at yet.
static func _acts_from(position: Vector3, unit: Unit, target: Unit, ability: Ability) -> bool:
	return _would_be_in_range(position, unit, target, ability) and not _is_blocked_at(position, unit, target, ability)


## Whether something solid would be between unit at position and target (a
## Unit or a point).
static func _is_blocked_at(position: Vector3, unit: Unit, target, ability: Ability) -> bool:
	return ability.targeting != null and _standing_at(unit, position, ability.targeting.check.bind(unit, target)) == AbilityTargeting.Reach.BLOCKED


## A place worked out from where the unit or its target stands down in a pit
## (away from it, some metres from it) is on the ground above once it is
## past the pit's wall, not at the depth of the pit's floor.
static func _put_on_ground(unit: Unit, plan: AiPlan) -> void:
	if unit.is_flying():
		return
	var hole: Pit = Space.pit(Space.of(unit))
	if hole == null and plan.target is Unit:
		hole = Space.pit(Space.of(plan.target))
	if hole == null or plan.destination.y > hole.global_position.y - 1.0 or Space.of_point(plan.destination, unit) != Space.WORLD:
		return
	var from := Vector3(plan.destination.x, hole.global_position.y + 2.0, plan.destination.z)
	plan.destination.y = _ground_y_at(unit, from)


## Approximates ability.is_in_range() from a HYPOTHETICAL position unit
## hasn't actually reached yet — the real is_in_range() always reads
## unit's true current global_position, which is no use for asking "if
## I finish this planned route, will I actually be close enough." Edge-
## to-edge, matching every real targeting subclass's own convention
## (Unit.edge_distance_to). Whether anything is in the way is
## _is_blocked_at's question.
static func _would_be_in_range(position: Vector3, unit: Unit, target: Unit, ability: Ability) -> bool:
	var approach: float = ability.targeting.approach_range() if ability.targeting else 0.0
	# Where unit already stands its whole body counts, as it does for the
	# real check; anywhere else only its column (see gap_from_column).
	var edge_distance: float
	if position.is_equal_approx(unit.global_position):
		edge_distance = unit.edge_distance_to(target)
	else:
		edge_distance = target.body_shape().gap_from_column(position, unit.radius, unit.height)
	return edge_distance <= approach + 0.05


## Adds this plan's own tactical value on top of whatever score it
## already carries (an authored AiBehavior's own score_bonus, or 0.0 for
## a baseline-enumerated candidate) — see AiBehavior's own header for why
## behaviors only ever contribute a bias rather than a full absolute
## score: the actual expected-damage/expected-heal arithmetic is common
## to every candidate regardless of where it came from, so it lives here
## once instead of being re-derived per behavior.
##
## An attack is priced once per place it could be aimed — the torso and
## each aim toggle — and plan.aim keeps the best: -7 for the skull is
## worth it against a target whose armor the torso can't get through.
## Each aim is priced again at each Deceptive Attack level, against a
## target that defends, until a level is worth less than the one before
## it: past that point every extra -2 to skill only costs more.
static func _score_plan(unit: Unit, plan: AiPlan) -> void:
	var expected_heal: float = 0.0
	for effect in plan.ability.effects:
		expected_heal += effect.expected_heal(unit)

	var aims: Array[Ability] = [null]
	if plan.target is Unit and plan.ability.requires_to_hit:
		aims.append_array(UnitCombat.AIM_TOGGLES)
	var max_deceptive: int = 0
	if plan.target is Unit and plan.ability.requires_to_hit and plan.target.can_dodge():
		max_deceptive = UnitCombat.DECEPTIVE_ATTACK.max_level
	var previous_aim: Ability = unit.aim()
	var previous_deceptive: int = unit.deceptive_level()
	var previous_saved_level: int = unit.toggle_level(UnitCombat.DECEPTIVE_ATTACK)
	var reason: String = plan.reason
	var best: Dictionary = {}
	for aim in aims:
		unit.set_aim(aim, false)
		var location: HitLocation = unit.hit_location_for(plan.ability)
		if aim and not location:
			continue  # this attack can't go there; the torso already priced it
		var last_value: float = -INF
		for level in max_deceptive + 1:
			unit.set_deceptive_level(level, false)
			plan.reason = reason
			var value: float = _action_value(unit, plan, expected_heal, location)
			if value < last_value:
				break
			last_value = value
			if best.is_empty() or value > best.value:
				best = {"value": value, "aim": aim, "deceptive": level, "reason": plan.reason}
	unit.set_aim(previous_aim, false)
	unit.set_deceptive_level(previous_saved_level, false)
	unit.set_deceptive_level(previous_deceptive, false)

	plan.aim = best.aim
	plan.deceptive_level = best.deceptive
	plan.reason = best.reason
	plan.score += best.value

	# The ability-cost tie-breaker used to live here; it now runs in
	# _prepare_plan so pure_reposition candidates are charged under the
	# same rule instead of being silently exempt — see that method.

	if unit.ai_smartness >= 3 and plan.ability.fp_cost > 0.0 and float(unit.get_pool(StatIds.FP)) - plan.ability.fp_cost < float(FP_RESERVE):
		plan.score -= FP_CONSERVE_PENALTY


## What plan is worth with unit aimed at location (null: the torso) —
## the expected damage or healing it does, in HP. Fills in plan.reason
## if nothing has.
static func _action_value(unit: Unit, plan: AiPlan, expected_heal: float, location: HitLocation) -> float:
	var tier: int = unit.ai_smartness

	var expected_damage: float = 0.0
	var target_unit: Unit = plan.target if plan.target is Unit else null
	for effect in plan.ability.effects:
		expected_damage += effect.expected_damage(unit, target_unit, location)

	var value: float = 0.0

	if expected_damage > 0.0 and plan.target is Unit:
		# Evaluated from where the plan ENDS, not where the unit stands
		# now — same temporary-adopt-and-restore _resolve_reach uses for
		# flight_altitude, and for the same reason: this plan's whole
		# point may be to shoot from somewhere else. AltitudeAdvantage-
		# Behavior gives a ranged attacker up to +4 to-hit for firing
		# downward, so a flyer's climb to preferred_altitude is worth
		# real expected damage — but scored at the CURRENT position that
		# benefit was invisible, and a climb tied exactly with standing
		# still and shooting from here. Position scoring
		# (_apply_positional_value) deliberately covers only safety, so
		# offense-from-position has to be priced here or nowhere.
		var chance: float = 1.0
		if plan.ability.requires_to_hit:
			chance = _standing_at(unit, _plan_end_position(unit, plan), _chance_to_hit.bind(unit, plan.target, plan.ability))

		var hit_value: float = expected_damage * chance
		if tier >= 2 and plan.target.is_downed():
			value = _downed_hit_value(plan.target, hit_value, chance)
			if plan.reason == "":
				plan.reason = "attack downed: %.1f" % value
		else:
			# Tier 0 never reaches here (see _feral_plan) — tier 1 already
			# wants "expected damage," which means clamping overkill from the
			# very first tier that reasons about damage at all, not something
			# gated to a later tier.
			value = minf(hit_value, float(plan.target.hp_to_death()))

			if tier >= 2 and hit_value >= float(plan.target.hp_to_death()):
				# Denying the target its own future turns — priced in the
				# same HP currency as everything else via threat_output,
				# rather than a flat guess. A dangerous target is now worth
				# more to kill than a harmless one, and a target already
				# close to death collects this MORE OFTEN (less damage is
				# needed to cross current HP) — the same "prefer finishing a
				# nearly-dead target" preference FINISH_WEIGHT used to
				# approximate by multiplying the base value, now falling out
				# for free instead of being double-counted.
				value += threat_output(plan.target) * KILL_HORIZON_TURNS
			if plan.reason == "":
				plan.reason = "attack%s: %.1f dmg%s" % [" " + location.display_name.to_lower() if location else "", value, " (kills)" if hit_value >= float(plan.target.hp_to_death()) else ""]
	elif expected_heal > 0.0 and plan.target is Unit:
		var missing_hp: float = float(plan.target.get_stat(StatIds.HP) - plan.target.get_pool(StatIds.HP))
		value = minf(expected_heal, missing_hp)
		if plan.reason == "":
			plan.reason = "heal: %.1f hp" % value

	return value


## A hit on a Downed unit, priced by what it does to the death track
## rather than to HP: every hit marks death (DeathRollsBehavior) and the
## third mark kills. The kill is worth what any kill is — the turns it
## denies, here the target's latent threat once picked up — and a hit
## that only marks earns that kill's share for the marks still needed,
## so the last mark is worth the whole kill. A stable unit's tracks reset
## before the mark, so it's back to needing all of them. Critical hits'
## double marks aren't modeled, same spirit as this file's other
## approximations.
static func _downed_hit_value(target: Unit, hit_value: float, chance: float) -> float:
	var kill_value: float = latent_threat_output(target) * KILL_HORIZON_TURNS
	if hit_value >= float(target.hp_to_death()):
		return kill_value
	var marked: int = 0 if target.is_stable() else int(target.downed_tally().get("death", 0))
	var needed: int = maxi(DeathRollsBehavior.TO_END - marked, 1)
	return kill_value * chance / float(needed)


## Nothing scored as usable this turn — rather than end the turn having
## done nothing, close distance toward the nearest hostile with whatever
## this unit would normally lead with (default_ability()). Concretely:
## a melee-only unit facing only airborne enemies has no feasible attack
## candidate at all (every one fails _resolve_reach), and previously just
## stood still for the rest of combat; this at least makes progress
## toward being in range for when the flyer descends or runs dry on FP
## (see FpDrainBehavior). Always returns a movement-only plan (has_
## destination already set, standoff-goal math identical to what a real
## candidate would have used) so CombatAI never mistakes this for an
## actionable ability — see that file's is_in_range branch, which this
## plan's has_destination deliberately routes around.
static func _fallback_plan(unit: Unit) -> AiPlan:
	var target: Unit = nearest_hostile(unit)
	if not target:
		return null
	var ability: Ability = unit.default_ability()
	if not ability:
		return null

	var plan := AiPlan.new(ability, target)
	var stand: Variant = _stand_to_act(unit, target, ability, INF)
	if stand == null and Space.of_point(target.global_position, unit) != Space.of(target):
		stand = _ring(Space.pit(Space.of(target)), unit, false)[0] # up to the mouth first
	plan.with_destination(stand if stand != null else AiScorer.standoff_goal(unit, target, ability))
	return plan


## Expected damage unit would take before its next turn if it stood at
## position right now — the missing half of this scorer (see header):
## everything else here reasons about damage DEALT, this is the only
## place damage TAKEN is modeled. For each living hostile, takes that
## hostile's single best damage-dealing attack (same MeleeEnemyTargeting/
## RangedEnemyTargeting + expected_damage > 0 filter as
## _enumerate_baseline_candidates) times its chance to hit unit at
## position, and only counts it if the hostile could plausibly reach
## position this turn.
##
## How far a hostile must walk first is _walk_to_reach's answer. _chance_to_hit
## is evaluated with unit hypothetically AT position (_standing_at), so
## scoring one candidate can never leak a hypothetical position into another
## candidate scored in the same pass.
static func incoming_threat(unit: Unit, position: Vector3) -> float:
	return _standing_at(unit, position, _threat_this_turn.bind(unit, _ways_to(unit, position)))


static func _threat_this_turn(unit: Unit, ways: Dictionary) -> float:
	var threat: float = 0.0
	for hostile: Unit in ways:
		var way: Dictionary = ways[hostile]

		var best_hit_value: float = 0.0
		for ability in _damaging_abilities(hostile):
			var total_damage: float = 0.0
			for effect in ability.effects:
				total_damage += effect.expected_damage(hostile, unit)

			if _walk_to_reach(way, ability) > hostile.move_remaining:
				continue

			var chance: float = _chance_to_hit(hostile, unit, ability) if ability.requires_to_hit else 1.0
			best_hit_value = max(best_hit_value, total_damage * chance)

		threat += best_hit_value

	return threat


## Expected damage taken at position over KILL_HORIZON_TURNS, rather than
## only before this unit's next turn (incoming_threat above) — the
## difference between "am I safe right now" and "is this a good place to
## be," and the reason a flyer can justify a takeoff at all.
##
## incoming_threat is a one-turn snapshot, and within one turn running ten
## meters is EXACTLY as safe as flying: both put a unit outside a melee
## pursuer's reach, both read 0.0, and the two candidates tie. That tie
## was a real, reproduced bug — a wounded Avian ground-fled every time,
## because nothing in the model could express "and it still can't reach
## me next turn, or ever." A pursuer that merely needs a turn to close
## gets counted for the remaining turns it WOULD be attacking; one that
## structurally cannot reach the position at all (see _can_ever_reach)
## contributes nothing, forever. That distinction is what makes altitude
## categorically different from distance instead of just more of it.
##
## Reach is _walk_to_reach's, as in incoming_threat.
static func sustained_incoming_threat(unit: Unit, position: Vector3) -> float:
	return _standing_at(unit, position, _threat_over_horizon.bind(unit, position, _ways_to(unit, position)))


static func _threat_over_horizon(unit: Unit, position: Vector3, ways: Dictionary) -> float:
	var threat: float = 0.0
	for hostile: Unit in ways:
		var way: Dictionary = ways[hostile]

		var best_hit_value: float = 0.0
		for ability in _damaging_abilities(hostile):
			var walk: float = _walk_to_reach(way, ability)
			if walk == INF or (not way.routed and not _can_ever_reach(hostile, position, ability)):
				continue

			var total_damage: float = 0.0
			for effect in ability.effects:
				total_damage += effect.expected_damage(hostile, unit)

			# Movement per turn, not move_remaining: this is a
			# multi-turn question, and whatever the hostile has left
			# THIS turn says nothing about how fast it closes over the
			# next three. Floored at 1.0 so a move-0 hostile that's
			# already in range still counts (it attacks from where it
			# stands) instead of dividing by zero.
			var move_per_turn: float = maxf(hostile.move_per_turn(), 1.0)
			var turns_to_reach: float = ceilf(walk / move_per_turn)
			var turns_attacking: float = maxf(0.0, KILL_HORIZON_TURNS - turns_to_reach)
			if turns_attacking <= 0.0:
				# Reachable, just not soon — everything that CAN'T reach
				# this position at all was already skipped by
				# _can_ever_reach above, so this branch is specifically
				# "a pursuer is on its way." See DISTANT_REACHABLE_CREDIT
				# for why that has to be worth something rather than
				# nothing: a hard horizon cliff means a flyer never takes
				# off until it's already cornered.
				turns_attacking = DISTANT_REACHABLE_CREDIT

			var chance: float = _chance_to_hit(hostile, unit, ability) if ability.requires_to_hit else 1.0
			best_hit_value = max(best_hit_value, total_damage * chance * turns_attacking)

		threat += best_hit_value

	return threat


## _way_to for every hostile on its feet: a Downed one can't attack anyone.
static func _ways_to(unit: Unit, position: Vector3) -> Dictionary:
	var ways: Dictionary = {}
	for hostile in hostiles(unit):
		if not hostile.is_downed():
			ways[hostile] = _way_to(hostile, unit, position)
	return ways


## How hostile gets at unit standing at position. With nothing solid between
## them in one space the way is the straight line, as it is up to a flier;
## round a wall, or into or out of a pit, it is the route the hostile would
## walk. {gap: straight-line metres between their edges, clear: nothing
## between them, routed: whether the walk is `spots`: [metres walked, gap
## left, clear] along that route}.
static func _way_to(hostile: Unit, unit: Unit, position: Vector3) -> Dictionary:
	var key: Array = [hostile.get_instance_id(), hostile.global_position, Space.of(hostile),
		unit.get_instance_id(), position, unit.is_flying()]
	if _way_cache.has(key):
		return _way_cache[key]
	var space: int = Space.of_point(position, unit)
	var edges: float = hostile.radius + unit.radius
	var skip: Array[RID] = []
	for other in UnitQuery.all_units_near(unit):
		skip.append(other.get_rid())
	var sees := func(from: Vector3, from_space: int) -> bool:
		return Space.ray(unit.get_world_3d(), from + Vector3.UP * hostile.height * 0.75, from_space,
			position + Vector3.UP * unit.height * 0.75, space, 1, skip).is_empty()
	var way := {
		"gap": hostile.global_position.distance_to(position) - edges,
		"clear": sees.call(hostile.global_position, Space.of(hostile)),
		"spots": [],
	}
	way.routed = not (hostile.is_flying() or unit.is_flying()) and not (way.clear and space == Space.of(hostile))
	if way.routed and Space.of_point(position, hostile) == space:
		var planned: Dictionary = hostile.plan_route(position, INF, [unit])
		var last: float = 0.0
		for i in range(1, planned.path.size()):
			if i >= planned.get("climb_first", INF) and i < planned.climb_last:
				continue # nobody fights from the rungs
			var at: Vector3 = planned.path[i]
			var gap: float = at.distance_to(position) - edges
			var ends: bool = i == planned.path.size() - 1
			if ends and gap < 1.0:
				gap = 0.0 # as near as the grid lets it stand
			if ends or planned.cumulative_cost[i] - last >= 1.0:
				last = planned.cumulative_cost[i]
				way.spots.append([last, gap, sees.call(at, Space.of_point(at, hostile))])
	_way_cache[key] = way
	return way


## Metres a hostile walks before ability gets to the position its _way_to is
## for; INF when it never does.
static func _walk_to_reach(way: Dictionary, ability: Ability) -> float:
	var approach: float = ability.targeting.approach_range()
	if way.clear and way.gap <= approach:
		return 0.0
	if not way.routed:
		return maxf(0.0, way.gap - approach)
	for spot: Array in way.spots:
		if spot[2] and spot[1] <= approach:
			return spot[0]
	return INF


## Whether hostile could EVER bring ability to bear on position, as
## opposed to how long it would take — the term that makes being airborne
## categorically safe rather than merely distant.
##
## A grounded unit has to stand somewhere solid to swing: NavigationGrid.
## is_valid_cell()'s grounded rule requires solid support directly below
## (see ladder.gd's own header, which documents that rule in detail), so
## no grounded standoff point exists next to a target hovering above the
## attacker's own reach. Approximated as an O(1) height comparison rather
## than an actual route query — a real find_path per hostile per ability
## per candidate position is exactly the cost incoming_threat's header
## already declined to pay, and this only needs to rank candidates.
##
## A grounded hostile also gets every height one ladder takes it to (see
## Ladder.climbable_heights — the same ladders its move would consider),
## so a platform beside a hovering flyer is not safe when there is a
## ladder up to it. Still no path query: whether the hostile can walk to
## that ladder is left to the route it actually takes.
static func _can_ever_reach(hostile: Unit, position: Vector3, ability: Ability) -> bool:
	if hostile.is_flying() or FlightAiUtil.find_flight_ability(hostile):
		return true
	var approach: float = ability.targeting.approach_range() if ability.targeting else 0.0
	if position.y - hostile.global_position.y <= approach:
		return true
	for height in Ladder.climbable_heights(hostile):
		if position.y - height <= approach:
			return true
	return false


## How good it is for unit to be standing at position, in the same HP
## currency as every other score — deliberately SAFETY ONLY (the negated
## sustained threat), never "and how well could I attack from here."
##
## That asymmetry is the whole point of splitting position scoring out:
## offense is already the action half of a plan's score (see _score_plan's
## expected-damage arithmetic), so folding reach in here would count it
## twice. Position answers one question — what does standing here cost me
## — and _prepare_plan adds the DELTA between a plan's destination and
## where the unit already stands, so a plan that doesn't move contributes
## exactly 0.0 rather than being penalized for existing.
##
## Before this existed, every behavior that cared about position
## hand-rolled its own threat delta (MaintainAltitude did it three times,
## Flee twice) and each one competed against the others' arithmetic on an
## unstated scale. Now they only express WHERE they want to be, same
## division of labor AiBehavior's own header describes for abilities.
static func score_position(unit: Unit, position: Vector3) -> float:
	var key: Array = [unit.get_instance_id(), position]
	if _position_cache.has(key):
		return _position_cache[key]
	var value: float = -(sustained_incoming_threat(unit, position) + _forced_descent_cost(unit, position))
	_position_cache[key] = value
	return value


## What taking off costs when the unit can't afford to stay up once it
## gets there — the mirror of _forced_descent_cost, for the one case that
## function structurally cannot see.
##
## _forced_descent_cost reasons from unit.is_flying(), so a GROUNDED unit
## weighing a takeoff pays nothing for flight it cannot sustain: it isn't
## airborne yet, so there's no descent to anticipate. That let an Avian
## with a single FP spend it on Fly, reach three metres, and be dropped
## again on the very next turn for fall damage — all cost, no benefit,
## and obviously silly to anyone watching.
##
## Charges the fall the takeoff is buying, whenever the FP left AFTER
## paying for the ability can't cover even one turn aloft. Scored rather
## than forbidden, because the arithmetic already knows what flight is
## worth here: if being airborne genuinely saves more than the fall costs
## (a cornered unit escaping something lethal), it still wins, and the
## rest of the time it correctly doesn't bother.
static func _unsustainable_flight_cost(unit: Unit, plan: AiPlan, end_position: Vector3) -> float:
	if unit.is_flying() or plan.pure_reposition or not plan.ability:
		return 0.0

	var upkeep: int = FlightAiUtil.prospective_flight_upkeep(plan.ability)
	if upkeep <= 0:
		return 0.0

	var remaining: float = float(unit.get_pool(StatIds.FP)) - plan.ability.fp_cost
	var turns_aloft: float = remaining / float(upkeep)
	if turns_aloft >= KILL_HORIZON_TURNS:
		return 0.0

	var ground_y: float = _ground_y_at(unit, end_position)
	var descent: float = maxf(0.0, end_position.y - ground_y)

	var cost: float = 0.0
	var roll: Dictionary = UnitMovement.FLIGHT_RULES.fall_damage_for_descent(unit.counted_fall(descent))
	if roll.dice_count > 0:
		cost = DamageResolver.expected_injury(roll.dice_count, UnitMovement.FLIGHT_RULES.fall_dice_sides, roll.dice_bonus,
			unit, DamageResolver.WoundType.CRUSHING, 1.0, not UnitMovement.FLIGHT_RULES.fall_damage_reduced_by_dr)

	# And the safety it's buying is only rented. _apply_positional_value
	# has already credited this takeoff with escaping everything that
	# can't reach it up there — for the FULL horizon, because
	# score_position has no way to know the unit can't pay to stay. Give
	# back the share of that credit it hasn't actually earned, or a bird
	# with one FP happily buys three turns of safety it gets one turn of.
	var grounded_fraction: float = 1.0 - turns_aloft / KILL_HORIZON_TURNS
	cost += sustained_incoming_threat(
		unit, Vector3(end_position.x, ground_y, end_position.z)) * grounded_fraction
	return cost


## What being airborne at position really costs once you account for not
## being able to STAY there — the fall when the FP runs out, plus the time
## spent on the ground afterwards.
##
## This is the correction to a comparison the scorer was getting wrong in
## a way players would read as suicidal. Hovering scores as near-perfectly
## safe against grounded melee, standing scores as dangerous, so landing
## always looked like a downgrade and a flyer would sooner take a lethal
## fall than descend. But the two are not alternatives: a flyer that runs
## dry is dropped ON THE SPOT (FpDrainBehavior removes the status in
## place, routing through ForceLandOnExpireBehavior into Unit.land(false)
## and a full fall-damage roll). It ends up on exactly the ground it was
## refusing to land on, having paid extra for the privilege.
##
## So the ground's danger is not avoided by staying up — only DEFERRED,
## by however many turns the remaining FP buys. Charging the airborne
## position for the fall, plus the fraction of the horizon it will spend
## grounded anyway, makes the two options finally comparable:
##
##   land now  = ground threat
##   stay up   = fall damage + ground threat x (the horizon it can't cover)
##
## which leaves landing better by exactly the fall it avoids, except when
## the ground below is dangerous enough that buying time is worth taking
## the hit. That is the real tradeoff, and it now falls out of the
## arithmetic instead of needing a rule.
static func _forced_descent_cost(unit: Unit, position: Vector3) -> float:
	if not unit.is_flying():
		return 0.0
	var upkeep: int = FlightAiUtil.flight_upkeep(unit)
	if upkeep <= 0:
		return 0.0

	var turns_aloft: float = float(unit.get_pool(StatIds.FP)) / float(upkeep)
	if turns_aloft >= KILL_HORIZON_TURNS:
		return 0.0

	var ground_y: float = _ground_y_at(unit, position)
	var descent: float = maxf(0.0, position.y - ground_y)
	# Already at ground level: nothing to fall from, and the threat here is
	# what sustained_incoming_threat just measured — adding it again would
	# double-count and make every landing look worse than it is.
	if descent <= UnitMovement.FLIGHT_RULES.safe_fall_distance:
		return 0.0

	var cost: float = 0.0
	var roll: Dictionary = UnitMovement.FLIGHT_RULES.fall_damage_for_descent(unit.counted_fall(descent))
	if roll.dice_count > 0:
		cost = DamageResolver.expected_injury(roll.dice_count, UnitMovement.FLIGHT_RULES.fall_dice_sides, roll.dice_bonus,
			unit, DamageResolver.WoundType.CRUSHING, 1.0, not UnitMovement.FLIGHT_RULES.fall_damage_reduced_by_dr)

	var grounded_fraction: float = 1.0 - turns_aloft / KILL_HORIZON_TURNS
	cost += sustained_incoming_threat(unit, Vector3(position.x, ground_y, position.z)) * grounded_fraction
	return cost




## Height of whatever solid surface sits under position — same downward
## raycast Unit.land() uses to find where a descent actually ends (see
## UnitMovement.land's own header on why a raycast rather than a
## NavigationGrid lookup). Returns position.y when there's nothing below,
## so a flyer out over a void reads as zero descent rather than an
## infinite one: land() itself refuses to move in that case.
static func _ground_y_at(unit: Unit, position: Vector3) -> float:
	if not unit.is_inside_tree():
		return position.y

	var exclude: Array[RID] = []
	for other in UnitQuery.all_units_near(unit):
		# Skip anything already on its way out. A queue_free()d unit stays
		# in its group for the rest of the frame but its physics RID is
		# already gone, and handing a dangling RID to the physics server
		# takes the whole process down with a segfault rather than an
		# error — found by a unit dying on the turn before this ran.
		if not is_instance_valid(other) or not other.is_inside_tree():
			continue
		exclude.append(other.get_rid())

	var space_state := unit.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(position, position + Vector3.DOWN * 200.0)
	query.exclude = exclude
	# Its own space's floor: the pits' layers mean nothing outside them.
	var space: int = Space.of_point(position, unit)
	query.collision_mask = Space.solid(space) if space != Space.WORLD else 0xFFFFFFFF & ~PIT_LAYERS
	var result: Dictionary = space_state.intersect_ray(query)
	if result.is_empty():
		return position.y
	return result.position.y


## Chance that unit's ability lands on target — UnitCombat.hit_chance,
## the to-hit roll and the defender's Dodge as exact odds, so the AI
## prices an attack with the same numbers the roll and the player's
## readout use. The to-hit term DOES shift with altitude
## (AltitudeAdvantageBehavior caps at +4 — see
## altitude_advantage_behavior.gd), but that shift alone is second-order:
## against an already-likely-to-hit ranged attacker, +4 buys only a few
## points of probability, nowhere near enough to justify a takeoff's cost
## on its own. The decisive reason to fly is captured separately, in
## incoming_threat() above — melee-only hostiles simply can't reach a
## unit that isn't on the ground.
static func _chance_to_hit(unit: Unit, target, ability: Ability) -> float:
	return unit.hit_chance(target, ability)


## The point a unit trying to act on target with ability should move to:
## just inside ability's range of target (see AbilityTargeting.
## approach_range — polymorphic, so this doesn't need to know which
## targeting subclass it's dealing with), not target's exact position
## (walking onto the same point another unit occupies is exactly what
## causes units to get physically stuck against each other).
##
## Lives here rather than on CombatAI (which used to own this) so every
## flight AI behavior (MaintainAltitude, FlyToCloseGap, ...) and this
## file's own reach-resolution can call it without CombatAI needing to
## depend on AiScorer at all — CombatAI already depends on AiScorer the
## other direction (for best_plan itself), and GDScript resolves a
## script's class_name dependencies eagerly, so a two-way dependency
## between an autoload script and a class it needs during its OWN
## bootstrap (see combat_ai.gd's registration as the "CombatAI"
## singleton) is a genuine load-order cycle, not just an style
## preference — confirmed by a real "Identifier not declared" parse
## error the first time this lived on CombatAI instead.
static func standoff_goal(unit: Unit, target: Unit, ability: Ability) -> Vector3:
	var to_target: Vector3 = target.global_position - unit.global_position
	if Space.of(unit) != Space.of(target) and not unit.is_flying():
		to_target.y = 0.0 # beside the target on its own ground, not on the slant through the wall
	var distance: float = to_target.length()
	if distance <= 0.001:
		return unit.global_position

	var direction: Vector3 = to_target / distance
	var ability_range: float = ability.targeting.approach_range() if ability.targeting else 0.0
	# Center-to-center distance at which this unit's *edge* sits exactly
	# at ability_range from the edge of target's column (Unit.edge_distance_to
	# also counts its hit capsules - a tail - so this stops short of where
	# the real check would already pass, never past it).
	# The margin must exceed arrival_tolerance, not just be some small
	# constant — Unit's movement considers itself "arrived" (i.e. moves
	# no further) once within arrival_tolerance of the destination, so a
	# smaller margin lets it legitimately stop just outside range on the
	# very first approach, with no further progress possible on retry
	# (any remaining gap smaller than arrival_tolerance also counts as
	# "already arrived," so it would never move that last bit either).
	var margin: float = unit.arrival_tolerance + 0.05
	var standoff: float = max(ability_range + unit.radius + target.radius - margin, 0.05)
	return target.global_position - direction * standoff
