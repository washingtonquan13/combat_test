class_name Rest
extends RefCounted
## Resting, owned by the rest system (see docs/systems/rest.md). A rest
## is a night slept in a bed (Bed, right-click Sleep), with a job for
## each member picked first (NightScreen; the rules are Night's). Nothing
## about the party's state gates it: whoever is alive sleeps, the Downed
## included.
##
## Two places to sleep:
## - The inn, an area entered from the overworld (world/inn.tscn): a bed
##   costs gold (Bed.price), the meal is served, never ambushed.
## - Camp, anywhere else, with R (rest_key.gd): the party makes camp, the
##   screen goes black and the camp area loads (camp.gd). A SUPPLIES is
##   spent if the party has one; without, the night is a hungry one.
##   Where the world being left has a say in whether the camp is found
##   (duck-typed rest_ambush(); the overworld's rolls the district's
##   danger, see overworld.gd), the ambush comes in the night, and only a
##   watch sees it first. One night per camp; R again breaks camp, and
##   the party is back where it made it.
##
## A whole night repopulates the overworld's cleared encounters
## (OverworldEncounters.clear_all). There is no clock.

const SUPPLIES: ItemDefinition = preload("res://data/items/camp_supplies.tres")
## The camp's area id.
const CAMP_AREA := &"camp"
## The camp being made or stood in: {"from": area id, "supplied": bool,
## "ambush": {"group", "district"} or {}, "rested": bool}. A flag, so a
## save made at camp, or Retry on an ambush there, comes back to it.
const CAMP_FLAG := "rest/camp"
## Set by a made Cook roll or an inn's meal, eaten at the next fight's
## start (eat_before): Well Fed through it.
const FED_FLAG := "rest/fed"
## How many whole nights the party has slept: a merchant restocks when
## this has moved on since they last traded (Shop.current).
const NIGHTS_FLAG := "rest/nights"
## Loaded when eaten, not preloaded: the status scripts reach back to Rest
## (through Unit), and a preload here closes that loop.
const WELL_FED_PATH := "res://data/statuses/well_fed.tres"

## Where each member stood when camp was made (Unit -> Transform3D), to
## put them back on breaking it. Not saved: a load at camp breaks it to
## the area's ordinary arrival point.
static var _stood: Dictionary = {}


## Why a rest can't be taken now, or "" when it can.
static func blocked_reason() -> String:
	if CombatManager.any_combat_running() or not OverworldEncounters.pending().is_empty():
		return "You can't rest with enemies near."
	var mode := GameMode.current_mode()
	if mode != GameMode.Mode.EXPLORATION and mode != GameMode.Mode.OVERWORLD:
		return "You can't rest now."
	return ""


## R: make camp, or break the one the party is in.
static func rest_key() -> void:
	if WorldManager.current_world() is Camp:
		break_camp()
	else:
		make_camp()


## Spends the supplies, rolls the ambush and writes CAMP_FLAG; the
## journey itself is make_camp's. Returns the flag's value, or {} when
## refused. Split out so the bookkeeping can be checked without a trip.
static func plan_camp() -> Dictionary:
	var reason := blocked_reason()
	if reason != "":
		SystemLog.print(reason)
		return {}
	var world: Node = WorldManager.current_world()
	var area := WorldManager.current_area()
	var supplied := has_supplies()
	if supplied:
		PartyManager.inventory.consume(SUPPLIES)
	var ambush: Dictionary = {}
	if is_instance_valid(world) and world.has_method("rest_ambush"):
		ambush = world.rest_ambush()
	var plan := {
		"from": String(area.id) if area else "",
		"supplied": supplied,
		"ambush": ambush,
		"rested": false,
	}
	FlagManager.set_flag(CAMP_FLAG, plan)
	_stood.clear()
	for unit in PartyManager.members:
		if is_instance_valid(unit) and unit.is_inside_tree():
			_stood[unit] = unit.global_transform
	return plan


static func make_camp() -> void:
	if plan_camp().is_empty():
		return
	SystemLog.print("The party makes camp." if has_supplies_spent() else
		"The party makes camp with no %s." % SUPPLIES.item_name)
	WorldManager.travel_area(CAMP_AREA)


## Back to where camp was made, standing where they stood.
static func break_camp() -> void:
	# A pending fight is one walking in (Camp.ambush_now): it is met first.
	if CombatManager.any_combat_running() or not OverworldEncounters.pending().is_empty():
		SystemLog.print("You can't break camp with enemies near.")
		return
	var plan := camp()
	FlagManager.clear_flag(CAMP_FLAG)
	var from := StringName(plan.get("from", ""))
	if from == &"" or AreaDatabase.find(from) == null:
		from = &"overworld"
	var stood := _stood.duplicate()
	_stood.clear()
	WorldManager.behind_black(func() -> void:
		UIStack.close_all()
		WorldManager.load_area(from)
		for unit: Unit in stood:
			if is_instance_valid(unit) and unit.is_inside_tree():
				unit.global_transform = stood[unit])


