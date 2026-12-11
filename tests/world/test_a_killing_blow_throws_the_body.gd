extends AiTestCase
## The hit that kills throws the body (Blow, Corpse._strike): away from
## where it came from, further the harder it was, and not at all for
## damage that shoves nothing. A weapon's hit carries its blow.

const GOBLIN: UnitDefinition = preload("res://data/units/demons/goblin_rogue.tres")
const UNIT: PackedScene = preload("res://systems/unit_system/unit.tscn")


func wants_world() -> bool:
	return true


func run() -> void:
	Corpse.ledge_falls = false
	var plain: Vector3 = await _killed_by(Vector3(3, 0, 2), 0, DamageResolver.WoundType.CRUSHING)
	var cut: Vector3 = await _killed_by(Vector3(3, 0, 6), 5, DamageResolver.WoundType.CUTTING)
	var maul: Vector3 = await _killed_by(Vector3(3, 0, 10), 16, DamageResolver.WoundType.CRUSHING)
	Corpse.ledge_falls = true
	check("a cut from the west sends the body east", cut.x > 0.3, "%.2f m" % cut.x)
	check("a heavy crushing blow sends it further", maul.x > cut.x + 0.5, "%.2f m against %.2f m" % [maul.x, cut.x])
	check("and further than a death with no blow moves it at all", maul.x > plain.length() + 0.5,
			"%.2f m against %.2f m" % [maul.x, plain.length()])
	check("it goes the way the blow went, not sideways", absf(maul.z) < maul.x * 0.5, "%.2f m aside" % maul.z)

	var victim: Unit = _unit(Vector3(12, 0, 2))
	check("poison shoves nothing", Blow.struck(victim, Vector3.ZERO, 9, DamageResolver.WoundType.TOXIC) == null)
	var attacker: Unit = _unit(Vector3(10, 0, 2))
	await get_tree().process_frame
	GearDamageEffect.new().commit(attacker, victim, null, false,
			{"raw_damage": 6, "damage": 1, "injuries": [1] as Array[int], "raws": [6] as Array[int]})
	check("a weapon's hit carries its blow", victim.last_blow != null and victim.last_blow.velocity().x > 0.0)
	victim.take_damage(1)
	check("and damage with none forgets it", victim.last_blow == null)


## Kills a goblin standing at `at` with `raw` points from one metre to its
## west (no blow at 0) and returns how far its hips ended from where they
## were, level.
func _killed_by(at: Vector3, raw: int, wound_type: DamageResolver.WoundType) -> Vector3:
	var world: Node = _spawn_parent()
	for old in world.find_children("*", "Corpse", true, false):
		old.free()
	var unit: Unit = _unit(at)
	for i in 10:
		await get_tree().process_frame
	unit.take_damage(9999, false, Blow.struck(unit, at + Vector3.LEFT, raw, wound_type))
	var found: Array = world.find_children("*", "Corpse", true, false)
	if found.size() != 1:
		check("SETUP: a killed unit leaves a corpse", false)
		return Vector3.ZERO
	var corpse: Corpse = found[0]
	var skeleton: Skeleton3D = corpse.find_children("*", "Skeleton3D", true, false)[0]
	var hips: int = skeleton.find_bone("Hips")
	var frames: int = 0
	while corpse.is_physics_processing() and frames < 900:
		await get_tree().process_frame
		frames += 1
	var moved: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(hips).origin - at
	return Vector3(moved.x, 0.0, moved.z)


func _unit(at: Vector3) -> Unit:
	var unit: Unit = UNIT.instantiate()
	unit.definition = GOBLIN
	_spawn_parent().add_child(unit)
	unit.global_position = at
	_spawned.append(unit)
	return unit
