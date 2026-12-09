extends AiTestCase
## A killed unit's body goes limp (Corpse._fall) and from then on only the
## ragdoll poses it: the death clip its animator started does not play
## over it, so the body never jumps between two poses, and it lies as it
## fell.

const GOBLIN: UnitDefinition = preload("res://data/units/demons/goblin_rogue.tres")
## Further than a falling body's hips move in one frame, metres.
const JUMP: float = 0.25


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = _spawn_parent()
	for old in world.find_children("*", "Corpse", true, false):
		old.free()
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = GOBLIN
	world.add_child(unit)
	unit.global_position = Vector3(3, 0, 2)
	_spawned.append(unit)
	for i in 10:
		await get_tree().process_frame
	unit.take_damage(9999)
	var found: Array = world.find_children("*", "Corpse", true, false)
	check("a killed unit leaves a corpse", found.size() == 1)
	if found.size() != 1:
		return
	var corpse: Corpse = found[0]
	var skeleton: Skeleton3D = corpse.find_children("*", "Skeleton3D", true, false)[0]
	var hips: int = skeleton.find_bone("Hips")
	var last: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(hips).origin
	var worst: float = 0.0
	var frames: int = 0
	var rested: int = 0
	while rested < 40 and frames < 900:
		await get_tree().process_frame
		frames += 1
		if not corpse.is_physics_processing():
			rested += 1
		var now: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(hips).origin
		worst = maxf(worst, now.distance_to(last))
		last = now
	check("it comes to rest", rested >= 40)
	check("and never jumps between two poses on the way", worst < JUMP, "worst step %.2f m" % worst)