## The camp under way, or {} with none.
static func camp() -> Dictionary:
	var value: Variant = FlagManager.get_flag(CAMP_FLAG, {})
	return value if value is Dictionary else {}


static func has_supplies_spent() -> bool:
	return bool(camp().get("supplied", false))


## Why a night can't be slept in bed now, or "" when it can.
static func sleep_blocked(bed: Bed) -> String:
	var reason := blocked_reason()
	if reason != "":
		return reason
	if bed.kind == Bed.INN:
		if not CurrencyManager.has_gold(bed.price):
			return "A bed here costs %d gold." % bed.price
		return ""
	var plan := camp()
	if plan.is_empty():
		return "Make camp first (R)."
	if plan.get("rested", false):
		return "The night is spent. Press R to break camp."
	return ""


## The night a bed offers the living party, every member asleep: an inn
## bed, or a bedroll at camp, hungry with no supplies spent, with the
## ambush the camp was found by still to come.
static func night_in(bed: Bed) -> Night:
	var living: Array[Unit] = []
	for unit in PartyManager.members:
		if is_instance_valid(unit) and unit.is_alive():
			living.append(unit)
	if bed.kind == Bed.INN:
		return Night.new(living, &"inn")
	var plan := camp()
	return Night.new(living, &"camp" if plan.get("supplied", false) else &"hungry",
		not (plan.get("ambush", {}) as Dictionary).is_empty())


## Sleeps the night out in bed, with the jobs night holds. Pays for an
## inn bed, rolls the night (Night.resolve), and sets the meal (FED_FLAG).
## At camp the night is the camp's one, and an ambush comes into it: seen
## by the watch, the night is to be slept again once it is beaten; unseen,
## after the cut-short night. A whole night (not cut short) brings the
## cleared encounters back and fills the benched demons. True when slept.
static func sleep(bed: Bed, night: Night, rng: RandomNumberGenerator = null) -> bool:
	var reason := sleep_blocked(bed)
	if reason != "":
		SystemLog.print(reason)
		return false
	if bed.kind == Bed.INN and bed.price > 0:
		CurrencyManager.spend_gold(bed.price)
	var result := night.resolve(rng)
	for line: String in result.lines:
		SystemLog.print(line)
	if result.fed:
		FlagManager.set_flag(FED_FLAG, true)
	var plan := camp()
	var ambush: Dictionary = plan.get("ambush", {}) if bed.kind != Bed.INN else {}
	if not plan.is_empty() and bed.kind != Bed.INN:
		plan.ambush = {}
		plan.rested = not result.spotted
		FlagManager.set_flag(CAMP_FLAG, plan)
	if not result.interrupted and not result.spotted:
		_fill_demons()
		OverworldEncounters.clear_all()
		FlagManager.set_flag(NIGHTS_FLAG, int(FlagManager.get_flag(NIGHTS_FLAG, 0)) + 1)
	if result.spotted:
		SystemLog.print("The watch rouses the camp: something comes through the dark.")
	elif result.interrupted:
		SystemLog.print("The night is torn open: the camp is set upon.")
	elif bed.kind == Bed.INN:
		SystemLog.print("The party sleeps at the inn, and wakes to a hot breakfast.")
	else:
		SystemLog.print("The night passes quietly.")
	if not ambush.is_empty():
		var world := WorldManager.current_world()
		if world is Camp:
			(world as Camp).ambush_now(ambush)
	return true


## The cook's meal, taken into the party's next fight: Well Fed on every
## member in it, and the meal is eaten. rest_key.gd calls it.
static func eat_before(turn_order: Array[Unit]) -> void:
	if not FlagManager.get_flag(FED_FLAG, false):
		return
	var eaters: Array[Unit] = []
	for unit in turn_order:
		if unit in PartyManager.members and unit.is_alive():
			eaters.append(unit)
	# A fight the party isn't in leaves the meal waiting.
	if eaters.is_empty():
		return
	FlagManager.clear_flag(FED_FLAG)
	for unit in eaters:
		unit.apply_status(load(WELL_FED_PATH))


## Benched demons are not at the fire, and rest whole on any full night.
static func _fill_demons() -> void:
	for demon in DemonRoster.all_owned():
		if not demon.is_dead and not DemonRoster.is_fielded(demon):
			demon.fill_pools()


static func has_supplies() -> bool:
	return PartyManager.inventory != null and PartyManager.inventory.has(SUPPLIES)


static func supplies_count() -> int:
	var total := 0
	if PartyManager.inventory:
		for item: ItemInstance in PartyManager.inventory.items():
			if item.definition == SUPPLIES:
				total += item.count
	return total
