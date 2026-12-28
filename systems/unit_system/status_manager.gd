class_name StatusManager
extends RefCounted
## Tracks and resolves every status effect currently active on ONE unit.
## Owned by that unit's Character (see Character.statuses()), so it lives
## with or without a body — Unit exposes a small public API (apply_status/remove_status/
## has_status/etc.) that just forwards here, same reasoning as
## PathAvoidance being a separate file for movement's own subsystem
## rather than that logic living directly in unit.gd.

## Relayed by Unit as status_applied/status_removed/status_ticked (see
## Unit._ready) — same forwarding convention as UnitActionState.became_idle
## and UnitSelection's four signals, not fired directly by anything
## outside this file. unit_vfx.gd/unit_sfx.gd connect to Unit's relayed
## versions to play StatusEffect.apply_vfx/tick_vfx/remove_vfx and
## apply_sfx/tick_sfx/remove_sfx — this class has no VFX/SFX knowledge of
## its own, same separation as everywhere else in the project.
signal status_applied(effect: StatusEffect, active_status: ActiveStatus)
signal status_removed(effect: StatusEffect)
signal status_ticked(effect: StatusEffect, active_status: ActiveStatus)

var _owner: Character
var active: Array[ActiveStatus] = []
## Above 0 while apply/remove/load_state are partway through a status —
## listed but its modifiers not all on, or the reverse. A stat change
## from one of those modifiers can set off a rule that reads statuses
## (Unit._update_low_pool_statuses); it waits on this, and runs again
## once the change is whole.
var busy: int = 0


## Stat modifiers go on the Character's stats, body or not. Every other
## hook (on_apply, on_turn_start, soften_fall, the to-hit modifiers...)
## is about a body standing in a world: each is handed the bound Unit,
## and is skipped while there is none — a member travelling the
## overworld, whose temporary statuses were stripped as their body
## gave the Character up, after the unbind, so their body hooks did not
## run (see Unit.release_character).
func _init(owner: Character) -> void:
	_owner = owner


## Statuses as data: which effect, how long left, how many stacks.
##
## The effect itself is a shared Resource, so it is referenced by path
## rather than written out — what is per-unit is only the remaining
## duration and the stack count (see ActiveStatus, which exists to draw
## exactly that line).
static func _caster_path(status: ActiveStatus) -> String:
	if is_instance_valid(status.caster) and status.caster.is_inside_tree():
		return str(status.caster.get_path())
	return str(status.caster_path)


func save_state() -> Array:
	var out: Array = []
	for status in active:
		if status.effect == null or status.effect.resource_path.is_empty():
			# An effect built at runtime with no path cannot be found again.
			continue
		out.append({
			"effect": status.effect.resource_path,
			"turns": status.turns_remaining,
			"stacks": status.stacks,
			"stopped": status.stopped,
			"tally": status.tally.duplicate(),
			"caster": _caster_path(status),
		})
	return out


## Rebuilds `active` directly rather than replaying apply(), because
## these statuses are not being APPLIED — they are being remembered.
## apply() would reset each duration to the effect's default and fire
## whatever an application is supposed to announce. Stat modifiers are
## the exception: they live on the unit's stats, not here, so they are
## taken off with the old list and put back with the new one. Permanent
## statuses aren't in a save and stay where they are. Each behavior's
## on_restore runs once the list is whole, for what on_apply wired up.
func load_state(state: Array) -> void:
	busy += 1
	var kept: Array[ActiveStatus] = []
	for status in active:
		if status.permanent:
			kept.append(status)
		else:
			_set_stat_modifiers(status.effect, false)
	active = kept
	for entry in state:
		var effect: StatusEffect = load(entry.get("effect", ""))
		if effect == null:
			continue
		var status := ActiveStatus.new(effect, int(entry.get("turns", 0)))
		status.stacks = int(entry.get("stacks", 1))
		status.stopped = bool(entry.get("stopped", false))
		status.tally = entry.get("tally", {}).duplicate()
		status.caster_path = NodePath(entry.get("caster", ""))
		status.cast = not status.caster_path.is_empty()
		active.append(status)
		_set_stat_modifiers(effect, true)
	if _owner.body:
		for status in active:
			if not status.permanent:
				for behavior in status.effect.behaviors:
					behavior.on_restore(_owner.body, status)
	busy -= 1


