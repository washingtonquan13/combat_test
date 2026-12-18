extends AiTestCase
## Wall of Water (data/surfaces/wall_of_water.tres, Xanathar's): a weapon's
## shot through it takes -4, a spell's none; it is difficult ground to wade
## through; cold freezes the 1.5 m section it struck, not the whole wall;
## a frozen section blocks movement and, broken, leaves a gap the water
## does not fill.

const WALL: Surface = preload("res://data/surfaces/wall_of_water.tres")


## Surfaces go in a world's parent.
func wants_world() -> bool:
	return true


func run() -> void:
	var archer: Unit = spawn_unit(&"player", 12, 12, 20, [melee()], Vector3.ZERO)
	var foe: Unit = spawn_unit(&"enemy", 10, 10, 20, [melee()], Vector3(8, 0, 0))
	archer.equip_item(EquipSlot.Slot.SET_1_MAIN_HAND, ItemInstance.new(load("res://data/items/longbow.tres")))
	archer.set_pool(StatIds.FP, 30)
	var bow: Ability = _shot_of(archer)
	var spell: Ability = load("res://data/abilities/fire_bolt.tres")
	var context: WorldContext = WorldManager.context_for(archer)
	await get_tree().physics_frame
	var bow_open: int = archer.to_hit_target(foe, bow)
	var spell_open: int = archer.to_hit_target(foe, spell)

	# 9 m across the line of fire; sections of 1.5 m from the z = -4.5 end.
	SurfaceManager.spawn_wall(WALL, Vector3(4, 0, -4.5), Vector3(4, 0, 4.5), archer)
	await get_tree().physics_frame
	check("an arrow through it takes -4", archer.to_hit_target(foe, bow) == bow_open - 4,
		"%d -> %d" % [bow_open, archer.to_hit_target(foe, bow)])
	check("a spell through it takes nothing", archer.to_hit_target(foe, spell) == spell_open,
		"%d -> %d" % [spell_open, archer.to_hit_target(foe, spell)])
	check_equalf("wading in it costs double", SurfaceManager.movement_cost_multiplier_at(Vector3(4, 0, -2), context), 2.0)
	check_equalf("so does stepping across it", SurfaceManager.movement_cost_multiplier_at(Vector3(4.4, 0, -2), context), 2.0)

	# Frost at z = 0.75: the section from z = 0 to 1.5 freezes.
	SurfaceManager.touch(Surface.Element.COLD, load("res://data/abilities/ray_of_frost.tres"), archer, Vector3(4, 1.0, 0.75))
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("cold freezes the section it struck", _name_at(Vector3(4, 1.0, 0.75), context) == "frozen_wall_of_water",
		_name_at(Vector3(4, 1.0, 0.75), context))
	check("and not the rest of the wall", _name_at(Vector3(4, 1.0, -2), context) == "wall_of_water"
			and _name_at(Vector3(4, 1.0, 3), context) == "wall_of_water",
		"%s / %s" % [_name_at(Vector3(4, 1.0, -2), context), _name_at(Vector3(4, 1.0, 3), context)])
	var ice: Dictionary = _barrier_across(0.75)
	check("the ice blocks movement", not ice.is_empty())
	check("the water beside it does not", _barrier_across(-2).is_empty())

	var prop: Breakable = Breakable.of(ice.collider) if not ice.is_empty() else null
	check("the ice can be attacked", prop != null and prop.max_hp == 15)
	if prop:
		prop.take_damage(prop.hp)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check("broken, the section is gone", _name_at(Vector3(4, 1.0, 0.75), context) == "" and _barrier_across(0.75).is_empty(),
		_name_at(Vector3(4, 1.0, 0.75), context))
	var grid: CloudGrid = SurfaceManager._clouds_for(context)
	for i in 3:
		SurfaceManager._age_clouds(grid)
	await get_tree().physics_frame
	check("and the water does not flow back in", _name_at(Vector3(4, 1.0, 0.75), context) == ""
			and _name_at(Vector3(4, 1.0, -2), context) == "wall_of_water",
		"%s / %s" % [_name_at(Vector3(4, 1.0, 0.75), context), _name_at(Vector3(4, 1.0, -2), context)])

	SurfaceManager.expire_all_clouds(context)
	archer.unequip_item(EquipSlot.Slot.SET_1_MAIN_HAND)
	free_spawned()


func _name_at(point: Vector3, context: WorldContext) -> String:
	var surface: Surface = SurfaceManager.cloud_at(point, context)
	return surface.resource_path.get_file().get_basename() if surface else ""


## What stops a walker crossing the wall's line at z, knee high.
func _barrier_across(z: float) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state
	for unit in _spawned:
		if is_instance_valid(unit):
			space = unit.get_world_3d().direct_space_state
			break
	var ray := PhysicsRayQueryParameters3D.create(Vector3(2.5, 0.5, z), Vector3(5.5, 0.5, z), SurfaceManager.BARRIER_LAYER)
	return space.intersect_ray(ray)


func _shot_of(unit: Unit) -> Ability:
	for ability in unit.combat_abilities():
		if ability.targeting is RangedEnemyTargeting:
			return ability
	return null
