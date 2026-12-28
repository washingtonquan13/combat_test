class_name UnitCombat
extends RefCounted
## Owns ability resolution and damage-taking logic for ONE unit. Owned
## by that Unit (see Unit._combat), same pattern as StatusManager/
## UnitActionState/UnitFacing/UnitSelection/UnitMovement.
##
## Owns NO data fields at all — every stat this touches (read through
## Unit.get_stat()/get_pool(), abilities, ...) stays on Unit, same editor-safety reasoning as every
## previous component's exports. This is purely the LOGIC that resolves
## against those fields through the owner reference — same shape as
## UnitFacing, which also owns nothing of its own.
##
## use_ability()/take_damage() reach back into Unit for cross-cutting
## coordination rather than touching other components directly —
## _owner.snap_face_point() (facing), _owner.notify_status_of_damage()
## (status), _owner.handle_death() (death cleanup, owned by UnitDeath) —
## components talk to their owner, never to each other, same rule
## UnitMovement's notify_movement_idle_check() established.

var _owner: Unit

## Applied to the attacker on a critical-failure to-hit roll — see
## roll_vs()'s critical_failure detection and use_ability()'s miss
## branch below. default_duration=2, not 1: StatusManager.
## tick_turn_start() fires (and decrements) at the START of the owning
## unit's own turn, before that turn's actions are available, so a
## duration-1 status applied mid-turn would already be ticked to 0 and
## removed before the attacker could ever act under it. 2 survives the
## attacker's own next turn (ticks 2->1, stays active) and expires at
## the start of the turn after that (ticks 1->0). A path, loaded when
## used, not a preload: the status's StatusBehavior script reaches
## Unit -> Character -> CharacterCombatMath -> UnitCombat while it
## compiles, so a preload here closes a cycle and the .tres fails.
const CRIT_FAIL_PENALTY_PATH := "res://data/statuses/crit_fail_penalty.tres"
## How long a use waits for its cast animation to release (see
## AbilityAction.release) before releasing anyway: a unit with no
## UnitAnimator, or a sequence held on an EXTERNAL phase. The animator
## otherwise releases by the end of the sequence at the latest.
const RELEASE_TIMEOUT: float = 3.0

## General ranged high-ground rule — a live position comparison for
## THIS attack, not a persistent condition on either unit, so it's
## applied directly here rather than through StatusManager's per-status
## aggregation the way Prone/Bless/etc. are. See AltitudeAdvantageBehavior's
## own header for why it used to be Flying-status-only and no longer is.
const PICK_UP: Ability = preload("res://data/abilities/pick_up.tres")

## Multiples of HP below zero at which a unit on the downed rule is dead
## outright, no roll — GURPS's -5x HP.
const DEATH_DEPTH: int = 5

const ALTITUDE_ADVANTAGE: AltitudeAdvantageBehavior = preload("res://data/altitude_advantage.tres")

## Toggles every unit has, whatever its own abilities list: where to aim
## (hit_location_for). The hotbar shows them beside Common's abilities,
## and the AI picks among them per attack (AiScorer._score_plan).
const AIM_TOGGLES: Array[Ability] = [
	preload("res://data/abilities/target_vitals.tres"),
	preload("res://data/abilities/target_head.tres"),
]

## Deceptive Attack (B369): at level N, -2N to the attacker's skill
## and -N to the defender's Dodge, Parry or Block. Every unit has it,
## like the aim toggles, and it goes with any of them.
const DECEPTIVE_ATTACK: Ability = preload("res://data/abilities/deceptive_attack.tres")

## GURPS off-hand attack penalty (B417). No Ambidexterity here.
const OFF_HAND_PENALTY: int = -4
## See attack_hits().
var _hits: int = 1


## GURPS ST-based swing/thrust damage: the Basic Set damage table (B16)
## as a formula, for any ST. Ported from GCS's BasicSet progression
## (github.com/richardwilkes/gcs, model/gurps/enums/progression), which
## matches the table through ST 100 and the book's +1d per 10 ST past it.
##
## Damage climbs a ladder of quarter-dice — 1d-1, 1d, 1d+1, 1d+2, 2d-1 —
## and ST climbs it more slowly the higher it goes: swing a step per ST
## to 27, then roughly a step per 2 ST; thrust a step per 2 ST to 50;
## both slower again past that. The odd constants in _damage_dice are
## those breakpoints. Below 1 die the table never drops to 0d: it keeps
## stacking a penalty on a single d6 (thrust 1d-6 at ST 1).
##
## Lives on the unit, not on StDamageEffect or GearDamageEffect: it is
## this unit's own ST-derived capability, and the character sheet reads
## it too.
enum DamageType { SWING, THRUST }


func _init(owner: Unit) -> void:
	_owner = owner


const HAND_SLOTS: Array[EquipSlot.Slot] = EquipSlot.HAND_SLOTS


## The sheet numbers this body rolls against: see CharacterCombatMath.
func _math() -> CharacterCombatMath:
	return _owner.character.combat_math()


## Standing still this turn is the aim (CharacterCombatMath._aim_bonus);
## out of combat, always aimed.
func _is_aimed() -> bool:
	return not (_owner.in_combat() and _owner.move_remaining < _owner.move_per_turn() - 0.001)


