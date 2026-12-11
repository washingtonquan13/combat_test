class_name CharacterCombatMath
extends RefCounted
## The character sheet's side of combat: damage dice, attack skill, the
## attacks a character's gear and body offer (combat_abilities), its
## toggles, and its Dodge, Parry and Block numbers. Needs no body, so the
## sheet can show and change all of it for a party member travelling the
## overworld. Owned by Character (Character.combat_math()); Unit forwards
## its old methods here. Execution (rolling to hit against a target,
## range, line of sight, spending defenses, taking damage) stays in
## UnitCombat, which reads these numbers.

var _owner: Character


func _init(owner: Character) -> void:
	_owner = owner


## Toggle abilities switched on (Ability.is_toggle), at most one per
## toggle_group. Not saved: a loaded game starts aiming at the torso.
var _toggles: Array[Ability] = []


## Level per leveled toggle (Ability.max_level), kept while it is off.
## Not saved either.
var _toggle_levels: Dictionary = {}


## Template Ability -> {[AttackRow, off_hand, weapon set] -> its bound
## copy}. See _bound_to.
var _bound: Dictionary = {}


## Bound copy -> the weapon set (EquipSlot.WEAPON_SETS index, or -1 for none) of the
## hand slot its row came from. See weapon_set_of.
var _bound_set: Dictionary = {}


## WeaponData.reload_motion -> the Reload that plays it; see _reload.
var _reload_by_motion: Dictionary = {}


## Rolls this unit's ST-derived swing/thrust damage plus bonus (an
## ability's own flat bonus, or an equipped weapon's damage_bonus — see
## StDamageEffect/GearDamageEffect, the two current callers).
func roll_damage(damage_type: UnitCombat.DamageType, bonus: int, st: int = 0) -> int:
	var dice: Dictionary = _damage_dice(damage_type, st)
	var total: int = 0
	for _i in int(dice.count):
		total += randi_range(1, 6)  # GURPS damage dice are always d6
	return total + int(dice.flat_bonus) + bonus


## Maximum possible swing/thrust damage plus bonus — every die at its
## highest face — for critical hits (GearDamageEffect/StDamageEffect),
## which deal guaranteed max damage instead of rolling.
func max_damage(damage_type: UnitCombat.DamageType, bonus: int, st: int = 0) -> int:
	var dice: Dictionary = _damage_dice(damage_type, st)
	return int(dice.count) * 6 + int(dice.flat_bonus) + bonus


## Expected injury of roll_damage() against target without actually
## rolling (DamageResolver.expected_injury; no target is the raw roll) —
## used by AiScorer to rank candidate actions by expected damage rather
## than sampling a live roll (which would make the AI's own decision
## non-deterministic and untestable independent of RNG).
func expected_damage(damage_type: UnitCombat.DamageType, bonus: int, target: Unit = null, wound_type: DamageResolver.WoundType = DamageResolver.WoundType.CRUSHING, armor_divisor: float = 1.0, location: HitLocation = null, st: int = 0) -> float:
	var dice: Dictionary = _damage_dice(damage_type, st)
	return DamageResolver.expected_injury(int(dice.count), 6, int(dice.flat_bonus) + bonus, target, wound_type, armor_divisor, false, location)


## Same formula as roll_damage(), without rolling — e.g. "1d+2" — for
## display (see stats_column.gd's Thrust/Swing rows, shown with bonus 0
## for the character's own base capability).
func describe_damage(damage_type: UnitCombat.DamageType, bonus: int, st: int = 0) -> String:
	var dice: Dictionary = _damage_dice(damage_type, st)
	var flat: int = int(dice.flat_bonus) + bonus
	var text: String = "%dd" % int(dice.count)
	if flat > 0:
		text += "+%d" % flat
	elif flat < 0:
		text += str(flat)
	return text