func _set_stat_modifiers(effect: StatusEffect, on: bool) -> void:
	for behavior in effect.behaviors:
		if behavior is StatModifierBehavior:
			if on:
				_owner.stats().add_modifier(behavior, effect.status_name)
			else:
				_owner.stats().remove_modifier(behavior, effect.status_name)


## caster: who put it on (a spell's caster), kept on the ActiveStatus;
## a refresh or a stack hands it to the newest caster.
func apply(effect: StatusEffect, caster: Unit = null) -> void:
	var countered: StatusEffect = countered_by(effect)
	if countered:
		remove(countered)
		return
	var rival: ActiveStatus = _rival(effect)
	if rival:
		if rival.effect.rank > effect.rank:
			return
		remove(rival.effect)
	var existing: ActiveStatus = _find(effect)

	if existing:
		match effect.stack_mode:
			StatusEffect.StackMode.IGNORE:
				return
			StatusEffect.StackMode.REFRESH:
				# A recast refreshes the one copy: still one drain, now
				# billed to whoever cast it last.
				existing.turns_remaining = effect.default_duration
				existing.caster = caster
				existing.caster_path = NodePath()
				existing.cast = caster != null
				return
			StatusEffect.StackMode.STACK:
				existing.stacks = min(existing.stacks + 1, effect.max_stacks)
				existing.turns_remaining = effect.default_duration
				existing.caster = caster
				existing.cast = caster != null
				return

	var new_active := ActiveStatus.new(effect, effect.default_duration)
	new_active.caster = caster
	new_active.cast = caster != null
	busy += 1
	active.append(new_active)
	for behavior in effect.behaviors:
		if _owner.body:
			behavior.on_apply(_owner.body, new_active)
		if behavior is StatModifierBehavior:
			_owner.stats().add_modifier(behavior, effect.status_name)
	busy -= 1
	status_applied.emit(effect, new_active)


## Puts on a status that is part of what the unit is (an advantage, see
## UnitAdvantages): no duration, no signals, no rivals. Can run before the
## unit is in the tree, so can a behavior's on_apply here.
func add_permanent(effect: StatusEffect) -> void:
	var status := ActiveStatus.new(effect, 0)
	status.permanent = true
	busy += 1
	active.append(status)
	if _owner.body:
		for behavior in effect.behaviors:
			behavior.on_apply(_owner.body, status)
	_set_stat_modifiers(effect, true)
	busy -= 1


## The status on this unit that effect would counter (see
## StatusEffect.counters) instead of landing, or null.
func countered_by(effect: StatusEffect) -> StatusEffect:
	for a in active:
		if a.effect.group != &"" and effect.counters.has(a.effect.group):
			return a.effect
	return null


## Another status of effect's group already on this unit (see
## StatusEffect.group), or null.
func _rival(effect: StatusEffect) -> ActiveStatus:
	if effect.group == &"":
		return null
	for a in active:
		if a.effect != effect and a.effect.group == effect.group:
			return a
	return null


## voluntary defaults false — "this removal wasn't the unit's own
## deliberate choice." Only LandEffect (a player-chosen Land action)
## passes true; natural expiry (tick_turn_start below) and
## Unit.ground_if_flying() (Incapacitate forcing a flyer down) both fall
## through to the default, which is exactly right for both: neither is
## a choice the unit made. See ForceLandOnExpireBehavior for the one
## behavior that actually reads this — fall damage only applies when
## false.
func remove(effect: StatusEffect, voluntary: bool = false) -> void:
	var existing: ActiveStatus = _find(effect)
	if not existing:
		return
	busy += 1
	active.erase(existing)
	for behavior in effect.behaviors:
		if _owner.body:
			behavior.on_remove(_owner.body, existing, voluntary)
		if behavior is StatModifierBehavior:
			_owner.stats().remove_modifier(behavior, effect.status_name)
	busy -= 1
	if not existing.permanent:
		status_removed.emit(effect)


