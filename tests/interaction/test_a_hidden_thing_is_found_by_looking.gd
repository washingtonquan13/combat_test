extends AiTestCase
## A hidden stash (Hidden) is scenery until the party finds it: no verbs.
## A party member in reach rolls once; a miss locks only that member out,
## a find opens it to everyone; both survive a save.

const STASH: PackedScene = preload("res://systems/interaction_system/props/hidden_stash.tscn")


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3.ZERO)
	var bob: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3(20, 0, 0))
	var stash: Node3D = STASH.instantiate()
	_root.add_child(stash)
	stash.global_position = Vector3(2, 0, 0)
	var hidden: Hidden = Hidden.find_on(stash)
	hidden.set_physics_process(false)
	await get_tree().physics_frame

	check("unfound, it offers nothing", stash.get_interactions(ada).is_empty())
	check("someone out of reach doesn't roll", not hidden.can_roll(bob))
	check("someone in reach does", hidden.can_roll(ada))

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	hidden.modifier = -40
	check("a hopeless roll misses", not hidden.roll(ada, rng))
	check("and that member never rolls for it again", not hidden.can_roll(ada))
	check("it stays hidden", Hidden.conceals(stash))

	hidden.modifier = 40
	bob.global_position = Vector3(3, 0, 1)
	await get_tree().physics_frame
	hidden.scan()
	check("another member in reach finds it", hidden.found)
	check("found, it offers its verbs", not stash.get_interactions(ada).is_empty())

	var copy: Node3D = STASH.instantiate()
	_root.add_child(copy)
	Hidden.find_on(copy).load_state(hidden.save_state())
	check("found survives a save", not Hidden.conceals(copy))
	check("so does who has tried", Hidden.find_on(copy).has_tried(ada))
