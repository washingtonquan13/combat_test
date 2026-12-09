extends AiTestCase
## An empty-handed unit's blows alternate: its first punch plays a punch
## clip, its next a kick (AnimationPhase.animation_variants, the turn kept
## per unit by UnitAnimator).


func run() -> void:
	var fighter: Unit = spawn_unit(&"player", 12, 10, 10, [melee()], Vector3.ZERO)
	await get_tree().process_frame
	var punch: Ability = fighter.combat_abilities()[0]
	var animator: Node = fighter.get_node("UnitAnimator")
	var shown: Array[String] = []
	for blow in 2:
		animator._on_ability_use_started(fighter, null, punch)
		shown.append(String(animator.playback.current_animation))
	check("the first blow is a punch", shown[0] == "Unarmed/Jab_Right", "got %s" % [shown])
	check("the next is a kick", shown[1] == "Unarmed/Front_Kick", "got %s" % [shown])
	free_spawned()
