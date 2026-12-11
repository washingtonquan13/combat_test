class_name GearDamageEffect
extends AbilityEffect
## Rolls damage from one AttackRow — a line of the held weapon's table,
## or of the body's natural attacks — instead of a fixed bonus baked
## into the ability itself (see StDamageEffect).
##
## Authored with no row, this is the generic "melee" or "ranged" attack
## (basic_attack_melee/ranged.tres): Unit.combat_abilities() turns it
## into one copy per row the unit can actually use, each bound to its
## row, and those copies are what the hotbar and the AI pick from. Used
## directly, unbound, it attacks with the unit's first row of its
## category.
##
## Nothing to attack with: a GURPS punch, thr-1 crushing (B271). That
## includes ranged with no ranged rows, which still punches at range,
## exactly as before rows existed.

enum WeaponCategory { MELEE, RANGED }

@export var category: WeaponCategory = WeaponCategory.MELEE
## Which row this attack is. Null on the generic template — see above.
@export var row: AttackRow
## Bound to the off-hand weapon's row: UnitCombat.to_hit_target takes
## OFF_HAND_PENALTY.
@export var off_hand: bool = false

const PUNCH: AttackRow = preload("res://data/attacks/punch.tres")


func apply(attacker: Unit, target, ability: Ability, is_critical: bool) -> Dictionary:
	return commit(attacker, target, ability, is_critical, resolve(attacker, target, ability, is_critical))


## One injury per hit in "injuries": rapid fire lands several, and each
## rolls and meets DR on its own (B379), so armor stops a burst one
## bullet at a time.
func resolve(attacker: Unit, target, ability: Ability, is_critical: bool) -> Dictionary:
	if not (target is Unit or target is Breakable):
		return {}

	var attack: AttackRow = row_for(attacker.character)
	var halved: bool = attack.is_past_half_damage(attacker, target)
	var location: HitLocation = attacker.hit_location_for(ability) if target is Unit else null
	var injuries: Array[int] = []
	var raws: Array[int] = []
	var raw_total: int = 0
	var applied_total: int = 0
	for _hit in maxi(attacker.attack_hits(), 1):
		# Critical hit: ignores DR entirely and deals guaranteed max
		# damage (see UnitCombat.max_damage) — no second roll, staying
		# consistent with this project's fast/not-roll-heavy combat goal.
		var raw_damage: int = attack.roll(attacker.character, is_critical)
		if halved:
			raw_damage = raw_damage / 2
		var applied: int = DamageResolver.injury(raw_damage, target, attack.wound_type, attack.armor_divisor, is_critical, false, location)
		injuries.append(applied)
		raws.append(raw_damage)
		raw_total += raw_damage
		applied_total += applied

	return {"raw_damage": raw_total, "damage": applied_total, "injuries": injuries, "raws": raws}


## The `n`th hit of a resolved plan on its own, for an attack whose hits
## land one per impact (UnitCombat.use_ability). Empty past the last.
static func hit_plan(plan: Dictionary, n: int) -> Dictionary:
	if plan.is_empty() or n >= plan.injuries.size():
		return {}
	var injury: int = plan.injuries[n]
	var raw: int = plan.raws[n]
	return {"raw_damage": raw, "damage": injury, "injuries": [injury] as Array[int], "raws": [raw] as Array[int]}


func commit(attacker: Unit, target, _ability: Ability, is_critical: bool, plan: Dictionary) -> Dictionary:
	if plan.is_empty():
		return {}
	if target is Breakable:
		target.struck_by(attacker)
	if target is Unit:
		var attack: AttackRow = row_for(attacker.character)
		for i in plan.injuries.size():
			target.take_damage(plan.injuries[i], is_critical, Blow.struck(target,
					attacker.global_position, plan.raws[i], attack.wound_type, attacker, attack.death_push))
		return {"raw_damage": plan.raw_damage, "damage": plan.damage}
	for applied in plan.injuries:
		target.take_damage(applied, is_critical)
	return {"raw_damage": plan.raw_damage, "damage": plan.damage}


func kind() -> AttackRow.Kind:
	return AttackRow.Kind.MELEE if category == WeaponCategory.MELEE else AttackRow.Kind.RANGED


## The bound row, else the attacker's first of this category, else a
## punch. Needs no body.
func row_for(attacker: Character) -> AttackRow:
	if row:
		return row
	var rows: Array[AttackRow] = attacker.combat_math().attack_rows(kind())
	return rows[0] if not rows.is_empty() else PUNCH


func located_wound_type(attacker: Character) -> int:
	return row_for(attacker).wound_type


func harms() -> bool:
	return true


func describe() -> String:
	if row:
		return "%s: %s damage" % [row.label, row.describe_damage()]
	var label := "Melee" if category == WeaponCategory.MELEE else "Ranged"
	return "%s weapon damage" % label


## Mirrors apply() without rolling — see AbilityEffect.expected_damage.
## One hit's worth: the AI does not count on rapid fire landing more.
func expected_damage(attacker: Unit, target: Unit = null, location: HitLocation = null) -> float:
	var attack: AttackRow = row_for(attacker.character)
	var damage: float = attack.expected_damage(attacker.character, target, location)
	return damage / 2.0 if attack.is_past_half_damage(attacker, target) else damage
