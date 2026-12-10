extends AiTestCase
## An attack goes where it was aimed (AbilityAction.struck_point): the
## chest by default, the head when the head is aimed at, the same on a
## miss; and a throw at a body flies to that part before it
## drops (ThrowAbility.via_for). Shots and throws used to end at the feet.


func wants_world() -> bool:
	return true


func run() -> void:
	var head_toggle: Ability = UnitCombat.AIM_TOGGLES[1]
	var attacker: Unit = spawn_unit(&"player", 10, 12, 10, [ranged()], Vector3.ZERO)
	var target: Unit = spawn_unit(&"enemy", 10, 10, 30, [melee()], Vector3(0.0, 0.0, 6.0))
	await get_tree().physics_frame
	var chest: Vector3 = target.anchor(CharacterModel.Anchor.CHEST)
	var head: Vector3 = target.anchor(CharacterModel.Anchor.HEAD)

	var action := AbilityAction.new(attacker, target, ranged(), {})
	action.hit = true
	check("a hit goes to the chest", action.struck_point().distance_to(chest) < 0.05,
		"%s vs %s" % [action.struck_point(), chest])
	check("a throw at a body flies to it", ThrowAbility.via_for(action) is Vector3
		and ThrowAbility.via_for(action).y > target.global_position.y + 0.5)

	action.location = head_toggle.hit_location
	check("aimed at the head it goes to the head", action.struck_point().distance_to(head) < 0.05,
		"%s vs %s" % [action.struck_point(), head])

	action.hit = false
	check("a miss goes to the aimed part too", action.struck_point().distance_to(head) < 0.05,
		"%s vs %s" % [action.struck_point(), head])
	free_spawned()