## Whole ST: Exhausted halves ST, but not the damage it deals (B426).
## st > 0 is a bow's own ST instead (AttackRow.weapon_st).
func _damage_dice(damage_type: UnitCombat.DamageType, st: int = 0) -> Dictionary:
	if st <= 0:
		st = floori(_owner.stats().get_unhalved(StatIds.ST))
	return _swing_dice(st) if damage_type == UnitCombat.DamageType.SWING else _thrust_dice(st)


static func _thrust_dice(st: int) -> Dictionary:
	if st < 19:
		return {"count": 1, "flat_bonus": -(6 - (st - 1) / 2)}
	var steps: int = st - 11
	if st > 50:
		steps -= 1
		if st > 79:
			steps -= 1 + (st - 80) / 5
	return _ladder(steps)


static func _swing_dice(st: int) -> Dictionary:
	if st < 10:
		return {"count": 1, "flat_bonus": -(5 - (st - 1) / 2)}
	if st < 28:
		return {"count": (st - 9) / 4 + 1, "flat_bonus": (st - 9) % 4 - 1}
	var steps: int = st
	if st > 40:
		steps -= (st - 40) / 5
	if st > 59:
		steps += 1
	return _ladder(steps + 9)


## Half-steps to dice: every 8 is a die, the rest walk -1, +0, +1, +2.
static func _ladder(steps: int) -> Dictionary:
	return {"count": steps / 8 + 1, "flat_bonus": steps % 8 / 2 - 1}


## Every attack — melee, ranged, any weapon — resolves against this one
## skill rather than a skill per weapon type, by design (see
## data/skills/basic_attack.tres's own description for the reasoning).
## Explicitly trainable independent of raw DX: SkillCalculator.
## get_skill_level() always keeps the better of a unit's actual trained
## level and Basic Attack's own DX default (modifier 0), so an untrained
## unit gets exactly plain DX — identical to this method's old
## placeholder behavior — and training only ever helps, never hurts,
## relative to that floor.
func attack_skill() -> int:
	return SkillCalculator.get_skill_level(_owner, "Basic Attack").skill_level


## The weapon's and wielder's part of a to-hit roll, with no target in
## mind: attack skill plus _hands_modifier. UnitCombat.to_hit_target adds
## what depends on the target and the world (range, SM, aimed location,
## Deceptive Attack, walls). aimed: see _aim_bonus.
func base_to_hit(ability: Ability, aimed: bool = true) -> int:
	return attack_skill() + _hands_modifier(ability, aimed)


## The first attack of the active weapon set (Unit.active_weapon_set),
## else combat_abilities()[0], or null if this unit has none. Used as the
## fallback when nothing's explicitly armed via AbilityManager — see that
## autoload's doc comment — so click-to-attack and the AI swing what is
## in hand, not whatever happens to be listed first.
func default_ability() -> Ability:
	var all: Array[Ability] = combat_abilities()
	for ability in all:
		if _bound_set.get(ability, -1) == _owner.active_weapon_set:
			return ability
	return all[0] if not all.is_empty() else null


## The weapon set (an index into EquipSlot.WEAPON_SETS) an ability from
## combat_abilities() belongs to, or -1 when it belongs to none: a spell, a
## natural attack, a punch. Decided by the HAND SLOT a row came from, not
## the row's kind: a pistol in set I fires from set I. Reload belongs to
## the set holding the magazine weapon it plays for.
func weapon_set_of(ability: Ability) -> int:
	if ability == null:
		return -1
	if _bound_set.has(ability):
		return _bound_set[ability]
	if ability == load(RELOAD) or _reload_by_motion.values().has(ability):
		return _reload_set(ability)
	return -1


## The set of the hand whose gun a Reload reloads: the one whose reload
## clip it plays, else the first magazine weapon in _reload_order().
func _reload_set(ability: Ability) -> int:
	var fallback: int = -1
	for slot in _reload_order():
		var item: ItemInstance = _owner.equipment().get_item(slot)
		if item == null or item.gear == null or item.gear.magazine() <= 0:
			continue
		var gear := item.definition as GearItem
		var weapon: WeaponData = gear.weapon_data if gear else null
		if weapon and weapon.reload_motion != &"" and weapon.reload_motion == ability.motion:
			return _set_of_slot(slot)
		if fallback == -1:
			fallback = _set_of_slot(slot)
	return fallback