## Takes off everything that isn't part of who the character is: what a
## member loses on leaving an area for the overworld, where nothing ticks
## (see Unit.release_character). Permanent statuses (advantages) stay.
func clear_temporary() -> void:
	for status in active.duplicate():
		if not status.permanent:
			remove(status.effect)


## The maintained spells on the member now (StatusEffect.upkeep): what
## the portrait strips offer to end.
func maintained() -> Array[ActiveStatus]:
	var out: Array[ActiveStatus] = []
	for status in active:
		if not status.permanent and status.effect.upkeep() != null:
			out.append(status)
	return out


## What is on the member now and will wear off (the sheet's conditions):
## every active effect but the permanent ones advantages grant.
func temporary_effects() -> Array[StatusEffect]:
	var out: Array[StatusEffect] = []
	for status in active:
		if not status.permanent:
			out.append(status.effect)
	return out


## A surface just put effect on the unit by their getting into it: each
## of its behaviors' on_contact.
func contact(effect: StatusEffect) -> void:
	var existing: ActiveStatus = _find(effect)
	if not existing or _owner.body == null:
		return
	for behavior in effect.behaviors:
		behavior.on_contact(_owner.body, existing)


func has(effect: StatusEffect) -> bool:
	return _find(effect) != null


func turns_remaining(effect: StatusEffect) -> int:
	var existing: ActiveStatus = _find(effect)
	return existing.turns_remaining if existing else 0


## The live tally, for a caller to read or change — empty when the
## status isn't active.
func tally(effect: StatusEffect) -> Dictionary:
	var existing: ActiveStatus = _find(effect)
	return existing.tally if existing else {}


func _find(effect: StatusEffect) -> ActiveStatus:
	for a in active:
		if a.effect == effect:
			return a
	return null


## Called once at the start of this unit's own turn. Fires on_turn_start
## on every active status FIRST, then ticks duration down and removes
## anything that expires — in that order, so a status still delivers its
## final tick (one last Bleeding hit, say) on the turn it runs out,
## rather than silently skipping it.
func tick_turn_start() -> void:
	if _owner.body == null:
		return
	stood_up.clear()
	for a in active.duplicate():
		for behavior in a.effect.behaviors:
			behavior.on_turn_start(_owner.body, a)
		if a.permanent:
			continue
		status_ticked.emit(a.effect, a)

		if a.stopped:
			continue
		a.turns_remaining -= 1
		if a.turns_remaining <= 0:
			remove(a.effect)


## The prone statuses the unit stood up from at this turn start
## (ProneBehavior): the surface it lies in doesn't roll them again until
## the next one.
var stood_up: Array[StatusEffect] = []


## Whether ANY active status wants to prevent this unit from acting at
## all this turn — checked by Unit.move_to()/use_ability() directly, not
## just advisory. `except` leaves one status out (a prone unit asking
## whether anything else holds it down).
func prevents_turn(except: StatusEffect = null) -> bool:
	for a in active:
		if a.effect == except:
			continue
		for behavior in a.effect.behaviors:
			if behavior.prevents_turn():
				return true
	return false


## Whether ANY active status holds this unit in place — see
## StatusBehavior.prevents_movement().
func prevents_movement() -> bool:
	for a in active:
		for behavior in a.effect.behaviors:
			if behavior.prevents_movement():
				return true
	return false


## Notifies every active status's behaviors that this unit took damage —
## lets e.g. RemoveOnDamageBehavior react (waking from Sleep).
func notify_damage_taken(amount: int, critical: bool = false) -> void:
	if _owner.body == null:
		return
	for a in active.duplicate():
		for behavior in a.effect.behaviors:
			behavior.on_damage_taken(_owner.body, amount, a, critical)


## Tells every active status unit just used ability (see
## StatusBehavior.on_ability_used). Body hooks only, as with damage.
func notify_ability_used(ability: Ability) -> void:
	if _owner.body == null:
		return
	for a in active.duplicate():
		for behavior in a.effect.behaviors:
			behavior.on_ability_used(_owner.body, a, ability)


