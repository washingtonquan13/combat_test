extends AiTestCase
## A maintained spell (FpDrainBehavior) can be ended by hand, from the
## caster's side as well as the target's (MaintainedSpell): it comes off
## and its caster stops paying for it.

var SHIELD: Ability = load("res://data/abilities/shield.tres")


func run() -> void:
	var shielded: StatusEffect = (SHIELD.effects[0] as ApplyStatusEffect).status
	var upkeep: FpDrainBehavior = shielded.upkeep()
	var caster: Unit = spawn_unit(Unit.PLAYER_FACTION, 10, 10, 10, [melee()], Vector3.ZERO)
	var target: Unit = spawn_unit(Unit.PLAYER_FACTION, 10, 10, 10, [melee()], Vector3(2.0, 0.0, 0.0))
	target.apply_status(shielded, caster)
	var fp: int = caster.get_pool(StatIds.FP)

	for _i in upkeep.every_turns():
		target.tick_statuses()
	check("held on the target, it bills the caster",
		target.has_status(shielded) and caster.get_pool(StatIds.FP) == fp - upkeep.fp_per_turn,
		"FP %d of %d" % [caster.get_pool(StatIds.FP), fp])

	var held: Array[MaintainedSpell] = MaintainedSpell.of_unit(caster)
	check("the caster's portrait shows it, on the target, and may end it",
		held.size() == 1 and held[0].holder == target and held[0].can_end())
	held[0].end()
	fp = caster.get_pool(StatIds.FP)
	for _i in upkeep.every_turns():
		target.tick_statuses()
	check("ended from the caster, it is off and the caster pays no more",
		not target.has_status(shielded) and caster.get_pool(StatIds.FP) == fp
		and MaintainedSpell.of_unit(caster).is_empty() and MaintainedSpell.of_unit(target).is_empty())
	free_spawned()
