extends AiTestCase
## The aim preview of a throw is the curve the thing flies (the "flight"
## indicator), and ThrowAbility.flight_path cuts that curve at the first
## solid thing in its way, so a throw a wall will stop shows it.

const POTION: ItemDefinition = preload("res://data/items/healing_potion.tres")
const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")



func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(0, 0, 0))
	var bag := ItemContainer.new()
	var stack := ItemInstance.new(SWORD)
	bag.add(stack)
	var throw: ThrowAbility = ThrowAbility.bound(ada, stack, bag)
	var ids: Array[StringName] = throw.indicator_ids()
	check("a throw is previewed as a flight, not a straight shot",
			ids.has(&"flight") and not ids.has(&"line_of_sight"), str(ids))

	var spot := Vector3(4, 0, 0)
	await get_tree().physics_frame
	var open: Dictionary = throw.flight_path(ada, spot)
	var points: PackedVector3Array = open["points"]
	var top: float = 0.0
	for p in points:
		top = maxf(top, p.y)
	check("over open ground the curve reaches the aim point", not open["stopped"]
			and points[points.size() - 1].distance_to(throw.flight_end(ada, spot)) < ThrowAbility.FLIGHT_STOP_SLACK)
	check("and it is a curve: it rises above both ends", top > points[0].y + 0.1, str(top))

	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.3, 6.0, 4.0)
	shape.shape = box
	wall.add_child(shape)
	ada.get_parent().add_child(wall)
	wall.global_position = Vector3(2, 3, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var blocked: Dictionary = throw.flight_path(ada, spot)
	var cut: PackedVector3Array = blocked["points"]
	check("a wall in the way stops the curve at the wall", blocked["stopped"]
			and cut[cut.size() - 1].x < 2.0, str(cut[cut.size() - 1]))
	wall.queue_free()

	# A potion bursts over an area: the ring stays, the straight line goes.
	var potion := ItemInstance.new(POTION)
	bag.add(potion)
	var lob: ThrowAbility = ThrowAbility.bound(ada, potion, bag)
	var ring := AreaIndicator.new()
	ada.get_parent().add_child(ring)
	ring._update_line(ada, lob, spot)
	check("a thrown potion has the arc and no straight line beside it",
			lob.indicator_ids().has(&"flight") and not ring._line_mesh.visible)
	ring.queue_free()
