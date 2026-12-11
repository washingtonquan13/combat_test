extends AiTestCase
## Affixes: per-rarity counts and caps, never above the item's level. An
## unidentified copy's affixes do nothing until identified, worn or not.
## Everything rolled saves. Only gear carries gear state.


func wants_world() -> bool:
	return true


func run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var rolls: Array[ItemInstance] = LootRoller.roll_many(3, 400, rng)
	check("no affix above its item's level", rolls.all(func(i):
		return i.gear == null or i.gear.affixes.all(func(a): return a.level <= 3)))
	check("magic 1-2, rare 2-4, never past the per-kind cap", rolls.all(func(i):
		var g: GearState = i.gear
		if g == null:
			return true
		var caps: Array = LootRoller.AFFIX_COUNTS.get(g.rarity, [0, 0, 0])
		return g.affixes.is_empty() if caps[1] == 0 else (g.affixes.size() >= caps[0]
			and g.affixes.size() <= caps[1] and g.prefixes().size() <= caps[2] and g.suffixes().size() <= caps[2])))

	var sword := ItemInstance.new(load("res://data/items/iron_sword.tres"))
	sword.gear.rarity = GearState.Rarity.RARE
	sword.gear.item_level = 5
	sword.gear.affixes.assign([AffixDatabase.find(&"keen"), AffixDatabase.find(&"of_the_bear")])
	sword.gear.rare_name = "Grim Fang"
	sword.gear.identified = false
	var hand := EquipSlot.new()
	hand.slot_type = GearItem.SlotType.HAND
	var damage: int = sword.gear.attacks()[0].damage_bonus
	check("unidentified: no damage bonus, and no slot takes it", sword.gear.attacks()[0].damage_bonus == damage
		and sword.gear.modifiers().is_empty() and not hand.accepts(sword))
	sword.gear.identify()
	check("identified: +2 damage, +1 ST, and it can be worn", sword.gear.attacks()[0].damage_bonus == damage + 2
		and sword.gear.modifiers().size() == 2 and hand.accepts(sword))
	hand.free()

	sword.gear.identified = false
	var saved: Dictionary = sword.to_dict()
	var loaded := ItemInstance.from_dict(JSON.parse_string(JSON.stringify(saved)))
	check("affixes, level, name and identified survive a save", loaded.gear.affixes == sword.gear.affixes
		and loaded.gear.item_level == 5 and loaded.gear.rare_name == "Grim Fang" and not loaded.gear.identified,
		"saved %s" % saved)
	var widow := ItemInstance.new(load("res://data/items/iron_sword.tres"))
	widow.gear.unique = UniqueDatabase.find(&"widows_kiss")
	widow.gear.rarity = GearState.Rarity.UNIQUE
	check("a unique survives a save",
		ItemInstance.from_dict(JSON.parse_string(JSON.stringify(widow.to_dict()))).gear.unique == widow.gear.unique)

	# Only gear carries gear state; weight is every definition's own.
	var potion := ItemInstance.new(load("res://data/items/mana_potion.tres"))
	check("a potion has no gear state and weighs the default; a sword weighs its own",
		potion.gear == null and potion.weight() == ItemInstance.DEFAULT_WEIGHT
		and widow.weight() == widow.definition.weight and widow.definition.weight > 0.0)
	# A save entry as the game writes it: the gear keys beside the id.
	var old := ItemInstance.from_dict({"id": "iron_sword", "rarity": GearState.Rarity.MAGIC, "ilvl": 4,
		"affixes": ["keen"], "identified": false, "sockets": 1, "runes": ["iron_rune"]})
	check("a saved entry loads into the copy's gear state", old.gear.rarity == GearState.Rarity.MAGIC
		and old.gear.item_level == 4 and old.gear.affixes == [AffixDatabase.find(&"keen")]
		and not old.gear.identified and old.gear.sockets == 1 and old.gear.runes.size() == 1
		and old.to_dict().keys() == ["id", "rarity", "ilvl", "affixes", "identified", "sockets", "runes"],
		"saved %s" % old.to_dict())
