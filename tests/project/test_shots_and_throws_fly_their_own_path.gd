extends AiTestCase
## An arrow's line of fire is its arc (ArcShot, AttackRow.arc): it clears
## low cover that stops a gun's straight line. A thrown thing's size is
## swept along its flight, and that sweep is the throw's rule as well as
## its preview (ThrowPath).

const CRATE: PackedScene = preload("res://systems/interaction_system/props/crate.tscn")


func run() -> void:
	var archer: Unit = spawn_unit(&"player", 12, 12, 20, [melee()], Vector3(0, 0, 0))
	var foe: Unit = spawn_unit(&"enemy", 10, 10, 20, [melee()], Vector3(12, 0, 0))
	archer.equip_item(EquipSlot.Slot.SET_1_MAIN_HAND, ItemInstance.new(load("res://data/items/longbow.tres")))
	var bow: Ability = _shot_of(archer)
	check("a bow's shot is bound with its arc", bow != null and bow.targeting.shot is ArcShot)
	archer.unequip_item(EquipSlot.Slot.SET_1_MAIN_HAND)
	archer.equip_item(EquipSlot.Slot.SET_1_MAIN_HAND, ItemInstance.new(load("res://data/items/rifle.tres")))
	var gun: Ability = _shot_of(archer)
	check("a gun's shot is straight", gun != null and gun.targeting.shot == null)
	if bow == null or gun == null:
		return

	# Cover in the middle, as tall as the two of them.
	var eye: float = LineOfSight.shot_from(archer).y
	var top: float = maxf(eye, foe.body_shape().sight_points().reduce(func(a, p): return maxf(a, p.y), 0.0)) + 0.1
	var cover: StaticBody3D = _box(Vector3(0.3, top, 6.0), Vector3(6, top * 0.5, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("the arrow clears cover as tall as the archer",
			bow.targeting.check(archer, foe) == AbilityTargeting.Reach.OK, str(bow.targeting.check(archer, foe)))
	check("the bullet does not",
			gun.targeting.check(archer, foe) == AbilityTargeting.Reach.BLOCKED, str(gun.targeting.check(archer, foe)))
	var drawn: PackedVector3Array = bow.targeting.shot.points(archer, foe)
	var peak: float = 0.0
	for p in drawn:
		peak = maxf(peak, p.y)
	check("and the line drawn is the curve that cleared it", peak > top, "%.2f over %.2f" % [peak, top])
	cover.queue_free()
	var wall: StaticBody3D = _box(Vector3(0.3, 8.0, 6.0), Vector3(6, 4, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("a wall stops the arrow", bow.targeting.check(archer, foe) == AbilityTargeting.Reach.BLOCKED)
	wall.queue_free()
	foe.global_position = Vector3(30, 0, 30)

	# A doorway 0.6 m wide: a knife's flight passes it, a crate's does not.
	var left: StaticBody3D = _box(Vector3(0.3, 6.0, 4.0), Vector3(2.5, 3, -2.3))
	var right: StaticBody3D = _box(Vector3(0.3, 6.0, 4.0), Vector3(2.5, 3, 2.3))
	var spot := Vector3(4, 0, 0)
	var crate: MovableProp = CRATE.instantiate()
	# No loot: its weight, and so its range, is the same every run.
	for stash in crate.find_children("*", "StashComponent", true, false):
		stash.loot_rolls = 0
	archer.get_parent().add_child(crate)
	crate.global_position = Vector3(1, 0, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var bag := ItemContainer.new()
	var knife := ItemInstance.new(load("res://data/items/iron_sword.tres"))
	bag.add(knife)
	var small: ThrowAbility = ThrowAbility.bound(archer, knife, bag)
	var big: ThrowAbility = ThrowAbility.bound_thing(archer, crate)
	check("a small thing flies through a narrow gap", not small.flight_path(archer, spot)["stopped"]
			and small.targeting.check(archer, spot) == AbilityTargeting.Reach.OK, str(small.targeting.check(archer, spot)))
	var path: Dictionary = big.flight_path(archer, spot)
	var points: PackedVector3Array = path["points"]
	check("a crate wider than the gap is stopped at it", path["stopped"] and points[points.size() - 1].x < 2.5,
			"%s width %.2f" % [points[points.size() - 1], Liftable.clearance(crate)])
	check("and the throw is refused, as the preview shows",
			big.targeting.check(archer, spot) == AbilityTargeting.Reach.BLOCKED, str(big.targeting.check(archer, spot)))
	left.queue_free()
	right.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("with the gap gone the crate flies", not big.flight_path(archer, spot)["stopped"]
			and big.targeting.check(archer, spot) == AbilityTargeting.Reach.OK)

	# A low wall between thrower and spot: the lob goes over it.
	var low: StaticBody3D = _box(Vector3(0.3, 1.0, 6.0), Vector3(2.5, 0.5, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("a throw the straight line would refuse is allowed over a low wall",
			not LineOfSight.has_clear_shot_to_point(archer, spot)
			and small.targeting.check(archer, spot) == AbilityTargeting.Reach.OK,
			"line %s, throw %s" % [LineOfSight.has_clear_shot_to_point(archer, spot), small.targeting.check(archer, spot)])
	low.queue_free()
	crate.queue_free()


func _shot_of(unit: Unit) -> Ability:
	for ability in unit.combat_abilities():
		if ability.targeting is RangedEnemyTargeting:
			return ability
	return null


func _box(size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	_spawn_parent().add_child(body)
	body.global_position = at
	return body