## Whichever ability would fire if `acting_unit` left-clicks this unit
## right now, or null if the click should fall through to normal
## selection instead — called by ClickRouter.click_unit, through
## Unit.click_ability_for.
## Lives on the CLICKED unit's _combat (answering "if acting_unit clicked
## ME, what fires") rather than the acting unit's, matching the existing
## defender-perspective shape incoming_attack_to_hit_modifier() already
## uses, and avoiding a cross-unit forward acting_unit._combat couldn't
## otherwise reach.
##
## Which clicks count depends on the resolved ability's own targeting: an
## ordinary (non-ally) ability only fires on a HOSTILE click; one with
## AbilityTargeting.requires_ally set (a heal, a buff) only fires on a
## click on the SAME faction instead — see
## AbilityTargeting.requires_ally_target's doc comment for why this is a
## flag there rather than a separate targeting subclass. Resolving the
## ability before checking hostility (rather than after) is what makes
## that possible — the routing decision depends on which ability would
## actually be used, not a fixed rule.
##
## A Downed ally takes priority over all of that: clicking one with
## nothing armed picks it up (PICK_UP).
func resolve_click_ability(acting_unit: Unit) -> Ability:
	if not AbilityManager.armed_ability and _owner.is_downed() 			and acting_unit != _owner and not acting_unit.is_hostile_to(_owner):
		return PICK_UP
	var ability: Ability = AbilityManager.armed_ability if AbilityManager.armed_ability else acting_unit.default_ability()
	if not ability:
		return null
	if ability.targeting and ability.targeting.any_unit:
		return ability
	var wants_ally: bool = ability.targeting and ability.targeting.requires_ally_target()
	if wants_ally:
		return ability if not acting_unit.is_hostile_to(_owner) else null
	# Non-ally abilities (ordinary attacks) are routable at anyone who
	# isn't your own side — a neutral or allied-faction unit is a valid
	# target, not just an already-hostile one. See
	## AttackInteraction.is_available()'s own identical rule (right-click
	## menu) and FactionRelations/_maybe_trigger_combat below (what
	## actually happens the instant the attack lands).
	return ability if not _owner.is_player_controlled() else null