## Every row this unit can attack with of one kind in its main hands:
## the held weapons', active set first, then its body's natural attacks.
## A unit with no melee row anywhere punches; ranged with none has none.
## The off hands' are off_hand_rows().
func attack_rows(kind: AttackRow.Kind) -> Array[AttackRow]:
	var rows: Array[AttackRow] = _held_rows(kind, false)
	for row in _owner.natural_attacks:
		if row and row.kind == kind:
			rows.append(row)
	if rows.is_empty() and kind == AttackRow.Kind.MELEE:
		rows.append(GearDamageEffect.PUNCH)
	return rows


## The off-hand weapons' rows of one kind, each its own attack at
## UnitCombat.OFF_HAND_PENALTY — except a row marked off_hand_ok (a shield's bash).
func off_hand_rows(kind: AttackRow.Kind) -> Array[AttackRow]:
	return _held_rows(kind, true)


## Every row of one kind in the main or off hands of every set: a sword
## and pistol set swings and shoots, a throwing axe swings and throws.
func _held_rows(kind: AttackRow.Kind, off_hand: bool) -> Array[AttackRow]:
	var rows: Array[AttackRow] = []
	for entry in _held_entries(kind, off_hand, true):
		rows.append(entry[0])
	return rows


## _held_rows, each as [row, weapon set of the slot it came from]. In set
## order, so the hotbar's attacks keep their places across a swap; with
## active_first the drawn set's lead instead (attack_rows, row_for).
func _held_entries(kind: AttackRow.Kind, off_hand: bool, active_first: bool = false) -> Array:
	var entries: Array = []
	var sets: Array[int] = _sets_active_first() if active_first else _all_sets()
	for weapon_set in sets:
		var item: ItemInstance = _owner.equipment().get_item(EquipSlot.hand_slot(weapon_set, off_hand))
		if item and item.gear:
			for row in item.gear.rows_of(kind):
				entries.append([row, weapon_set])
	return entries


## Every weapon set's index, the active one first.
func _sets_active_first() -> Array[int]:
	var order: Array[int] = [_owner.active_weapon_set]
	for i in _all_sets():
		if i != _owner.active_weapon_set:
			order.append(i)
	return order


static func _all_sets() -> Array[int]:
	var all: Array[int] = []
	for i in EquipSlot.WEAPON_SETS.size():
		all.append(i)
	return all


static func _set_of_slot(slot: EquipSlot.Slot) -> int:
	return EquipSlot.set_of(slot)


## The held copy whose weapon has row — whose magazine an attack with
## row fires from. Null for a natural attack or a punch. Copies of one
## item share their rows, so with ability the hand it was bound from is
## asked first: a pistol in each set fires the one its attack belongs to.
func item_holding(row: AttackRow, ability: Ability = null) -> ItemInstance:
	var slots: Array[EquipSlot.Slot] = []
	var gear: GearDamageEffect = gear_effect(ability) if ability else null
	if gear and _bound_set.has(ability):
		slots.append(EquipSlot.hand_slot(_bound_set[ability], gear.off_hand))
	slots.append_array(EquipSlot.HAND_SLOTS)
	for slot in slots:
		var item: ItemInstance = _owner.equipment().get_item(slot)
		if item and item.gear and item.gear.attacks().has(row):
			return item
	return null


## Rounds left for ability's weapon, or -1 when it has no magazine.
func shots_left(ability: Ability) -> int:
	var effect: GearDamageEffect = gear_effect(ability)
	var item: ItemInstance = item_holding(effect.row_for(_owner), ability) if effect else null
	return item.gear.shots_left() if item else -1


