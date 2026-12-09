extends AiTestCase
## Fire Breath: a cone from the caster's mouth. It burns who stands in it,
## not who stands beside it or behind a wall, and its effects ask the same
## units_caught the preview outlines.

var BREATH: Ability = load("res://data/abilities/fire_breath.tres")


func run() -> void:
	var cone := BREATH.targeting as ConeTargeting
	var caster: Unit = spawn_unit(&"enemy", 10, 10, 10, [melee()], Vector3(0.0, 0.0, 0.0))
	var inside: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3(5.0, 0.0, 0.0))
	var beside: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3(0.0, 0.0, 6.0))
	var aim: Vector3 = Vector3(5.0, cone.origin(caster, Vector3(5.0, 0.0, 0.0)).y, 0.0)

	var caught: Array[Unit] = cone.units_caught(caster, aim, true, false)
	check("the unit in the cone is caught", inside in caught)
	check("the unit beside it is not", not beside in caught)
	check("pitched up 60 degrees it passes over",
		not inside in cone.units_caught(caster, aim + Vector3(0.0, 20.0, 0.0), true, false))

	var hp: int = inside.get_pool(StatIds.HP)
	var beside_hp: int = beside.get_pool(StatIds.HP)
	BREATH.effects[0].apply(caster, aim, BREATH, false)
	check("the breath burns who it catches", inside.get_pool(StatIds.HP) < hp)
	check("and no one else", beside.get_pool(StatIds.HP) == beside_hp)

	var ground: Surface = (BREATH.effects[2] as SpawnSurfaceEffect).surface
	var context: WorldContext = WorldManager.context_for(caster)
	BREATH.effects[2].apply(caster, aim, BREATH, false)
	check("the floor it washes over burns", SurfaceManager.surface_at(Vector3(5.0, 0.0, 0.0), context) == ground)
	check("the floor beside it does not", SurfaceManager.surface_at(Vector3(0.0, 0.0, 6.0), context) == null)
	check("a level breath burns the floor from the feet out", SurfaceManager.surface_at(Vector3(1.5, 0.0, 0.0), context) == ground)
	check("but not the floor behind", SurfaceManager.surface_at(Vector3(-1.5, 0.0, 0.0), context) == null)
	check("nor the floor the caster stands on", SurfaceManager.surfaces_under(caster).is_empty())

	var level: ConeShape = cone.shape(caster, aim)
	check("level, the origin line reaches the feet", absf(level.foot().y - caster.global_position.y) < 0.05, "foot y %.2f" % level.foot().y)
	check("pitched steeply it is a plain cone from the mouth", cone.shape(caster, aim + Vector3(0.0, 20.0, 0.0)).drop < 0.001)
	for volume: ConeShape in [level, cone.shape(caster, aim + Vector3(0.0, 1.5, 0.0)), cone.shape(caster, aim + Vector3(0.0, -1.0, 0.0))]:
		var inside_point: Vector3 = (volume.top + volume.foot() + volume.end() * 2.0) / 4.0
		var on: int = 0
		var out: int = 0
		var skin: PackedVector3Array = volume.mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for v: Vector3 in skin:
			var world: Vector3 = volume.frame() * v
			if volume.contains(world, 0.02):
				on += 1
			if not volume.contains(inside_point + (world - inside_point) * 1.05):
				out += 1
		check("the preview's skin is the edge of what it hits (drop %.2f)" % volume.drop, on == skin.size() and out == skin.size(), "%d on, %d outside, of %d" % [on, out, skin.size()])
	SurfaceManager.expire_all_ground(context)
	free_spawned()