## Resolves using ability against target. Range/LoS rules come from
## ability.targeting; what happens on a hit comes from ability.effects
## (see those classes' doc comments) — this method's job is purely turn
## state (the once-per-turn attack action) and the single to-hit roll
## that gates ALL of an ability's effects together, not per-effect
## resolution. A miss still spends the action if the ability uses one,
## same as before: the attempt itself is what's spent, not the hit.
##
## Rejects outright (busy=true in the result, nothing else evaluated) if
## this unit already has something in flight — movement, or a previous
## ability's async effect (e.g. mid-Jump-animation) still resolving —
## OR if a status effect (Sleep, Stun, ...) prevents it from acting at
## all this turn. Both share the same "busy" result key rather than
## separate flags, since from every existing caller's perspective
## (CombatAI, click routing) they mean the same thing: nothing happened,
## try something else or end the turn.
##
## Returns a result dict for logging/UI:
## { in_range, invalid_target, already_acted, busy, hit, damage, to_hit, effects, ability }
## damage is the SUM of every effect's own "damage" key, for convenience
## — usually zero or one DamageEffect, but this doesn't assume that; see
## effects for the individual per-effect results if more detail is
## needed than the aggregate.
##
## Every roll is made up front, in the same frame (see _decide and
## AbilityAction): to-hit, defense and each effect's dice. Then
## ability_use_started fires with the decided action on
## Unit.current_action, for animation/VFX to show. If ability.timing is
## assigned and its waits_for_impact is set, a hit's effects land on
## Unit.notify_impact() or the timeout, whichever comes first — a
## target freed or killed meanwhile takes nothing ("target_lost"). Most
## abilities have no AbilityTiming at all (see that class), in which
## case effects apply immediately. ability_used (the final result)
## fires once, from _finish, on every path — hit, miss or lost target.
func use_ability(ability: Ability, target) -> Dictionary:
	# A toggle cast that is on (Fly while flying) switches off instead:
	# everything below, costs included, is the off form's.
	ability = ability.form_for(_owner)
	var result := {
		"attacker": _owner,
		"target": target,
		"ability": ability,
		# can_act(), the STRICT form, which still counts walking: a unit
		# mid-path cannot also swing. Only being ORDERED is permissive
		# while moving (see UnitActionState.can_be_commanded).
		"busy": not _owner.can_act(),
		"invalid_target": false,
		"in_range": false,
		"already_acted": false,
		"cant_afford_move_cost": false,
		"cant_afford_fp_cost": false,
		"hit": false,
		"damage": 0,
		"effects": [],
	}

	if result.busy:
		return result

	# Turn order, as a hard precondition rather than a UI convention.
	#
	# There was no check here at all: out-of-turn use was prevented only
	# because the hotbar never showed a non-current unit's abilities. Now
	# that the bar follows the SELECTION, that accident is gone and this
	# has to be real — and it should have been anyway, since every AI
	# attack comes through this same path and nothing else was stopping a
	# misbehaving caller from acting out of turn.
	#
	# Only binding on a unit actually IN a fight, the same way move_to()
	# treats it: standing outside a battle means acting freely while it
	# rages.
	if _owner.in_combat() and not _owner.is_my_turn():
		result["busy"] = true
		return result

	# A structural mismatch, independent of range or turn economy — an
	# ally-only ability (heal.tres/cure.tres/bless.tres, anything with
	# AbilityTargeting.requires_ally set) aimed at a hostile target can
	# never be legal, so it's rejected here rather than in is_in_range's
	# geometry check. This is what actually stops a misconfigured
	# AiBehavior (see systems/ai_system) — or any other future caller —
	# from healing an enemy: previously requires_ally_target() was only
	# ever checked in resolve_click_ability(), the PLAYER's click-routing
	# path, never here in the resolution path CombatAI also calls.
	# Deliberately one-directional: an ordinary (non-ally) ability aimed
	# at an ally is NOT rejected — that targeting is hostility-agnostic
	# by design already (see AbilityTargeting.requires_ally's own doc
	# comment; friendly-fire-capable AoE already relies on this).
	if ability.targeting and ability.targeting.requires_ally_target() and not ability.targeting.any_unit 			and target is Unit and _owner.is_hostile_to(target):
		result["invalid_target"] = true
		return result
	# A prop only takes what can hurt it (Breakable.hurt_by): a heal or a
	# shove on a crate would spend the action and do nothing.
	if target is Breakable and not Breakable.hurt_by(ability):
		result["invalid_target"] = true
		return result
	# A Hidden unit is no hostile's to single out (the Hide action, see
	# Unit.can_target_hostile); an area still catches it.
	if target is Unit and target != _owner and not _owner.can_target_hostile(target) and _owner.is_hostile_to(target):
		result["invalid_target"] = true
		return result

	result["in_range"] = ability.is_in_range(_owner, target)
	result["already_acted"] = ability.attack_action_spent_by(_owner)
	# Hard precondition, not a clamp — same pattern Ladder.required_move
	# already uses (see Ability.move_cost's own header): an ability with a
	# flat move_cost either fully executes or is refused outright, never
	# "half cast." Out of combat, budget is effectively unlimited (same
	# convention UnitMovement.move_to() uses), so this only ever applies
	# mid-combat.
	result["cant_afford_move_cost"] = _owner.in_combat() and ability.move_cost > 0.0 and _owner.move_remaining < ability.move_cost
	# NOT wrapped in CombatManager.in_combat, unlike move_cost above — FP
	# is a persistent resource that exists whether or not a fight is
	# happening (move_remaining is meaningless out of combat; the FP pool
	# isn't), so casting an FP-costing ability outside combat still has
	# to be affordable. See Ability.fp_cost's own header.
	result["cant_afford_fp_cost"] = ability.fp_cost > 0.0 and _owner.get_pool(StatIds.FP) < ability.fp_cost
	result["out_of_ammo"] = ability.out_of_ammo(_owner)

	if result.already_acted:
		return result

	if not result.in_range:
		return result

	if result.cant_afford_move_cost:
		return result

	if result.cant_afford_fp_cost:
		return result

	if result.out_of_ammo:
		return result

	# Weapon sets, at the one choke point player, AI and click-to-attack
	# all pass: an attack from the other set swaps to it, free, and any
	# weapon attack draws. After every refusal above, so a use that never
	# happens swaps nothing.
	var weapon_set: int = _math().weapon_set_of(ability)
	if weapon_set != -1:
		_owner.set_active_weapon_set(weapon_set)

	if _owner.in_combat() and ability.uses_attack_action:
		_owner.spend_action(ability)

	if _owner.in_combat() and ability.move_cost > 0.0:
		_owner.spend_move(ability.move_cost)

	if ability.fp_cost > 0.0:
		_owner.set_pool(StatIds.FP, maxi(_owner.get_pool(StatIds.FP) - int(ability.fp_cost), 0))

	# Face the target the instant the action is confirmed to happen, not
	# gradually — this is what gives CombatAI-driven attacks correct
	# facing too (AI never goes through mouse-hover aiming at all), and
	# covers Jump's facing for free (target is the landing point, so
	# facing it here IS facing the jump direction — no separate rotation
	# logic needed in MoveCasterEffect itself).
	if target is LineTarget:
		_owner.snap_face_point(target.centre())
	elif target is Breakable:
		_owner.snap_face_point(target.aim_point())
	elif target is Vector3 or target is Unit:
		_owner.snap_face_point(target if target is Vector3 else target.global_position)

	# Everything is decided here, in this frame, before anyone sees it:
	# to-hit, defense, and every effect's dice (see AbilityAction).
	# Presentation only shows what was decided.
	var action := AbilityAction.new(_owner, target, ability, result)
	_decide(action)
	# What the use spends of its own goes now, hit or miss (a thrown
	# item leaves the bag).
	ability.launched(action)
	# Each status decides whether this use ends it (InvisibleBehavior's
	# ends_on_action): after the rolls,
	# so the attack that breaks it still has its edge, and before the
	# effects land, so a cast that puts it on is not what takes it off.
	_owner.notify_status_of_ability(ability)
	_owner.current_action = action
	# The cast_vfx starts on the release (Unit.cast_released), which the
	# cast animation marks — see UnitAnimator.
	action.release_after(_owner.get_tree(), RELEASE_TIMEOUT)
	_owner.ability_use_started.emit(_owner, target, ability)

	var waits: bool = ability.timing and ability.timing.waits_for_impact
	var tree := _owner.get_tree()
	# Named now, for the log: the target can be freed while a shot flies
	# (a crate the first round broke), and a freed object can't be asked
	# what it is.
	var who: String = _log_target_desc(target)
	var at_unit: bool = target is Unit

	if not action.hit:
		# A miss is shown too: the shot flies, and the defender answers
		# when it arrives.
		if waits:
			_owner.begin_busy()
			await action.wait_for_impact(tree, ability.timing.impact_timeout)
		var to_hit: Dictionary = result.get("to_hit", {})
		if not to_hit.get("success", true):
			SystemLog.print(_miss_log_line(who, ability))
			if to_hit.critical_failure:
				_owner.apply_status(load(CRIT_FAIL_PENALTY_PATH))
		else:
			SystemLog.print(_defense_log_line(who, ability, result.defense.kind))
			if is_instance_valid(target) and target is Unit and target.is_alive():
				target.defended.emit(target, result.defense.kind)
		if waits:
			_owner.end_busy()
		_finish(action)
		return result

	# One hit per impact when the ability waits — rapid fire's rounds
	# land as each arrives — or all at once when it doesn't.
	var hits: int = result.get("hits", 1) if waits else 1
	var effect_data: Dictionary = {}
	if waits:
		_owner.begin_busy()
	for n in hits:
		if waits:
			await action.wait_for_impact(tree, ability.timing.impact_timeout, n + 1)
		# The wait is the one stretch where the world moves on without
		# this attack: a unit target freed or killed meanwhile takes
		# nothing more. A LineTarget is an object too, but never a unit.
		if typeof(target) == TYPE_OBJECT and (not is_instance_valid(target) or ((target is Unit or target is Breakable) and not target.is_alive())):
			if n == 0:
				result["target_lost"] = true
			break
		var landed: Dictionary = _apply_effects(action, n if waits else -1)
		effect_data = landed if n == 0 else _merged_effects(effect_data, landed)
	# Busy until the effects have applied, so one that holds the unit
	# busy itself (MoveCasterEffect's jump) takes over without a gap —
	# a became_idle in between would read as the jump having landed.
	if waits:
		_owner.end_busy()
	if result.get("target_lost", false):
		_finish(action)
		return result
	result["effects"] = effect_data.effects
	result["damage"] = effect_data.damage

	if effect_data.damage > 0:
		SystemLog.print(_hit_log_line(who, at_unit, ability))
	else:
		SystemLog.print(_use_log_line(who, ability))

	_finish(action)
	return result


