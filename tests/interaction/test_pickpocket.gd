extends AiTestCase
## Pickpocket (PickpocketInteraction): a won lift moves that one item from
## the victim's pockets into the party bag and changes nothing else; a lost
## one takes nothing, stands the thief up and turns the victim on it.


func run() -> void:
	_a_won_lift_takes_the_item()
	_a_lost_lift_is_caught()


func _a_won_lift_takes_the_item() -> void:
	var thief: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var victim: Unit = spawn_unit(&"neutral", 10, 10, 20, [melee()], Vector3(0.0, 0.0, 0.8))
	thief.sneaking = true
	_fill(victim)
	var potion: ItemInstance = victim.pockets().items()[0]
	var bag: ItemContainer = PartyManager.inventory
	var bag_before: int = bag.items().size()

	var taken: bool = PickpocketInteraction.steal(thief, victim, potion, _dice(thief, victim, potion, true))
	check("a won lift takes it", taken)
	check("into the bag", bag.has_instance(potion) and bag.items().size() == bag_before + 1)
	check("out of the pockets, the rest left", not victim.pockets().items().has(potion)
			and victim.pockets().items().size() == 1)
	check("and nothing else: still sneaking, unnoticed, no fight", thief.is_sneaking()
			and not victim.awareness().is_aware_of(thief) and not victim.is_hostile_to(thief)
			and not CombatManager.any_combat_running())
	bag.remove(potion)
	free_spawned()


func _a_lost_lift_is_caught() -> void:
	var thief: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3.ZERO)
	var victim: Unit = spawn_unit(&"neutral", 10, 10, 20, [melee()], Vector3(0.0, 0.0, 0.8))
	thief.sneaking = true
	_fill(victim)
	var potion: ItemInstance = victim.pockets().items()[0]
	var bag_before: int = PartyManager.inventory.items().size()

	var taken: bool = PickpocketInteraction.steal(thief, victim, potion, _dice(thief, victim, potion, false))
	check("a lost lift takes nothing", not taken and victim.pockets().items().size() == 2
			and PartyManager.inventory.items().size() == bag_before)
	check("the thief is seen and stands up", not thief.is_sneaking() and not thief.is_hidden()
			and victim.awareness().is_aware_of(thief))
	check("the victim turns on it", victim.is_hostile_to(thief) and victim.in_combat())
	for encounter in CombatManager.encounters.duplicate():
		if is_instance_valid(encounter) and encounter.is_running:
			encounter.finish(&"")
	free_spawned()


## A potion and a sword, in place of the drop rolls.
func _fill(victim: Unit) -> void:
	victim.pockets().load_state({"items": [{"id": &"healing_potion"}, {"id": &"iron_sword"}]})


## Dice that make the lift succeed (or fail), rolled the way steal rolls:
## the thief's roll first, then the victim's.
func _dice(thief: Unit, victim: Unit, item: ItemInstance, win: bool) -> RandomNumberGenerator:
	var mine: int = PickpocketInteraction.target_for(thief, item)
	var theirs: int = PickpocketInteraction.perception_of(victim)
	for seed in 5000:
		var probe := RandomNumberGenerator.new()
		probe.seed = seed
		var a: Dictionary = SuccessRoll.roll_vs(mine, probe)
		if DetectionManager.sneaker_hides(a, SuccessRoll.roll_vs(theirs, probe)) == win:
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			return rng
	return null
