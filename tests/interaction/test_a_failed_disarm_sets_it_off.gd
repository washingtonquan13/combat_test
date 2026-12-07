extends AiTestCase
## Disarm (DisarmTrapInteraction) is offered only on a found trap that can
## still go off, needs a Trap Disarm Toolkit, and rolls Traps: success
## makes the trap safe and shows it broken, failure spends the kit and
## sets the trap off on the one disarming it.

const PLATE: PackedScene = preload("res://systems/interaction_system/props/pressure_plate.tscn")


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 30, [melee()], Vector3(5, 0, 0))
	var safe: Node3D = _plate(Vector3(30, 0, 0))
	var bad: Node3D = _plate(Vector3(-30, 0, 0))
	var disarm := DisarmTrapInteraction.new()
	var kit := DisarmTrapInteraction.TOOLKIT
	var bag: ItemContainer = PartyManager.inventory
	bag.consume(kit)
	bag.consume(kit)
	await get_tree().physics_frame

	check("unfound, there is nothing to disarm", not disarm.is_available(ada, safe))
	Hidden.find_on(safe).reveal()
	Hidden.find_on(bad).reveal()
	check("found, it can be disarmed", disarm.is_available(ada, safe))

	disarm.execute(ada, safe)
	check("no toolkit, no attempt", Trap.find_on(safe).is_live())

	var target: int = SkillCalculator.get_skill_level(ada.character, DisarmTrapInteraction.SKILL).skill_level
	bag.add(ItemInstance.new(kit, 2))
	disarm.rng = _seeded(target, true)
	await disarm.execute(ada, safe)
	var trap: Trap = Trap.find_on(safe)
	check("a good roll disarms it", trap.disarmed and not trap.fired)
	check("and it shows broken", not safe.get_node(^"Armed").visible and safe.get_node(^"Broken").visible)
	check("the kit is kept", bag.count_of(kit) == 2)
	check("a disarmed trap offers no Disarm", not disarm.is_available(ada, safe))

	ada.global_position = bad.global_position + Vector3(1.2, 0, 0)
	var before: int = ada.get_pool(StatIds.HP)
	disarm.rng = _seeded(target, false)
	await disarm.execute(ada, bad)
	check("a bad roll sets it off", Trap.find_on(bad).fired)
	check("on the one disarming it", ada.get_pool(StatIds.HP) < before)
	check("and spends a kit", bag.count_of(kit) == 1)
	check("there is no second try", not disarm.is_available(ada, bad))
	bag.consume(kit)


func _plate(at: Vector3) -> Node3D:
	var plate: Node3D = PLATE.instantiate()
	_root.add_child(plate)
	plate.global_position = at
	return plate


## Dice that, rolled against target, succeed (or fail).
func _seeded(target: int, success: bool) -> RandomNumberGenerator:
	for seed in 1000:
		var probe := RandomNumberGenerator.new()
		probe.seed = seed
		if SuccessRoll.roll_vs(target, probe).success == success:
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			return rng
	return null