## Rolls to hit and to defend and resolves every effect's dice, filling
## action and its result. Touches nothing but the rounds fired and the
## defense spent — both are spent the moment the attack is made.
func _decide(action: AbilityAction) -> void:
	var ability: Ability = action.ability
	var target = action.target
	var result: Dictionary = action.result

	# Rounds leave the magazine whether or not they hit.
	var gear: GearDamageEffect = CharacterCombatMath.gear_effect(ability)
	var row: AttackRow = gear.row_for(_owner.character) if gear else null
	var shots: int = row.rof if row else 1
	var item: ItemInstance = _math().item_holding(row, ability) if row else null
	if item:
		shots = item.gear.fire(shots)
	action.shots = maxi(shots, 1)
	action.location = _owner.hit_location_for(ability) if target is Unit else null
	_hits = 1

	# A swing or shot at the ground (AbilityTargeting.aims_at_ground) has
	# nothing to miss: it lands where it was aimed, as in BG3.
	if ability.requires_to_hit and not target is Vector3:
		# The DEFENDER's active statuses (Prone, etc.) can modify how
		# easy THEY are to hit — summed onto the attacker's own skill
		# before rolling, so e.g. Prone's melee bonus/ranged penalty
		# applies regardless of which ability is being used against them.
		# The ATTACKER's own active statuses (Bless, etc.) modify the
		# same target number from the other side — see
		# StatusBehavior.modify_outgoing_attack_to_hit. See _roll_to_hit
		# for the actual target-number math.
		var to_hit := _roll_to_hit(target, ability)
		result["to_hit"] = to_hit
		# Rapid fire (B373): one hit, plus one per full Rcl of margin,
		# up to the shots fired.
		if row and shots > 1 and to_hit.success:
			_hits = mini(shots, 1 + maxi(int(to_hit.margin), 0) / maxi(row.recoil, 1))
		if not to_hit.success:
			return
		# Every hit but a critical one meets the defender's best defense
		# before anything lands — see best_defense.
		var defense: Dictionary = {} if to_hit.critical_success or not target is Unit \
			else defense_against(target, ability)
		if not defense.is_empty():
			target.spend_defense(defense.kind)
			var roll := SuccessRoll.roll_vs(defense.target)
			result["defense"] = defense.merged(roll)
			# A defense stops one hit, plus one per point it made it by
			# (B375) — against a single shot, the whole attack.
			if roll.success:
				_hits -= 1 + maxi(int(roll.margin), 0)
			if _hits <= 0:
				return

	result["hit"] = true
	result["hits"] = _hits
	action.hit = true
	# Abilities with requires_to_hit=false never populate "to_hit" above,
	# so they correctly never critical-hit — there's no roll for a crit
	# to attach to (see this project's ability-by-ability scope check:
	# only the two GearDamageEffect basic attacks currently roll to-hit
	# at all).
	action.is_critical = result.get("to_hit", {}).get("critical_success", false)
	for effect in ability.effects:
		action.plans.append(effect.resolve(_owner, target, ability, action.is_critical))


## Announces the outcome and lets go of the action — every use of an
## ability ends here, hit, miss or lost target.
func _finish(action: AbilityAction) -> void:
	# An attack or a cast from Hidden lands with Hidden's +4 (rolled before
	# this), then gives the unit away. Hide itself doesn't.
	var ability: Ability = action.result.get("ability")
	if _owner.is_hidden() and ability and ability.uses_attack_action and not ability.hides():
		DetectionManager.reveal(_owner)
	_owner.ability_used.emit(_owner, action.target, action.result)
	if not action.result.get("target_lost", false):
		_maybe_trigger_combat(action.target)
	action.finish()
	if _owner.current_action == action:
		_owner.current_action = null

