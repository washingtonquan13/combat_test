class_name LootRoller
extends RefCounted
## Rolls fresh drops: a base, its rarity, affixes or unique, sockets, all
## at one item level — a monster's (UnitDefinition.level) for what it
## leaves behind, the area's (AreaDefinition.level) for a chest. Static,
## like the databases it draws from.
##
## Everything that isn't gear (runes, the awl, scrolls, potions) drops as
## a single loose item instead, CURRENCY_CHANCE of the time.

const CURRENCY_CHANCE := 0.25

## Odds of each rarity for a gear drop. A unique roll with no unique at
## this level falls back to rare.
const RARITY_WEIGHTS: Dictionary = {
	GearState.Rarity.NORMAL: 60,
	GearState.Rarity.MAGIC: 30,
	GearState.Rarity.RARE: 9,
	GearState.Rarity.UNIQUE: 1,
}

## Per rarity: fewest and most affixes, and most of either kind.
const AFFIX_COUNTS: Dictionary = {
	GearState.Rarity.MAGIC: [1, 2, 1],
	GearState.Rarity.RARE: [2, 4, 2],
}

## A rare's name is one word from each.
const RARE_FIRST: Array[String] = [
	"Grim", "Ash", "Blood", "Bone", "Storm", "Dread", "Hollow", "Iron",
	"Raven", "Gloom", "Wrath", "Doom", "Pale", "Venom", "Cinder", "Night",
]
const RARE_SECOND: Array[String] = [
	"Fang", "Bite", "Ward", "Shell", "Grasp", "Song", "Veil", "Mark",
	"Hide", "Spike", "Coil", "Brand", "Howl", "Thorn", "Mantle", "Knell",
]


## count rolls at level, each a drop.
static func roll_many(level: int, count: int, rng: RandomNumberGenerator) -> Array[ItemInstance]:
	var drops: Array[ItemInstance] = []
	for i in count:
		var item := roll(level, rng)
		if item:
			drops.append(item)
	return drops


## One drop at level, or null when there is nothing to drop.
static func roll(level: int, rng: RandomNumberGenerator) -> ItemInstance:
	var gear: Array[ItemDefinition] = []
	var loose: Array[ItemDefinition] = []
	for definition in ItemDatabase.get_all():
		(gear if definition is GearItem else loose).append(definition)
	if not loose.is_empty() and (gear.is_empty() or rng.randf() < CURRENCY_CHANCE):
		return ItemInstance.new(loose[rng.randi_range(0, loose.size() - 1)])
	if gear.is_empty():
		return null

	var rarity: GearState.Rarity = _weighted_key(RARITY_WEIGHTS, rng)
	var item: ItemInstance
	if rarity == GearState.Rarity.UNIQUE:
		var uniques := UniqueDatabase.get_all().filter(func(u): return u.level <= level and u.base)
		if uniques.is_empty():
			rarity = GearState.Rarity.RARE
		else:
			var unique: UniqueItem = uniques[rng.randi_range(0, uniques.size() - 1)]
			item = ItemInstance.new(unique.base)
			item.gear.unique = unique
	if not item:
		item = ItemInstance.new(gear[rng.randi_range(0, gear.size() - 1)])
	var state: GearState = item.gear
	state.item_level = level
	state.rarity = rarity
	if AFFIX_COUNTS.has(rarity):
		roll_affixes(state, rng)
	if state.rarity == GearState.Rarity.RARE:
		state.rare_name = "%s %s" % [RARE_FIRST[rng.randi_range(0, RARE_FIRST.size() - 1)],
			RARE_SECOND[rng.randi_range(0, RARE_SECOND.size() - 1)]]
	state.identified = state.rarity == GearState.Rarity.NORMAL
	state.roll_sockets(rng)
	return item


## Knocks item down a rarity, the cost of breaking its locked container
## open (Breakable): rare becomes magic and keeps its first prefix and
## first suffix, magic becomes normal and keeps none. Normal has nothing
## to lose and a unique is left as it is, as is anything that isn't gear.
## True when it changed.
static func downgrade(item: ItemInstance) -> bool:
	var state: GearState = item.gear
	if state == null:
		return false
	match state.rarity:
		GearState.Rarity.RARE:
			var kept: Array[Affix] = []
			var kinds: Dictionary = {}
			for affix in state.affixes:
				if not kinds.has(affix.kind):
					kinds[affix.kind] = true
					kept.append(affix)
			state.affixes = kept
			state.rare_name = ""
			state.rarity = GearState.Rarity.MAGIC if not kept.is_empty() else GearState.Rarity.NORMAL
		GearState.Rarity.MAGIC:
			state.affixes.clear()
			state.rarity = GearState.Rarity.NORMAL
		_:
			return false
	if state.rarity == GearState.Rarity.NORMAL:
		state.identified = true
	return true


## Fills a copy's gear state with its rarity's number of affixes, by
## weight, one per group and no more prefixes or suffixes than the rarity
## allows. A magic or rare copy nothing can roll on comes out normal.
static func roll_affixes(gear: GearState, rng: RandomNumberGenerator) -> void:
	var counts: Array = AFFIX_COUNTS[gear.rarity]
	var target: int = rng.randi_range(counts[0], counts[1])
	var per_kind: int = counts[2]
	var pool := AffixDatabase.get_all().filter(func(a): return a.can_roll_on(gear))
	var taken: Dictionary = {}
	var kinds: Dictionary = {Affix.Kind.PREFIX: 0, Affix.Kind.SUFFIX: 0}
	gear.affixes.clear()
	while gear.affixes.size() < target:
		var options := pool.filter(func(a): return not taken.has(a.group) and kinds[a.kind] < per_kind)
		if options.is_empty():
			break
		var weights: Dictionary = {}
		for affix in options:
			weights[affix] = affix.weight
		var affix: Affix = _weighted_key(weights, rng)
		taken[affix.group] = true
		kinds[affix.kind] += 1
		gear.affixes.append(affix)
	gear.affixes.sort_custom(func(a, b): return a.kind < b.kind)
	if gear.affixes.is_empty():
		gear.rarity = GearState.Rarity.NORMAL


static func _weighted_key(weights: Dictionary, rng: RandomNumberGenerator) -> Variant:
	var total := 0
	for key in weights:
		total += weights[key]
	var pick := rng.randi_range(1, maxi(total, 1))
	for key in weights:
		pick -= weights[key]
		if pick <= 0:
			return key
	return weights.keys()[0]
