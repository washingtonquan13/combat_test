extends AiTestCase
## A web holds and slows a person, and does neither to a spider.


func wants_world() -> bool:
	return true # surfaces belong to one


func run() -> void:
	var web: Surface = load("res://data/surfaces/spider_web.tres")
	var webbed: StatusEffect = web.status_effects[0]
	var person := spawn_brute(0.0, 0.0)
	var definition: UnitDefinition = load("res://data/units/beasts/giant_spider.tres")
	var spider: Unit = definition.unit_scene.instantiate()
	spider.definition = definition
	_root.add_child(spider)
	spider.global_position = Vector3(4, 0, 0)
	await get_tree().physics_frame

	var cells := {}
	for x in range(-24, 25):
		for z in range(-24, 25):
			cells[Vector2i(x, z)] = 0.0
	SurfaceManager.lay_fixed(web, cells, _root)
	var at := Vector3(1, 0, 1)
	check("it slows a person", SurfaceManager.cost_sampler(person).call(at) > 1.5)
	check("not a spider", is_equal_approx(SurfaceManager.cost_sampler(spider).call(at), 1.0))

	var caught := false
	for i in 40: # ST resists it, so more than one try
		caught = caught or person.inflict_status(webbed, null)
		spider.inflict_status(webbed, null)
	check("a person is caught sooner or later", caught and person.is_rooted())
	check("the spider still isn't", not spider.is_rooted())
	check("and the odds say so", is_zero_approx(spider._combat.status_land_chance(webbed, null)))
	spider.remove_from_group(&"units")
	spider.queue_free()