## Attacker's to-hit target number against target for ability — own
## skill plus outgoing modifiers, defender's incoming modifiers and
## altitude advantage if target is a Unit. The one place that sum is
## built: the roll, the AI's expected damage and the player's hit-chance
## readout all start here.
func to_hit_target(target, ability: Ability) -> int:
	var number: int = _math().base_to_hit(ability, _is_aimed())
	number += _owner.outgoing_attack_to_hit_modifier(target, ability)
	if target is Unit:
		number += floori(target.get_stat(StatIds.SM))
		number += target.incoming_attack_to_hit_modifier(_owner, ability)
		number += ALTITUDE_ADVANTAGE.modify_incoming_attack_to_hit(target, _owner, ability)
		var location: HitLocation = _math().hit_location_for(ability)
		if location:
			number += location.to_hit_penalty
		if ability.requires_to_hit:
			number -= 2 * _math().deceptive_level()
		var gear: GearDamageEffect = CharacterCombatMath.gear_effect(ability)
		var ranged: bool = ability.targeting is RangedEnemyTargeting
		var weapon: bool = gear != null and gear.row_for(_owner.character).kind == AttackRow.Kind.RANGED
		if weapon:
			ranged = true
			number += range_penalty(_owner.edge_distance_to(target))
		if ranged:
			# A wall it shoots through deflects the shot (Wall of Water: a
			# weapon's only, not a spell's).
			number += SurfaceManager.ranged_penalty_between(_owner, LineOfSight.shot_from(_owner),
					LineOfSight.shot_to(target, _owner, 1, _owner.hit_location_for(ability)), weapon)
	elif target is Breakable:
		# An object has no SM or statuses of its own; a shot at it still
		# takes the range and anything it is fired through. (No GURPS bonus
		# for its standing still: it has no defense, which is the bonus.)
		var gear: GearDamageEffect = CharacterCombatMath.gear_effect(ability)
		var ranged: bool = ability.targeting is RangedEnemyTargeting
		var weapon: bool = gear != null and gear.row_for(_owner.character).kind == AttackRow.Kind.RANGED
		if weapon:
			ranged = true
			number += range_penalty(target.gap_from(_owner))
		if ranged:
			number += SurfaceManager.ranged_penalty_between(_owner, LineOfSight.shot_from(_owner), LineOfSight.shot_to(target, _owner), weapon)
	return number


## B550's speed/range column for distance alone, in metres as yards: 0
## out to 2, -1 at 3, -2 at 5, -3 at 7, -4 at 10, -5 at 15, -6 at 20, and
## on by the same 1-1.5-2-3-5-7 steps. A distance past a step takes the
## next one.
static func range_penalty(distance: float) -> int:
	var penalty: int = 0
	var step: float = 2.0
	var mantissas: Array[float] = [2.0, 3.0, 5.0, 7.0, 10.0, 15.0]
	var i: int = 0
	var scale: float = 1.0
	while distance > step + 0.001:
		penalty -= 1
		i += 1
		if i == mantissas.size():
			i = 0
			scale *= 10.0
		step = mantissas[i] * scale
	return penalty


## How many hits the attack being resolved landed — more than one only
## for rapid fire. GearDamageEffect rolls each against DR on its own.
func attack_hits() -> int:
	return _hits


## Pure computation; use_ability() still owns deciding what a miss DOES
## (crit-fail status, log, signal, early return).
func _roll_to_hit(target, ability: Ability) -> Dictionary:
	return SuccessRoll.roll_vs(to_hit_target(target, ability))


## Chance, 0..1, that ability lands on target: the to-hit roll, then the
## defender's best defense against every hit but a critical one. Exactly
## what use_ability() rolls, as odds — an ability that does not roll to
## hit always lands.
func hit_chance(target, ability: Ability) -> float:
	if not ability.requires_to_hit:
		return 1.0
	var attack: Dictionary = SuccessRoll.chances(to_hit_target(target, ability))
	var defense: Dictionary = defense_against(target, ability) if target is Unit else {}
	if defense.is_empty():
		return attack.success
	var defended: float = SuccessRoll.chances(defense.target).success
	return attack.critical_success + (attack.success - attack.critical_success) * (1.0 - defended)


## target's best defense against ability from this unit, as it rolls
## it: less Deceptive Attack's level.
func defense_against(target: Unit, ability: Ability) -> Dictionary:
	var defense: Dictionary = target.best_defense(_owner, ability)
	if not defense.is_empty():
		defense.target -= _math().deceptive_level()
	return defense


## Whether this unit defends at all. A Downed unit is on the ground, and
## one whose status stops its turn (Sleep, Stun, ...) cannot react
## either.
func can_dodge() -> bool:
	return _owner.is_alive() and not _owner.is_downed() and not _owner.status_prevents_turn()


# --- Active defenses (B374-376) ---------------------------------------
# One defense per attack, the highest this unit has right now. Dodge has
# no limit. Parry is 3 + half Basic Attack, -4 for each parry already
# made; Block the same number, once, and only with a shield in hand. Both
# limits run until this unit's own next turn (reset_defenses).


var parries: int = 0
var blocked: bool = false


func reset_defenses() -> void:
	parries = 0
	blocked = false


