extends AiTestCase
## Oil barrels (Breakable spill + explosion): smashed cold, one spills oil
## where it stood; set alight, one goes off, burning who stands close and
## setting off the oil barrel beside it a beat later.

const OIL: PackedScene = preload("res://systems/interaction_system/props/oil_barrel.tscn")
const CRATE: PackedScene = preload("res://systems/interaction_system/props/crate.tscn")


func run() -> void:
	var bystander: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3(10, 0, 1.5))
	var context: WorldContext = WorldManager.context_for(bystander)
	var cold: Breakable = _place(OIL, Vector3(-10, 0, 0))
	var first: Breakable = _place(OIL, Vector3(10, 0, 0))
	var second: Breakable = _place(OIL, Vector3(12, 0, 0))
	var crate: Breakable = _place(CRATE, Vector3(10, 0, -1.5))
	await get_tree().physics_frame
	var grease: Surface = load("res://data/surfaces/grease.tres")

	cold.take_damage(cold.hp)
	check("an oil barrel smashed cold spills oil", SurfaceManager.surface_at(Vector3(-10, 0, 0), context) == grease,
		str(SurfaceManager.surface_at(Vector3(-10, 0, 0), context)))

	var hp: int = bystander.get_pool(StatIds.HP)
	var crate_hp: int = crate.hp
	first.ignite()
	check("set alight it goes off", not first.is_alive())
	check("the blast burns who stands close", bystander.get_pool(StatIds.HP) < hp)
	check("and the crate beside it", not crate.is_alive() or crate.hp < crate_hp)
	var left: Surface = SurfaceManager.surface_at(Vector3(10, 0, 0), context)
	check("it leaves fire on the ground, not oil", left != null and left.resource_path.ends_with("fire.tres"), str(left))
	check("the next barrel waits a beat", second.is_alive())
	await get_tree().create_timer(Breakable.FUSE_SECONDS + 0.2).timeout
	# A broken prop is freed with its Breakable.
	check("then goes off too", not is_instance_valid(second) or not second.is_alive())

	# Blame: a blast is the act of whoever set it off, down the whole row.
	var stranger: Unit = spawn_unit(&"neutral", 10, 10, 60, [melee()], Vector3(-25.5, 0, 0))
	var nobodys: Breakable = _place(OIL, Vector3(-23.5, 0, 0))
	var lit: Breakable = _place(OIL, Vector3(-30, 0, 0))
	var next: Breakable = _place(OIL, Vector3(-28, 0, 0))
	await get_tree().physics_frame
	var stranger_hp: int = stranger.get_pool(StatIds.HP)
	nobodys.ignite()
	check("a blast nobody set off hurts a stranger", stranger.get_pool(StatIds.HP) < stranger_hp)
	check("and is nobody's act", not bystander.is_hostile_to(stranger))
	lit.ignite(bystander)
	check("a blast that does not reach the stranger is no act on them", not bystander.is_hostile_to(stranger))
	await get_tree().create_timer(Breakable.FUSE_SECONDS + 0.2).timeout
	check("the barrel it set off is", not is_instance_valid(next) or not next.is_alive())
	check("and that blast is the act of who lit the first", bystander.is_hostile_to(stranger) and stranger.in_combat())
	free_spawned()


func _place(scene: PackedScene, at: Vector3) -> Breakable:
	var prop: Node3D = scene.instantiate()
	_root.add_child(prop)
	prop.global_position = at
	return Breakable.of(prop)
