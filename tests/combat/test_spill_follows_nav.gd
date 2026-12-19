extends AiTestCase
## A spill covers the floor the nav grid says a unit can walk, flooding
## from where it lands: a slope steeper than units walk (50 degrees, which
## a physics ray still takes for floor) and a wall both stop it.

var GREASE: Ability = load("res://data/abilities/grease.tres")


func run() -> void:
	var grease: Surface = (GREASE.effects[0] as SpawnSurfaceEffect).surface
	var caster: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3(-8.0, 0.0, 6.0))
	var context: WorldContext = WorldManager.context_for(caster)
	var grid: SurfaceGrid = SurfaceManager._grid_for(context)

	# A wall across +x at x = 1.
	var wall := _box(Vector3(0.4, 2.0, 12.0))
	caster.get_parent().add_child(wall)
	wall.global_position = Vector3(1.0, 1.0, 0.0)
	# A 50-degree slope rising toward -x from the floor at x = -1: a bare
	# face (a tilted box would be read as a ramp along its end face).
	var rise: float = 2.5 * tan(deg_to_rad(50.0))
	var foot_a := Vector3(-1.0, 0.0, -3.0)
	var foot_b := Vector3(-1.0, 0.0, 3.0)
	var top_a := Vector3(-3.5, rise, -3.0)
	var top_b := Vector3(-3.5, rise, 3.0)
	var face := ConcavePolygonShape3D.new()
	face.backface_collision = true
	face.set_faces(PackedVector3Array([foot_a, top_a, top_b, foot_a, top_b, foot_b]))
	var slope := StaticBody3D.new()
	var slope_shape := CollisionShape3D.new()
	slope_shape.shape = face
	slope.add_child(slope_shape)
	caster.get_parent().add_child(slope)
	await get_tree().physics_frame
	await get_tree().physics_frame
	NavigationGrid.invalidate()

	SurfaceManager.spawn(grease, Vector3(0.0, 0.0, 0.0), 2.0, caster)
	var on_slope: int = 0
	var past_wall: int = 0
	for key: Vector2i in grid.cells:
		var x: float = SurfaceGrid.centre_of(key, 0.0).x
		if x < -1.25:
			on_slope += 1
		if x > 1.25:
			past_wall += 1
	check("the spill covers the flat floor",
		grid.cells.has(SurfaceGrid.key_of(Vector3(0.6, 0.0, 0.0)))
		and grid.cells.has(SurfaceGrid.key_of(Vector3(-0.9, 0.0, 0.0))))
	check("a slope too steep to walk stops it", on_slope == 0, "%d cells on the slope" % on_slope)
	check("a wall stops it", past_wall == 0, "%d cells past the wall" % past_wall)
	SurfaceManager.expire_all_ground(context)


func _box(size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	return body