## The defense this unit would roll against ability from attacker:
## {kind: &"dodge"/&"parry"/&"block", target: int}, or {} when it cannot
## defend. The highest target wins; a tie goes to Dodge, then Parry, which
## leave Block for later. Parry is melee only: nothing here is thrown.
func best_defense(attacker: Unit, ability: Ability) -> Dictionary:
	if not can_dodge():
		return {}
	var best: Dictionary = {"kind": &"dodge", "target": _math().dodge_target()}
	if ability.targeting is MeleeEnemyTargeting and _math().parry_target(attacker.character if attacker else null, parries) > best.target:
		best = {"kind": &"parry", "target": _math().parry_target(attacker.character if attacker else null, parries)}
	if not blocked and _math().holds_shield() and _math().block_target() > best.target:
		best = {"kind": &"block", "target": _math().block_target()}
	return best


## Counts a defense against its limit — attempted, not only succeeded.
func spend_defense(kind: StringName) -> void:
	if kind == &"parry":
		parries += 1
	elif kind == &"block":
		blocked = true


## Whether this unit shrugs off status as it lands, by a roll against
## the stat the status names (StatusEffect.resisted_by). Asleep or Downed
## still rolls: resisting is the body or the mind, not a reaction.
func resists(status: StatusEffect, source: Unit) -> bool:
	if not _rolls_to_resist(status, source):
		return false
	var roll: Dictionary = SuccessRoll.roll_vs(resistance_target(status))
	if roll.success:
		SystemLog.print(_resist_log_line(status))
	return roll.success


## The chance status lands on this unit from source, 0..1 — the same
## odds resists() rolls, for the readout.
func status_land_chance(status: StatusEffect, source: Unit) -> float:
	if _owner.ignores_status(status):
		return 0.0
	if not _rolls_to_resist(status, source):
		return 1.0
	return 1.0 - SuccessRoll.chances(resistance_target(status)).success


func resistance_target(status: StatusEffect) -> int:
	return floori(_owner.get_stat(status.resisted_by)) + status.resistance_modifier


## Nothing to roll for a status that names no stat, or one from this
## unit itself or an ally: a willing target never resists. No source at
## all (a surface) is rolled against like a hostile one.
func _rolls_to_resist(status: StatusEffect, source: Unit) -> bool:
	if status.resisted_by == &"":
		return false
	return source == null or not is_instance_valid(source) or source.is_hostile_to(_owner)


## Lands every one of the action's effects in order, each from the plan
## it resolved in _decide, aggregating each effect's own "damage" key
## into one total — usually zero or one DamageEffect, but this doesn't
## assume that; see effects for the individual per-effect results if
## more detail is needed than the aggregate.
## `hit` -1 commits every effect whole. Otherwise only that hit lands:
## a GearDamageEffect's `hit`th injury (GearDamageEffect.hit_plan), and
## every other effect once, with the first hit.
func _apply_effects(action: AbilityAction, hit: int = -1) -> Dictionary:
	var effect_results: Array = []
	var total_damage: int = 0
	var effects: Array = action.ability.effects
	# Not a ternary: its `[]` would be an untyped Array, refused here.
	var reached: Array[Breakable] = []
	var element: Surface.Element = action.ability.element
	if hit <= 0:
		reached = _element_reaches(action)
	for prop in reached:
		prop.element_reaching(element, _owner)
	for i in effects.size():
		var plan: Dictionary = action.plans[i]
		if hit >= 0 and effects[i] is GearDamageEffect:
			plan = GearDamageEffect.hit_plan(plan, hit)
		elif hit > 0:
			effect_results.append({})
			continue
		var effect_result: Dictionary = effects[i].commit(_owner, action.target, action.ability, action.is_critical, plan)
		effect_results.append(effect_result)
		if effect_result.has("damage"):
			total_damage += effect_result["damage"]
	if hit <= 0:
		_touch_ground(action)
	for prop in reached:
		if is_instance_valid(prop):
			prop.element_reached(element, _owner)
	return {"effects": effect_results, "damage": total_damage}


## The props an attack of an element that landed reaches: the one it
## struck, or those its area caught. Told before its damage
## (Breakable.element_reaching: fire heats, so one it breaks goes off; an
## absorbed element does no harm) and after (element_reached: an explosive
## one left standing is set off, a Hydrosphere answers with its wave).
func _element_reaches(action: AbilityAction) -> Array[Breakable]:
	var found: Array[Breakable] = []
	# Read at impact: the caster may have left the tree during the flight.
	if action.ability.element == Surface.Element.NONE or not _owner.is_inside_tree():
		return found
	var target = action.target
	if typeof(target) == TYPE_OBJECT and not is_instance_valid(target):
		return found
	if target is Breakable:
		if target.is_alive():
			found.append(target)
	elif not target is Unit and action.ability.targeting:
		found = action.ability.targeting.breakables_caught(_owner, target)
	return found


## An attack of an element (Ability.element) that landed: what's on the
## ground where it hit reacts to it (SurfaceManager.touch) — unless it
## lays a surface of that element itself, whose own landing already does -
## directly, or as what its surface leaves behind (Wall of Fire's wall lays
## fire under it).
func _touch_ground(action: AbilityAction) -> void:
	var ability: Ability = action.ability
	if ability.element == Surface.Element.NONE or AbilityRunner.lays_own_element(ability):
		return
	var target = action.target
	if typeof(target) == TYPE_OBJECT and not is_instance_valid(target):
		return
	SurfaceManager.touch(ability.element, ability, _owner, target)


