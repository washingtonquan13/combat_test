extends AiTestCase
## Away from a fight, RoundClock's quiet rounds are a unit's turns: a
## status runs out after its duration in them, as it would in a fight.


func run() -> void:
	var weakened: StatusEffect = load("res://data/statuses/weakened.tres")
	var unit: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	unit.apply_status(weakened)
	check("(not in a fight)", not unit.in_combat())
	for i in weakened.default_duration - 1:
		RoundClock.tick()
	check("still on a round short of its duration", unit.has_status(weakened))
	RoundClock.tick()
	check("gone after %d quiet rounds" % weakened.default_duration, not unit.has_status(weakened))
	free_spawned()
