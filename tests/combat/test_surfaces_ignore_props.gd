extends AiTestCase
## Ground surfaces treat props as not there (SurfaceManager.ignored_props):
## a fireball burns the floor under a barrel and behind a crate, and a
## spill runs under a crate, while a wall still stops both.

var FIRE: Surface = load("res://data/surfaces/fire.tres")
var WATER: Surface = load("res://data/surfaces/water.tres")
var BARREL: PackedScene = load("res://systems/interaction_system/props/barrel.tscn")
var CRATE: PackedScene = load("res://systems/interaction_system/props/crate.tscn")


func run() -> void:
	var caster: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3(-8.0, 0.0, 6.0))
	var context: WorldContext = WorldManager.context_for(caster)
	var grid: SurfaceGrid = SurfaceManager._grid_for(context)
	var level: Node = caster.get_parent()

	var barrel: Node3D = BARREL.instantiate()
	level.add_child(barrel)
	barrel.global_position = Vector3(0.0, 0.0, 0.0)
	var crate: Node3D = CRATE.instantiate()
	level.add_child(crate)
	crate.global_position = Vector3(1.2, 0.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	NavigationGrid.invalidate()

	SurfaceManager.spawn_burst(FIRE, Vector3(0.0, 0.0, 0.0), 2.5, caster)
	var under: SurfaceCell = grid.cell_under(Vector3(0.0, 0.0, 0.0))
	check("a fireball burns the floor under a barrel", under != null and absf(under.y) < 0.1,
		"cell %s" % (str(under.y) if under else "none"))
	var behind: SurfaceCell = grid.cell_under(Vector3(2.0, 0.0, 0.0))
	check("a crate casts no dry shadow", behind != null)
	var on_top := 0
	for key: Vector2i in grid.cells:
		for cell: SurfaceCell in grid.cells[key]:
			if cell.y > 0.3:
				on_top += 1
	check("nothing lies on a prop's top", on_top == 0, "%d cells up on props" % on_top)
	SurfaceManager.expire_all_ground(context)

	SurfaceManager.spawn(WATER, Vector3(0.6, 0.0, 0.0), 1.5, caster)
	var wet: SurfaceCell = grid.cell_under(Vector3(1.2, 0.0, 0.0))
	check("a spill runs under a crate", wet != null and absf(wet.y) < 0.1)
	SurfaceManager.expire_all_ground(context)