## Whether ANY active status conceals this unit (StatusBehavior.conceals).
func conceals() -> bool:
	for a in active:
		for behavior in a.effect.behaviors:
			if behavior.conceals():
				return true
	return false


## Whether ANY active status grants this unit flight right now — see
## StatusBehavior.grants_flight(). Checked by Unit.is_flying(), which
## UnitMovement.move_to() uses to pick ground vs air navigation.
func grants_flight() -> bool:
	for a in active:
		for behavior in a.effect.behaviors:
			if behavior.grants_flight():
				return true
	return false


func grants_crawl() -> bool:
	for a in active:
		for behavior in a.effect.behaviors:
			if behavior.grants_crawl():
				return true
	return false


## Every currently active StatusEffect that's granting this unit flight
## right now — see Unit.ground_if_flying(), which removes each of these
## to force a fall (e.g. getting Incapacitated mid-air). Plural: nothing
## currently applies more than one flight-granting status to the same
## unit at once, but nothing stops it either, so this doesn't assume
## there's only ever one.
func flight_granting_effects() -> Array[StatusEffect]:
	var result: Array[StatusEffect] = []
	for a in active:
		if a.permanent:
			continue
		for behavior in a.effect.behaviors:
			if behavior.grants_flight():
				result.append(a.effect)
				break
	return result


## See StatusBehavior.jump_distance_multiplier.
func jump_distance_multiplier() -> float:
	var total: float = 1.0
	for a in active:
		for behavior in a.effect.behaviors:
			total *= behavior.jump_distance_multiplier()
	return total


## See StatusBehavior.extra_attacks.
func extra_attacks() -> int:
	var total: int = 0
	for a in active:
		for behavior in a.effect.behaviors:
			total += behavior.extra_attacks()
	return total


## See StatusBehavior.throw_distance_multiplier.
func throw_distance_multiplier() -> float:
	var total: float = 1.0
	for a in active:
		for behavior in a.effect.behaviors:
			total *= behavior.throw_distance_multiplier()
	return total


## See StatusBehavior.ignores_status.
func ignores(effect: StatusEffect) -> bool:
	for a in active:
		for behavior in a.effect.behaviors:
			if behavior.ignores_status(effect):
				return true
	return false


## See StatusBehavior.ignored_fall_distance.
func ignored_fall_distance() -> float:
	var total: float = 0.0
	for a in active:
		for behavior in a.effect.behaviors:
			total += behavior.ignored_fall_distance()
	return total


## See StatusBehavior.soften_fall.
func soften_fall(damage: int) -> int:
	if _owner.body == null:
		return damage
	for a in active:
		for behavior in a.effect.behaviors:
			damage = behavior.soften_fall(_owner.body, damage)
	return damage


## See StatusBehavior.survival_roll_bonus.
func survival_roll_bonus() -> int:
	var total: int = 0
	for a in active:
		for behavior in a.effect.behaviors:
			total += behavior.survival_roll_bonus()
	return total


## See StatusBehavior.skill_bonus.
func skill_bonus(skill: Skill) -> int:
	var total: int = 0
	for a in active:
		for behavior in a.effect.behaviors:
			total += behavior.skill_bonus(skill)
	return total


## Sum of every active status's modifier to an incoming attack's to-hit
## target number, from this unit being the DEFENDER — see
## StatusBehavior.modify_incoming_attack_to_hit.
func incoming_attack_to_hit_modifier(attacker: Unit, ability: Ability) -> int:
	var total: int = 0
	if _owner.body == null:
		return total
	for a in active:
		for behavior in a.effect.behaviors:
			total += behavior.modify_incoming_attack_to_hit(_owner.body, attacker, ability)
	return total


## Sum of every active status's modifier to an OUTGOING attack's to-hit
## target number, from this unit being the ATTACKER — see
## StatusBehavior.modify_outgoing_attack_to_hit.
func outgoing_attack_to_hit_modifier(target, ability: Ability) -> int:
	var total: int = 0
	if _owner.body == null:
		return total
	for a in active:
		for behavior in a.effect.behaviors:
			total += behavior.modify_outgoing_attack_to_hit(_owner.body, target, ability)
	return total