## Two _apply_effects results as one: damage summed, per effect too.
static func _merged_effects(a: Dictionary, b: Dictionary) -> Dictionary:
	var effects: Array = []
	for i in a.effects.size():
		var merged: Dictionary = a.effects[i].duplicate()
		var more: Dictionary = b.effects[i] if i < b.effects.size() else {}
		for key in ["damage", "raw_damage"]:
			if more.has(key):
				merged[key] = merged.get(key, 0) + more[key]
		effects.append(merged)
	return {"effects": effects, "damage": a.damage + b.damage}

## Starts real combat if this was an out-of-combat hostile act against a
## living Unit — miss or hit, doesn't matter, an attempted attack is still
## aggression. No-op for point/ground-targeted abilities (target isn't a
## Unit) — AoE/ground-targeted hostile abilities deliberately don't
## trigger combat yet; see CombatManager.start_combat_from_hostile_act.
func _maybe_trigger_combat(target) -> void:
	# THIS unit, not the world. Another fight running somewhere else is no
	# reason for an attack over here not to start its own.
	if _owner.in_combat():
		return
	# A prop broken mid-swing is freed by now; `is` on it would error.
	if typeof(target) == TYPE_OBJECT and not is_instance_valid(target):
		return
	if not target is Unit or not target.is_alive():
		return
	if not _owner.is_hostile_to(target):
		# Not already hostile — but the attack just happened regardless,
		# so it's a provocation: escalate the two FACTIONS to temporary
		# hostility (see FactionRelations), then re-check. Without the
		# re-check, combat would never actually start against a freshly-
		# provoked target, since the base relation is still non-hostile
		# at this exact instant.
		_owner.attacked_non_hostile_unit.emit(_owner, target)
		FactionRelations.escalate_to_temporary_hostile(_owner.faction, target.faction)
		if not _owner.is_hostile_to(target):
			return
	CombatManager.start_combat_from_hostile_act(_owner, target)


## Describes an ability's target for log messages — a Unit gets its
## colored name, a Vector3 (ground/area targeting) gets a generic label,
## since there's no "name" to show for a point in space.
func _log_target_desc(target) -> String:
	if target is Breakable:
		return "the %s" % target.display_name.to_lower()
	return LogFormat.unit_name(target) if target is Unit else "the target area"


func _miss_log_line(who: String, ability: Ability) -> String:
	return "%s [i]misses[/i] %s with %s." % [LogFormat.unit_name(_owner), who, ability.ability_name]


const _DEFENSE_VERBS: Dictionary = {&"dodge": "dodges", &"parry": "parries", &"block": "blocks"}


func _defense_log_line(who: String, ability: Ability, kind: StringName) -> String:
	return "%s [i]%s[/i] %s's %s." % [who, _DEFENSE_VERBS[kind], LogFormat.unit_name(_owner), ability.ability_name]


func _resist_log_line(status: StatusEffect) -> String:
	return "%s [i]resists[/i] %s." % [LogFormat.unit_name(_owner), status.status_name]


func _hit_log_line(who: String, at_unit: bool, ability: Ability) -> String:
	var location: HitLocation = _math().hit_location_for(ability) if at_unit else null
	if location:
		return "%s hits %s in the %s with %s." % [LogFormat.unit_name(_owner), who, location.display_name.to_lower(), ability.ability_name]
	return "%s hits %s with %s." % [LogFormat.unit_name(_owner), who, ability.ability_name]


func _use_log_line(who: String, ability: Ability) -> String:
	return "%s uses %s on %s." % [LogFormat.unit_name(_owner), ability.ability_name, who]


func _damage_log_line(amount: int) -> String:
	return "%s takes %s damage." % [LogFormat.unit_name(_owner), LogFormat.damage(amount)]


func _death_log_line() -> String:
	return "[b]%s has died.[/b]" % LogFormat.unit_name(_owner)


## Restores amount HP, clamped at maximum HP — the positive-direction
## counterpart to take_damage() below. Emits healed() so anything
## watching for an HP change (unit_portrait.gd's live overlay, notably)
## refreshes on the way up too, not just the way down — take_damage()
## already emitted took_damage() for that; nothing on the heal side ever
## emitted its own equivalent, which is why healing correctly changed
## HP but never visibly showed it: HealEffect/AreaHealEffect/
## HealOverTimeBehavior each mutated HP directly, with no
## caller-side way to know it needed to redraw anything. Returns the
## amount ACTUALLY restored (may be less than amount once near/at
## maximum) so callers can log/report exactly how much landed without
## re-deriving before/after themselves.
##
## Any heal that lands on a Downed unit is also a pick-up from range,
## however small — HP stays wherever the heal left it, negative or not.
func heal(amount: int) -> int:
	if amount <= 0:
		return 0
	var before: int = _owner.get_pool(StatIds.HP)
	_owner.set_pool(StatIds.HP, mini(_owner.get_pool(StatIds.HP) + amount, floori(_owner.get_stat(StatIds.HP))))
	var applied: int = _owner.get_pool(StatIds.HP) - before
	if applied > 0:
		_owner.healed.emit(_owner, applied)
		pick_up()
	return applied


