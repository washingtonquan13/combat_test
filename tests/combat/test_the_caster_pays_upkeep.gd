extends AiTestCase
## A maintained status (FpDrainBehavior) bills whoever cast it, not whoever
## it is on, every quiet round (RoundClock); it has no countdown of its own
## and ends when the caster can't pay. Each spell sets how often it charges.


func run() -> void:
	var upkeep := StatusEffect.new()
	upkeep.status_name = "Upkept"
	upkeep.default_duration = 2
	upkeep.behaviors = [FpDrainBehavior.new()]
	var caster: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	var target: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(3, 0, 0))
	caster.set_pool(StatIds.FP, 5)
	target.set_pool(StatIds.FP, 5)
	target.apply_status(upkeep, caster)
	for i in 3:
		RoundClock.tick()
	check("the caster paid 1 FP a round", caster.get_pool(StatIds.FP) == 2, "caster FP %d" % caster.get_pool(StatIds.FP))
	check("the one it is on paid nothing", target.get_pool(StatIds.FP) == 5, "target FP %d" % target.get_pool(StatIds.FP))
	check("it outlasts its duration while paid for", target.has_status(upkeep))
	caster.set_pool(StatIds.FP, 0)
	RoundClock.tick()
	check("it ends when the caster can't pay", not target.has_status(upkeep))
	var slow := StatusEffect.new()
	slow.status_name = "Upkept a minute"
	var drain := FpDrainBehavior.new()
	drain.every_seconds = 60
	slow.behaviors = [drain]
	caster.set_pool(StatIds.FP, 5)
	target.apply_status(slow, caster)
	for i in 9:
		RoundClock.tick()
	check("a once-a-minute upkeep is free for 9 rounds", caster.get_pool(StatIds.FP) == 5, "caster FP %d" % caster.get_pool(StatIds.FP))
	RoundClock.tick()
	check("and charged on the 10th (60 s)", caster.get_pool(StatIds.FP) == 4, "caster FP %d" % caster.get_pool(StatIds.FP))
	free_spawned()
