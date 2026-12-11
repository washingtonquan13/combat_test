extends AiTestCase
## A unit killed by a ledge is sent over it (Corpse.ledge_push): the body
## comes to rest on the ground below. With Corpse.ledge_falls off, or with
## no drop by it, it lies where it died.

const GOBLIN: UnitDefinition = preload("res://data/units/demons/goblin_rogue.tres")
const TOP: float = 3.0


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = _spawn_parent()
	var slab := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6, TOP, 6)
	shape.shape = box
	slab.add_child(shape)
	world.add_child(slab)
	# Its east edge at x = 23; open ground beyond.
	slab.global_position = Vector3(20, TOP * 0.5, 20)
	for i in 3:
		await get_tree().physics_frame

	var feet := Vector3(22.2, TOP, 20)
	var way: Vector3 = Corpse.ledge_push(slab, feet)
	check("a drop within reach is found, and it points at the edge", way.x > 0.9, str(way))
	check("the middle of the slab has no drop by it",
			Corpse.ledge_push(slab, Vector3(20, TOP, 20)) == Vector3.ZERO)
	Corpse.ledge_falls = false
	check("switched off, no drop is looked for", Corpse.ledge_push(slab, feet) == Vector3.ZERO)
	var stayed: float = await _die_at(world, feet)
	check("switched off, the body lies where it died", stayed > TOP - 0.5, "hips at y %.2f" % stayed)
	Corpse.ledge_falls = true
	var fell: float = await _die_at(world, feet)
	check("the body goes over the edge and lands below", fell < 1.0, "hips at y %.2f" % fell)
	# A killing blow (Blow) decides it: only a drop the blow points at counts.
	var away: float = await _die_at(world, feet, feet + Vector3.RIGHT)
	check("a blow away from the edge keeps the body up", away > TOP - 0.5, "hips at y %.2f" % away)
	var toward: float = await _die_at(world, feet, feet + Vector3.LEFT)
	check("a blow toward the edge sends it over", toward < 1.0, "hips at y %.2f" % toward)
	slab.queue_free()


## Kills a goblin standing at `feet`, by a blow from `struck_from` if one is
## given; the height its hips come to rest at.
func _die_at(world: Node, feet: Vector3, struck_from: Vector3 = Vector3.INF) -> float:
	for old in world.find_children("*", "Corpse", true, false):
		old.free()
	var unit: Unit = load("res://systems/unit_system/unit.tscn").instantiate()
	unit.definition = GOBLIN
	world.add_child(unit)
	unit.global_position = feet
	unit.rotation.y = PI * 0.5
	for i in 5:
		await get_tree().process_frame
	unit.global_position = feet
	var blow: Blow = null
	if struck_from != Vector3.INF:
		blow = Blow.struck(unit, struck_from, 8, DamageResolver.WoundType.CRUSHING)
	unit.take_damage(9999, false, blow)
	var corpse: Corpse = world.find_children("*", "Corpse", true, false)[0]
	var skeleton: Skeleton3D = corpse.find_children("*", "Skeleton3D", true, false)[0]
	var hips: int = skeleton.find_bone("Hips")
	var frames: int = 0
	while not corpse._parts.is_empty() and frames < 900:
		await get_tree().physics_frame
		frames += 1
	return (skeleton.global_transform * skeleton.get_bone_global_pose(hips).origin).y
