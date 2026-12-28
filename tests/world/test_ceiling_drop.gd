extends AiTestCase
## Spiders hanging from the spider cave's roof stay there, and a fight
## brings them straight down to the floor unhurt.

## Where the cave's spiders hang, as the floor under them: the bridge, the
## Well on either side of the mound, and the nest, the same spots spider_cave.tscn uses.
const SPOTS: Array[Vector3] = [Vector3(3.4, -0.4, -7), Vector3(-8.5, -6, -13), Vector3(7.5, -6, -6), Vector3(2, 0, -25)]


## The cave has its own floor, and most of it lies under height 0.
func _build_bare_floor() -> void:
	pass


func run() -> void:
	var rock: Node3D = load("res://world/spider_cave/rock.scn").instantiate()
	_root.add_child(rock)
	var ground: Node3D = load("res://world/spider_cave/ground/cave_ground.tscn").instantiate()
	_root.add_child(ground)
	await get_tree().physics_frame
	await get_tree().physics_frame
	NavigationGrid.invalidate()

	var definition: UnitDefinition = load("res://data/units/beasts/giant_spider.tres")
	for spot in SPOTS:
		var spider: Unit = definition.unit_scene.instantiate()
		spider.definition = definition
		_root.add_child(spider)
		spider.global_position = spot + Vector3.UP * 0.5
		await get_tree().physics_frame
		var up := PhysicsRayQueryParameters3D.create(spot + Vector3.UP, spot + Vector3.UP * 30.0)
		up.hit_back_faces = false
		up.exclude = [spider.get_rid()]
		var roof: Dictionary = spider.get_world_3d().direct_space_state.intersect_ray(up)
		check("a roof over %s" % spot, not roof.is_empty())
		var under: Vector3 = roof.get("position", spot + Vector3.UP * 10.0) + Vector3.DOWN * 0.1
		var route: PackedVector3Array = NavigationGrid.find_crawl_path(get_tree(), spider.global_position, under, spider)
		check("a route up to the roof at %s" % spot, not route.is_empty())
		if route.is_empty():
			spider.queue_free()
			continue
		var hang: Vector3 = route[route.size() - 1]
		print("    hang %s -> %s" % [spot, hang])
		spider.global_position = hang
		for i in 30:
			await get_tree().physics_frame
		check("it holds the roof at %s" % spot, spider.held_surface_normal().y < -0.5 and absf(spider.global_position.y - hang.y) < 0.05, str(spider.global_position))

		var eye: Vector3 = spider.anchor(CharacterModel.Anchor.EYE)
		check("it watches from under the roof, not inside it", eye.y < under.y, "eye %.2f, roof %.2f" % [eye.y, under.y + 0.1])
		print("    facing %s" % spider.visual_forward())

		var dropper := CeilingDrop.new()
		spider.add_child(dropper)
		var health: int = spider.get_pool(StatIds.HP)
		check("it lets go", dropper.drop())
		for i in 150:
			await get_tree().physics_frame
		var floor_y: float = NavigationGrid.ground_height_at(get_tree(), spider.global_position + Vector3.UP * 0.125, spider)
		check("it lands on the floor", spider.global_position.y < spot.y + 2.0 and absf(spider.global_position.y - floor_y) < 0.1, "%s, floor %.2f" % [spider.global_position, floor_y])
		check("unhurt", spider.get_pool(StatIds.HP) == health, "%d -> %d" % [health, spider.get_pool(StatIds.HP)])
		check("and is free to act", not spider.is_busy())
		check("on the floor a fight starting does nothing", not dropper.drop())
		spider.remove_from_group(&"units")
		spider.queue_free()
	ground.queue_free()
	rock.queue_free()