## Every held weapon with a magazine, filled. Returns how many were.
func reload_all() -> int:
	var reloaded: int = 0
	for slot in EquipSlot.HAND_SLOTS:
		var item: ItemInstance = _owner.equipment().get_item(slot)
		if item and item.gear and item.gear.magazine() > 0 \
				and item.gear.shots_left() < item.gear.magazine():
			item.gear.reload()
			reloaded += 1
	return reloaded


func _holds_magazine_weapon() -> bool:
	for slot in EquipSlot.HAND_SLOTS:
		var item: ItemInstance = _owner.equipment().get_item(slot)
		if item and item.gear and item.gear.magazine() > 0:
			return true
	return false


## unit.abilities with each generic weapon attack (an ability carrying an
## unbound GearDamageEffect — basic_attack_melee/ranged.tres) replaced by
## one attack per row it can use right now: a sword's Swing and Thrust,
## a beast's Claws and Bite. What the hotbar shows and the AI picks
## from. unit.abilities itself, and saves, keep the generic one.
##
## Holding a weapon is enough: a unit with a bow in either set but no
## ranged template among its abilities (most PCs) still gets the bow's
## attacks, from the shared template of that kind. Both sets are live at
## once, so switching between them costs nothing: the hotbar shows the
## inactive set's attacks too, and using one swaps to its set (see
## use_ability and weapon_set_of).
func combat_abilities() -> Array[Ability]:
	var result: Array[Ability] = []
	var abilities: Array[Ability] = _owner.abilities.duplicate()
	var kinds_covered := {}
	for ability in abilities:
		var template: GearDamageEffect = _unbound_weapon_effect(ability)
		if template:
			kinds_covered[template.kind()] = true
	for kind in DEFAULT_TEMPLATES:
		if not kinds_covered.has(kind) and not (_held_rows(kind, false) + _held_rows(kind, true)).is_empty():
			abilities.append(load(DEFAULT_TEMPLATES[kind]))
	for ability in abilities:
		var template: GearDamageEffect = _unbound_weapon_effect(ability)
		# [row, off_hand, weapon set]: attack_rows() then off_hand_rows(),
		# in their order, each remembering which hand it came from.
		var entries: Array = []
		if template:
			var kind: AttackRow.Kind = template.kind()
			for held in _held_entries(kind, false):
				entries.append([held[0], false, held[1]])
			for row in _owner.natural_attacks:
				if row and row.kind == kind:
					entries.append([row, false, -1])
			if entries.is_empty() and kind == AttackRow.Kind.MELEE:
				entries.append([GearDamageEffect.PUNCH, false, -1])
			for held in _held_entries(kind, true):
				entries.append([held[0], not held[0].off_hand_ok, held[1]])
		if entries.is_empty():
			result.append(ability)
			continue
		for entry in entries:
			result.append(_bound_to(ability, entry[0], entry[1], entry[2]))
	var reload: Ability = _reload()
	if reload:
		result.append(reload)
	return result


## Reload, playing the held gun's reload motion (WeaponData.reload_motion;
## a ranged hand's gun first, the one Reload draws): one copy per motion,
## kept like _bound_to's. The plain one, which plays nothing, for a gun
## that names no motion; null while no magazine weapon is held.
func _reload() -> Ability:
	if not _holds_magazine_weapon():
		return null
	var plain: Ability = load(RELOAD)
	for slot in _reload_order():
		var item: ItemInstance = _owner.equipment().get_item(slot)
		var gear := item.definition as GearItem if item else null
		var weapon: WeaponData = gear.weapon_data if gear else null
		if weapon == null or weapon.shots <= 0 or weapon.reload_motion == &"":
			continue
		if not _reload_by_motion.has(weapon.reload_motion):
			var shown: Ability = plain.duplicate()
			shown.motion = weapon.reload_motion
			shown.plays_cast_animation = true
			_reload_by_motion[weapon.reload_motion] = shown
		return _reload_by_motion[weapon.reload_motion]
	return plain


