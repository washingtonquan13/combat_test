extends AiTestCase
## The Hydrosphere (HydrosphereConstruct): cast, it is a summoned object
## anyone can hit, kept up by its caster. Frost, lightning or water landing
## on it, from anyone, sets off a wave that hits everyone round it, allies
## too, and works the ground: water freezes, water is charged, fire goes
## out. Water does it no harm. Broken, or let go, it ends.

const SPHERE: Ability = preload("res://data/abilities/hydrosphere.tres")
const UPKEEP: StatusEffect = preload("res://data/statuses/hydrosphere.tres")


## Surfaces and beams go in a world's parent.
func wants_world() -> bool:
	return true


func run() -> void:
	var at := Vector3(0, 0, 6)
	var caster: Unit = spawn_unit(&"player", 10, 30, 40, [melee()], Vector3.ZERO)
	var ally: Unit = spawn_unit(&"player", 10, 10, 60, [melee()], at + Vector3(2.5, 0, 0))
	var foe: Unit = spawn_unit(&"enemy", 10, 30, 60, [melee()], Vector3(-12, 0, 6))
	caster.set_pool(StatIds.FP, 30)
	var context: WorldContext = WorldManager.context_for(caster)
	await get_tree().physics_frame

	await caster.use_ability(SPHERE, at)
	var spheres: Array[Node3D] = SummonObjectEffect.of_caster(caster)
	check("casting it summons the globe", spheres.size() == 1)
	check("the caster keeps it up", caster.has_status(UPKEEP))
	if spheres.is_empty():
		free_spawned()
		return
	var sphere: Node3D = spheres[0]
	var prop: Breakable = Breakable.of(sphere)
	await get_tree().physics_frame

	var water: Surface = load("res://data/surfaces/water.tres")
	SurfaceManager.spawn(water, at + Vector3(0, 0, 3), 1.0)
	var hp: int = ally.get_pool(StatIds.HP)
	await _hit_until(caster, "res://data/abilities/lightning_bolt.tres", prop, ally)
	check("lightning sets off a wave", ally.get_pool(StatIds.HP) < hp, "%d -> %d" % [hp, ally.get_pool(StatIds.HP)])
	var charged: Surface = SurfaceManager.surface_at(at + Vector3(0, 0, 3), context)
	check("that charges water round it", charged != null and charged.resource_path.ends_with("electrified_water.tres"), charged.resource_path if charged else "none")

	SurfaceManager.spawn(load("res://data/surfaces/fire.tres"), at + Vector3(0, 0, -4.5), 0.6)
	var sphere_hp: int = prop.hp
	var stood: Vector3 = ally.global_position
	await _hit(caster, "res://data/abilities/water_orb.tres", at)
	check("water does it no harm", is_instance_valid(prop) and prop.hp == sphere_hp, "%d -> %d" % [sphere_hp, prop.hp])
	var burning: Surface = SurfaceManager.surface_at(at + Vector3(0, 0, -4.5), context)
	check("the water pulse puts fire out", burning == null or not burning.resource_path.ends_with("fire.tres"), burning.resource_path if burning else "none")
	var washed: Surface = SurfaceManager.surface_at(at + Vector3(3.5, 0, -1), context)
	check("and lays real water where it washes", washed == water, washed.resource_path if washed else "none")
	for i in 90:
		await get_tree().physics_frame
	check("and shoves who stands round it", ally.global_position.distance_to(at) > stood.distance_to(at) + 0.5,
		"%s -> %s" % [stood, ally.global_position])
	check("and leaves them Wet", ally.has_status(load("res://data/statuses/wet.tres")))

	SurfaceManager.spawn(water, at + Vector3(-3, 0, 0), 1.0)
	hp = ally.get_pool(StatIds.HP)
	await _hit_until(foe, "res://data/abilities/ray_of_frost.tres", prop, ally)
	check("an enemy's frost sets off a wave that hits the caster's ally", ally.get_pool(StatIds.HP) < hp,
		"%d -> %d" % [hp, ally.get_pool(StatIds.HP)])
	var frozen: Surface = SurfaceManager.surface_at(at + Vector3(-3, 0, 0), context)
	check("the frost wave freezes water round it", frozen != null and frozen.resource_path.ends_with("ice.tres"), frozen.resource_path if frozen else "none")
	var chilled: StatusEffect = load("res://data/statuses/chilled.tres")
	var full_move: float = foe.move_per_turn()
	foe.apply_status(chilled)
	check_equalf("Chilled halves Move", foe.move_per_turn(), ceilf(full_move * 0.5))
	foe.remove_status(chilled)

	# The frost wave caught the ally: the foe's act starts a fight, so
	# what follows does not wait on anyone's turn.
	prop.take_damage(prop.hp)
	await get_tree().process_frame
	check("broken, it is gone", not is_instance_valid(sphere) or not sphere.is_inside_tree())
	check("and the caster stops paying for it", not caster.has_status(UPKEEP))

	SPHERE.effects[0].apply(caster, at, SPHERE, false)
	spheres = SummonObjectEffect.of_caster(caster)
	caster.remove_status(UPKEEP, true)
	await get_tree().process_frame
	check("let go, it ends", spheres.size() == 1 and (not is_instance_valid(spheres[0]) or not spheres[0].is_inside_tree()))

	# Not saved: a caster loaded still keeping one up lets it go.
	SPHERE.effects[0].apply(caster, at, SPHERE, false)
	var saved: Dictionary = caster.save_state()
	for left in SummonObjectEffect.of_caster(caster):
		left.dismiss()
	caster.load_state(saved)
	await get_tree().process_frame
	await get_tree().process_frame
	check("loaded with no globe, the upkeep comes off", not caster.has_status(UPKEEP))
	free_spawned()


func _hit(by: Unit, path: String, target) -> void:
	while by.is_busy():
		await get_tree().process_frame
	by.reset_turn_actions()
	by.set_pool(StatIds.FP, 30)
	await by.use_ability(load(path), target)
	while by.is_busy():
		await get_tree().process_frame
	await get_tree().physics_frame


## A spell rolled to hit can miss: cast again until the wave answers.
func _hit_until(by: Unit, path: String, target, watched: Unit) -> void:
	var hp: int = watched.get_pool(StatIds.HP)
	for i in 6:
		await _hit(by, path, target)
		if watched.get_pool(StatIds.HP) < hp:
			return