## A unit on the downed rule (Unit.uses_downed_rule) keeps going below 0
## HP. Each time a hit carries it past a threshold — 0, -1x HP, -2x HP,
## -3x HP, -4x HP — it rolls HT once, at the deepest threshold reached,
## or goes Downed. -5x HP is death outright. GURPS's negative-HP death
## checks, turned into a downed state: see downed_status().
##
## A Downed unit has no further threshold rolls; every hit on it is
## instead a mark toward death (DeathRollsBehavior), on top of the
## damage.
func take_damage(amount: int, critical: bool = false, blow: Blow = null) -> void:
	if amount <= 0:
		return
	_owner.last_blow = blow
	_owner.last_hit_critical = critical
	var before: int = _owner.get_pool(StatIds.HP)
	var floor_hp: int = -DEATH_DEPTH * _hp_step() if _owner.uses_downed_rule() else 0
	_owner.set_pool(StatIds.HP, max(before - amount, floor_hp))
	_owner.took_damage.emit(_owner, amount)
	SystemLog.print(_damage_log_line(amount))
	var was_downed: bool = _owner.is_downed()
	# Downed's own behaviors mark the hit here — and kill, if it was the
	# third mark toward death.
	_owner.notify_status_of_damage(amount, critical)
	if _owner.has_died:
		return

	if _owner.get_pool(StatIds.HP) <= floor_hp:
		_die()
	elif not was_downed:
		var crossed: int = _thresholds_crossed(before, _owner.get_pool(StatIds.HP))
		if crossed > 0:
			_roll_to_stay_up(crossed)


func hp_to_death() -> int:
	if _owner.uses_downed_rule():
		return _owner.get_pool(StatIds.HP) + DEATH_DEPTH * _hp_step()
	return _owner.get_pool(StatIds.HP)


## Clears Downed and leaves HP negative — getting back up does not heal
## anything. No roll until the next threshold. Healing calls this too.
func pick_up() -> bool:
	if not _owner.is_downed():
		return false
	_owner.remove_status(downed_status())
	SystemLog.print("%s is back on their feet at %d HP." % [LogFormat.unit_name(_owner), _owner.get_pool(StatIds.HP)])
	_owner.downed_changed.emit(_owner)
	return true


## The Downed status (data/statuses/downed.tres) is the only record of
## being Downed: its tally is the two tracks, its behaviors roll and
## mark them. Loaded rather than preloaded — the .tres's
## behavior scripts name Unit, which names this.
static var _downed_status: StatusEffect

static func downed_status() -> StatusEffect:
	if _downed_status == null:
		_downed_status = load("res://data/statuses/downed.tres")
	return _downed_status


func stabilize() -> void:
	if not _owner.is_downed() or _owner.is_stable():
		return
	_owner.downed_tally()["stable"] = DeathRollsBehavior.TO_END
	_owner.downed_tally_changed.emit(_owner)
	SystemLog.print("%s is stable, but still down at %d HP." % [LogFormat.unit_name(_owner), _owner.get_pool(StatIds.HP)])


## Thresholds sit at 0 and every negative multiple of HP above the death
## line. Reaching one exactly counts as crossing it.
func _thresholds_crossed(before: int, after: int) -> int:
	var crossed: int = 0
	for depth in DEATH_DEPTH:
		var threshold: int = -depth * _hp_step()
		if before > threshold and after <= threshold:
			crossed += 1
	return crossed


## HT, minus 1 per full multiple of HP below zero (the GURPS depth
## penalty), minus 1 more per threshold this one hit crossed — a single
## blow that goes through several is that much harder to stay standing
## through.
func _roll_to_stay_up(crossed: int) -> void:
	var penalty: int = _depth() + crossed
	var roll: Dictionary = SuccessRoll.roll_vs(floori(_owner.get_stat(StatIds.HT)) - penalty)
	var verdict: String = "stays up" if roll["success"] else "goes down"
	SystemLog.print("%s rolls HT-%d to stay up: %d vs %d — %s." % [
		LogFormat.unit_name(_owner), penalty, roll["roll"], roll["target"], verdict])
	if roll["success"]:
		return
	_owner.apply_status(downed_status())
	SystemLog.print("[b]%s is Downed![/b]" % LogFormat.unit_name(_owner))
	_owner.downed_changed.emit(_owner)


## Each Downed turn's roll (DeathRollsBehavior): HT minus the same depth
## penalty as staying up.
func roll_while_downed() -> Dictionary:
	var penalty: int = _depth()
	var roll: Dictionary = SuccessRoll.roll_vs(floori(_owner.get_stat(StatIds.HT)) - penalty + _owner.survival_roll_bonus())
	var verdict: String = "success" if roll["success"] else "failure"
	if roll["critical_success"] or roll["critical_failure"]:
		verdict = "critical " + verdict
	SystemLog.print("%s rolls HT-%d while down: %d vs %d — %s." % [
		LogFormat.unit_name(_owner), penalty, roll["roll"], roll["target"], verdict])
	return roll


## Full multiples of HP below zero.
func _depth() -> int:
	var hp: int = _owner.get_pool(StatIds.HP)
	return -hp / _hp_step() if hp < 0 else 0


func _hp_step() -> int:
	return maxi(floori(_owner.get_stat(StatIds.HP)), 1)


## A dead owned demon stays in the roster, marked dead, rather than being
## released — so it can be revived. A killed unit leaves its Corpse, which
## holds its drops; a summon running out (UnitDeath.expire) doesn't come
## here. The corpse is left after `died`, so it takes the body from where
## everything that reacts to a death has left it.
func _die() -> void:
	SystemLog.print(_death_log_line())
	if _owner.owned_demon:
		_owner.owned_demon.capture_pools(_owner)
		_owner.owned_demon.is_dead = true
	_owner.handle_death()
	_owner.died.emit(_owner)
	Corpse.leave(_owner)
