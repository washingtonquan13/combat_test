extends AiTestCase
## A Character with no Unit reads the same sheet as a Unit with the same
## stats and gear: what the character sheet shows for a party member
## travelling the overworld, whose group has no bodies. Built the same
## way twice, once spawned and once bare, and compared number by number.


func wants_world() -> bool:
	return true


func run() -> void:
	var gear: Dictionary = {
		EquipSlot.Slot.SET_1_MAIN_HAND: "res://data/items/iron_sword.tres",
		EquipSlot.Slot.SET_1_OFF_HAND: "res://data/items/wooden_shield.tres",
		EquipSlot.Slot.CHEST_ARMOR: "res://data/items/ranger_garb.tres",
	}
	var unit: Unit = spawn_unit(&"player", 12, 13, 12, [melee()], Vector3.ZERO)
	var bare := Character.new()
	bare.stats().set_base(StatIds.ST, 12)
	bare.stats().set_base(StatIds.DX, 13)
	bare.abilities = unit.abilities
	for slot in gear:
		unit.equip_item(slot, ItemInstance.new(load(gear[slot])))
		bare.equipment().equip(slot, ItemInstance.new(load(gear[slot])))

	check("a bare Character has no body", bare.body == null and not bare.is_inside_tree())
	var mine: CharacterCombatMath = bare.combat_math()
	for id in [StatIds.ST, StatIds.DX, StatIds.BASIC_SPEED, StatIds.DR]:
		check_equalf("%s matches" % id, bare.stats().get_value(id), unit.get_stat(id))
	check("Dodge matches", mine.dodge_target() == unit.dodge_target(),
		"bare %d, unit %d" % [mine.dodge_target(), unit.dodge_target()])
	check("Parry matches", mine.parry_target(null) == unit.parry_target(null),
		"bare %d, unit %d" % [mine.parry_target(null), unit.parry_target(null)])
	check("Block matches", mine.block_target() == unit.block_target(),
		"bare %d, unit %d" % [mine.block_target(), unit.block_target()])
	var names: Callable = func(list: Array) -> Array: return list.map(func(a): return a.ability_name)
	check("the same attacks are offered", names.call(mine.combat_abilities()) == names.call(unit.combat_abilities()),
		"bare %s, unit %s" % [names.call(mine.combat_abilities()), names.call(unit.combat_abilities())])
	var shown: Array = []
	for ability in mine.combat_abilities():
		var effect: GearDamageEffect = CharacterCombatMath.gear_effect(ability)
		if effect and effect.row:
			shown.append(effect.row.describe_damage(bare) == effect.row.describe_damage(unit.character))
	check("every attack describes the same damage", not shown.is_empty() and not shown.has(false), "%s" % [shown])
	check("the same to-hit before a target", mine.base_to_hit(mine.combat_abilities()[0])
		== unit.character.combat_math().base_to_hit(unit.combat_abilities()[0]))
	bare.free()
