extends AiTestCase
## Resting (docs/systems/rest.md): a night in an inn bed is paid for, gives
## back its share and more with FP whole, picks the Downed up (who can
## only sleep) and serves the meal, which the party's next fight eats; a
## bedroll needs a camp, has no cook hungry, gives a quarter hungry and a half supplied, less
## to whoever works the night, and one night per camp; every whole night
## empties the overworld's cleared encounter counts. The trip to the camp
## and its ambush are the random encounter suite's
## (test_a_random_encounter_is_fought.gd).


func wants_world() -> bool:
	return true


func run() -> void:
	var saved_groups: Array[PartyGroup] = PartyManager.groups.duplicate()
	var saved_active: PartyGroup = PartyManager.active_group
	var saved_bag := PartyManager.inventory.save_state()
	var saved_flags := FlagManager.save_state()
	PartyManager.groups = [] as Array[PartyGroup]
	PartyManager.active_group = null
	PartyManager.inventory.clear()

	var a: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	var b: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(2.0, 0.0, 0.0))
	PartyManager.add_member(a)
	PartyManager.add_member(b)
	check("SETUP: resting is allowed here", Rest.blocked_reason() == "", Rest.blocked_reason())

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var saved_gold: int = CurrencyManager.gold
	var inn := Bed.new()
	inn.kind = Bed.INN
	inn.price = 10
	CurrencyManager.gold = 15
	a.set_pool(StatIds.HP, 2)
	b.set_pool(StatIds.HP, -3)
	b.apply_status(UnitCombat.downed_status())
	a.set_pool(StatIds.FP, 1)
	FlagManager.set_flag(OverworldEncounters.CLEARED_PREFIX + "TestWilds", 2)
	var inn_night := Rest.night_in(inn)
	check("the Downed can only sleep", inn_night.offered_to(b) == [Night.SLEEP])
	check("an inn bed is slept in", Rest.sleep(inn, inn_night, rng))
	check("and paid for", CurrencyManager.gold == 5, "%d" % CurrencyManager.gold)
	check("and gives back at least the bed's share", a.get_pool(StatIds.HP) >= 2 + 15,
		"%d" % a.get_pool(StatIds.HP))
	check("and gives a sleeper's FP back whole", a.get_pool(StatIds.FP) == floori(a.get_stat(StatIds.FP)),
		"%d" % a.get_pool(StatIds.FP))
	check("and picks the Downed up", not b.is_downed())
	check("and the meal is served", FlagManager.get_flag(Rest.FED_FLAG, false))
	Rest.eat_before([] as Array[Unit])
	check("a fight without the party leaves the meal", FlagManager.get_flag(Rest.FED_FLAG, false))
	Rest.eat_before([a] as Array[Unit])
	check("the party's next fight eats it: Well Fed",
		a.has_status(load(Rest.WELL_FED_PATH)) and not FlagManager.get_flag(Rest.FED_FLAG, false))
	check("and the wilds fill again", OverworldEncounters.cleared_in("TestWilds") == 0)
	check("with no gold left for one, the inn refuses", Rest.sleep_blocked(inn) != "")

	var roll := Bed.new()
	check("a bedroll needs a camp", Rest.sleep_blocked(roll) != "")
	check("a hungry night has nothing to cook", not (Night.COOK in Night.new([a], &"hungry").offered()))
	a.set_pool(StatIds.HP, 2)
	b.set_pool(StatIds.HP, 2)
	var plan := Rest.plan_camp()
	check("camp without supplies is still made", not plan.is_empty() and not plan.supplied)
	_unfound(plan)
	var night := Rest.night_in(roll)
	night.jobs[b] = Night.TEND
	check("Rest.sleep", Rest.sleep(roll, night, rng))
	check("a hungry night gives back at least a quarter", a.get_pool(StatIds.HP) >= 2 + 5,
		"%d" % a.get_pool(StatIds.HP))
	check("the one who works recovers less, and rolls no HT", b.get_pool(StatIds.HP) == 2 + 3,
		"%d" % b.get_pool(StatIds.HP))
	check("one night per camp", Rest.sleep_blocked(roll) != "")

	var supplies := ItemInstance.new(Rest.SUPPLIES)
	supplies.count = 2
	PartyManager.inventory.add(supplies)
	plan = Rest.plan_camp()
	check("camp with supplies spends one", plan.supplied and Rest.supplies_count() == 1,
		"%d" % Rest.supplies_count())
	_unfound(plan)
	a.set_pool(StatIds.HP, 2)
	Rest.sleep(roll, Rest.night_in(roll), rng)
	check("and the night gives back at least half", a.get_pool(StatIds.HP) >= 2 + 10,
		"%d" % a.get_pool(StatIds.HP))
	inn.free()
	roll.free()
	CurrencyManager.gold = saved_gold

	PartyManager.groups = saved_groups
	PartyManager.active_group = saved_active
	PartyManager.inventory.load_state(saved_bag)
	FlagManager.load_state(saved_flags)
	free_spawned()


## The ambush is the random encounter suite's: this camp is not found.
func _unfound(plan: Dictionary) -> void:
	plan.ambush = {}
	FlagManager.set_flag(Rest.CAMP_FLAG, plan)