## Offered while a held weapon has a magazine. Loaded lazily like
## DEFAULT_TEMPLATES.
const RELOAD := "res://data/abilities/reload.tres"


## Which hand's gun Reload plays for first: the drawn set's, main hand
## first.
func _reload_order() -> Array[EquipSlot.Slot]:
	var order: Array[EquipSlot.Slot] = []
	for weapon_set in _sets_active_first():
		order.append(EquipSlot.hand_slot(weapon_set, false))
		order.append(EquipSlot.hand_slot(weapon_set, true))
	return order


## The generic attack a held weapon of each kind falls back to. Loaded
## lazily, not preloaded: those .tres files reach back into this script.
const DEFAULT_TEMPLATES := {
	AttackRow.Kind.MELEE: "res://data/abilities/basic_attack_melee.tres",
	AttackRow.Kind.RANGED: "res://data/abilities/basic_attack_ranged.tres",
}


static func _unbound_weapon_effect(ability: Ability) -> GearDamageEffect:
	if not ability:
		return null
	for effect in ability.effects:
		if effect is GearDamageEffect and effect.row == null:
			return effect
	return null


## The copy of template bound to row in one hand, made once and kept,
## so the same row is the same Ability every time (armed, on the
## hotbar, in a custom slot). A row held in both hands is two attacks,
## and so is one held in both sets (the same pistol in each): weapon_set
## is part of the key, and recorded for weapon_set_of.
func _bound_to(template: Ability, row: AttackRow, off_hand: bool, weapon_set: int = -1) -> Ability:
	var per_row: Dictionary = _bound.get_or_add(template, {})
	var key: Array = [row, off_hand, weapon_set]
	if per_row.has(key):
		return per_row[key]
	var bound: Ability = template.duplicate()
	bound.ability_name = row.label + (" (off hand)" if off_hand else "")
	# The off hand's motion is the row's with ".off" (attack.shoot.pistol.off,
	# the mirrored shot): the clip was keyed for the hand the weapon is
	# made for. A body with no ".off" entry plays the plain one.
	if row.motion != &"":
		bound.motion = StringName(row.motion + ".off") if off_hand else row.motion
	if row.cast_vfx:
		bound.cast_vfx = row.cast_vfx
	var effects: Array[AbilityEffect] = []
	for effect in template.effects:
		if effect is GearDamageEffect and effect.row == null:
			var bound_effect := GearDamageEffect.new()
			bound_effect.category = effect.category
			bound_effect.row = row
			bound_effect.off_hand = off_hand
			effects.append(bound_effect)
		else:
			effects.append(effect)
	bound.effects = effects
	if template.targeting is MeleeEnemyTargeting:
		var reach: MeleeEnemyTargeting = template.targeting.duplicate()
		reach.melee_range = row.reach
		bound.targeting = reach
	elif template.targeting is RangedEnemyTargeting and (row.max_range > 0.0 or row.arc > 0.0):
		var span: RangedEnemyTargeting = template.targeting.duplicate()
		if row.max_range > 0.0:
			span.max_range = row.max_range
		# An arrow's curve is the line of fire, not only its look.
		if row.arc > 0.0:
			span.shot = ArcShot.new(row.arc)
		bound.targeting = span
	per_row[key] = bound
	_bound_set[bound] = weapon_set
	return bound


## The weapon's own say in the roll: -1 per point of ST short of the
## row's minimum (B270; Exhausted's halved ST counts), -4 in the off
## hand (B417), Acc when aimed, the rapid-fire bonus, and the copy's
## own bonus from its runes.
func _hands_modifier(ability: Ability, aimed: bool = true) -> int:
	var effect: GearDamageEffect = gear_effect(ability)
	if not effect:
		return 0
	var row: AttackRow = effect.row_for(_owner)
	var short: int = row.min_st - floori(_owner.stats().get_value(StatIds.ST))
	return -maxi(short, 0) + (UnitCombat.OFF_HAND_PENALTY if effect.off_hand else 0) \
		+ _aim_bonus(row, aimed) + _rof_bonus(row.rof) + row.to_hit_bonus


## Acc (B269) for a shooter who has aimed. GURPS spends a whole turn on
## an Aim maneuver; here not moving this turn is the aim, so standing to
## shoot is rewarded without another button. Out of combat, always aimed:
## the body decides that (UnitCombat._is_aimed) and passes it in.
func _aim_bonus(row: AttackRow, aimed: bool) -> int:
	if row.kind != AttackRow.Kind.RANGED or row.acc <= 0 or not aimed:
		return 0
	return row.acc


## B373's to-hit bonus for many shots at once: +1 at RoF 5, +2 at 9, ...
static func _rof_bonus(rof: int) -> int:
	var bonus: int = 0
	for step in [5, 9, 13, 17, 25, 50]:
		if rof >= step:
			bonus += 1
	return bonus


## The GearDamageEffect of ability, or null: whether it is a weapon
## attack and, once bound, which row and hand.
static func gear_effect(ability: Ability) -> GearDamageEffect:
	if not ability:
		return null
	for e in ability.effects:
		if e is GearDamageEffect:
			return e
	return null


func is_toggled(toggle: Ability) -> bool:
	return _toggles.has(toggle)


## Switches toggle on or off. On switches off every other toggle in its
## toggle_group — aiming at the head stops aiming at the vitals.
func set_toggled(toggle: Ability, on: bool, notify: bool = true) -> void:
	if on == is_toggled(toggle):
		return
	if on:
		if toggle.toggle_group != &"":
			for other in _toggles.duplicate():
				if other.toggle_group == toggle.toggle_group:
					_switch_off(other)
		_toggles.append(toggle)
		if toggle.while_on:
			_owner.statuses().add_permanent(toggle.while_on)
	else:
		_switch_off(toggle)
	if notify:
		_owner.toggles_changed.emit()


func _switch_off(toggle: Ability) -> void:
	_toggles.erase(toggle)
	if toggle.while_on:
		_owner.statuses().remove(toggle.while_on)


## A leveled toggle's level, on or off: 1 until it is first changed.
func toggle_level(toggle: Ability) -> int:
	return _toggle_levels.get(toggle, 1)


func set_toggle_level(toggle: Ability, level: int, notify: bool = true) -> void:
	level = clampi(level, 1, toggle.max_level)
	if level == toggle_level(toggle):
		return
	_toggle_levels[toggle] = level
	if notify:
		_owner.toggles_changed.emit()


## Deceptive Attack's level while it is on, 0 while it is off.
func deceptive_level() -> int:
	return toggle_level(UnitCombat.DECEPTIVE_ATTACK) if is_toggled(UnitCombat.DECEPTIVE_ATTACK) else 0


## Deceptive Attack on at level, or off for 0 - set_aim's counterpart,
## for the AI.
func set_deceptive_level(level: int, notify: bool = true) -> void:
	if level > 0:
		set_toggle_level(UnitCombat.DECEPTIVE_ATTACK, level, notify)
	set_toggled(UnitCombat.DECEPTIVE_ATTACK, level > 0, notify)


## The aim toggle switched on, or null for the torso.
func aim() -> Ability:
	for toggle in _toggles:
		if toggle.hit_location:
			return toggle
	return null


## Aims at toggle's location, or at the torso for null. notify off is
## the AI trying each aim on for size (AiScorer._score_plan) without the
## hotbar redrawing for every guess.
func set_aim(toggle: Ability, notify: bool = true) -> void:
	var current: Ability = aim()
	if current == toggle:
		return
	if toggle:
		set_toggled(toggle, true, notify)
	else:
		set_toggled(current, false, notify)


## Where ability lands if it hits: the aimed location, or null for the
## torso. Only an attack that rolls to hit can be aimed, and only one
## whose damage the location takes — a cutting blow aimed at the vitals
## goes to the torso instead, without the penalty. An attack with no
## damage of a single wound type to aim (an area blast) hits the torso.
func hit_location_for(ability: Ability) -> HitLocation:
	var current: Ability = aim()
	if not (current and ability and ability.requires_to_hit):
		return null
	var location: HitLocation = current.hit_location
	var aimed: bool = false
	for effect in ability.effects:
		var wound_type: int = effect.located_wound_type(_owner)
		if wound_type < 0:
			continue
		if not location.allows(wound_type):
			return null
		aimed = true
	return location if aimed else null


const PARRY_PENALTY: int = -4


## Parrying a weapon with an empty hand.
const BARE_HAND_PARRY: int = -3


## A null attacker is taken as an armed one — the character sheet's
## number, with no foe in mind. parries is how many times the body has
## parried this turn (UnitCombat.parries), 0 outside a fight.
func parry_target(attacker: Character, parries: int = 0) -> int:
	return _sum(parry_parts(attacker, parries))


## How parry_target is reached, {label, amount} each — the character
## sheet's tooltip. parry_target is their sum, so the two can't disagree.
func parry_parts(attacker: Character, parries: int = 0) -> Array[Dictionary]:
	var parts: Array[Dictionary] = _half_skill_parts()
	if parries > 0:
		parts.append({"label": "Parried %d× this turn" % parries, "amount": PARRY_PENALTY * parries})
	if not _holds_melee_weapon(_owner) and (attacker == null or _holds_melee_weapon(attacker)):
		parts.append({"label": "Bare hand against a weapon", "amount": BARE_HAND_PARRY})
	return parts


func block_target() -> int:
	return _sum(block_parts())


## See parry_parts.
func block_parts() -> Array[Dictionary]:
	return _half_skill_parts()


## Dodge plus DB. The shield's DB is added here rather than in the Dodge
## stat so that halving Dodge (Bloodied, Exhausted) leaves it whole —
## the shield is no smaller for its bearer being hurt.
func dodge_target() -> int:
	return floori(_owner.stats().get_value(StatIds.DODGE)) + floori(_owner.stats().get_value(StatIds.DB))


## The Dodge stat's own breakdown (Basic Speed, halvings), then DB's.
## Not summed into dodge_target: a halving applies to the parts before
## it, so the tooltip shows it as a line where it falls.
func dodge_parts() -> Array[Dictionary]:
	return _owner.stats().breakdown(StatIds.DODGE) + _db_parts()


## A shield in either set counts, as its DB does (registered on equip,
## whichever set is drawn).
func holds_shield() -> bool:
	for slot in EquipSlot.HAND_SLOTS:
		var item: ItemInstance = _owner.equipment().get_item(slot)
		if item and item.gear_data and item.gear_data.is_shield:
			return true
	return false


func _half_skill_parts() -> Array[Dictionary]:
	var skill: int = attack_skill()
	var parts: Array[Dictionary] = [
		{"label": "Base", "amount": 3},
		{"label": "Half of attack skill %d" % skill, "amount": floori(skill / 2.0)},
	]
	return parts + _db_parts()


## DB by source — what each shield adds. A unit with none has no line.
func _db_parts() -> Array[Dictionary]:
	var parts: Array[Dictionary] = []
	for part in _owner.stats().breakdown(StatIds.DB):
		if part.get("amount", 0.0) != 0.0:
			parts.append({"label": "%s (DB)" % part.label if part.label != "Base" else "Defense Bonus",
					"amount": floori(part.amount)})
	return parts


static func _sum(parts: Array[Dictionary]) -> int:
	var total: int = 0
	for part in parts:
		total += int(part.amount)
	return total


## A weapon that can strike in melee, in either set: a bow or gun alone
## parries bare-handed.
static func _holds_melee_weapon(c: Character) -> bool:
	for slot in EquipSlot.HAND_SLOTS:
		var item: ItemInstance = c.equipment().get_item(slot)
		if item and item.gear and item.gear_data.weapon_data \
				and not item.gear.rows_of(AttackRow.Kind.MELEE).is_empty():
			return true
	return false
