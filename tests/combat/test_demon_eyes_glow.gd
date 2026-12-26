extends AiTestCase
## Glowing eyes: steady in peace, flaring in a fight but never a strobe, and
## out when their owner is down, dead or a corpse. A body's glow is its own.

const Glow := preload("res://systems/unit_system/eye_glow.gd")
const LOOK := {"calm": 1.0, "fight": 3.0, "flare": 9.0}


func wants_world() -> bool:
	return true


func run() -> void:
	var foe: Unit = spawn_unit(&"enemy", 10, 10, 10, [melee()], Vector3.ZERO)
	var hero: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3(3, 0, 0))
	var glow := _on(foe)
	var other := _on(hero)
	glow.advance(0.1)
	check("steady in peace", _level(glow) == LOOK.calm)

	_a_body_lights_its_own(foe)

	var fight: Encounter = CombatManager.start_combat([foe, hero] as Array[Unit])
	check("the fight runs", foe.in_combat())
	var flashes: Array[float] = []
	var was := LOOK.fight as float
	var lowest := INF
	for i in 60 * 30:
		glow.advance(1.0 / 60.0)
		var now := _level(glow)
		if now > LOOK.fight and was <= LOOK.fight:
			flashes.append(i / 60.0)
		lowest = minf(lowest, now)
		was = now
	check("it flares in a fight", flashes.size() >= 10, str(flashes.size()))
	check("and never drops under the fighting glow", lowest == LOOK.fight, str(lowest))
	var most := 0
	for from in flashes:
		most = maxi(most, flashes.filter(func(t: float) -> bool: return t >= from and t < from + 1.0).size())
	check("at most three flashes in a second", most <= 3, str(most))
	check("another body's eyes are not touched", _level(other) == LOOK.calm)

	CombatManager.end_combat(&"", fight)
	glow.advance(0.1)
	check("steady again after it", _level(glow) == LOOK.calm)

	hero.set_pool(StatIds.HP, -3)
	hero.apply_status(UnitCombat.downed_status())
	other.advance(0.1)
	check("out when downed", hero.is_downed() and _level(other) == 0.0)

	var corpse := Corpse.new()
	add_child(corpse)
	glow.reparent(corpse)
	glow.advance(0.1)
	check("out on a corpse", _level(glow) == 0.0)
	corpse.queue_free()
	free_spawned()


## The whole way in the game: a baked body whose person has the setting.
func _a_body_lights_its_own(unit: Unit) -> void:
	var model: Node3D = (load("res://scenes/character_models/vitruvian_w4_model.tscn") as PackedScene).instantiate()
	var body: Node = model.find_children("VitruvianBody", "", true, false)[0]
	body.person = body.person.duplicate()
	body.person.eye_glow = LOOK
	unit.add_child(model)
	if ResourceLoader.exists(body.ROUND_EYE): # the paid eye is not in git, and the other has no glow
		var found := body.get_children().filter(func(n: Node) -> bool: return n is Glow)
		check("a body lights its own eyes and knows whose they are", found.size() == 1 and found[0].unit == unit)
		var eye: ShaderMaterial = body.eye_left.material_override
		check("the iris glows, not the pupil or the white", eye.get_shader_parameter("glow") == LOOK.calm
			and eye.get_shader_parameter("glow_iris") and not eye.get_shader_parameter("glow_pupil")
			and not eye.get_shader_parameter("glow_sclera"))
	model.free()


func _on(unit: Unit) -> Glow:
	var glow := Glow.new()
	glow.set_process(false)
	glow.setup(LOOK, [ShaderMaterial.new()] as Array[ShaderMaterial])
	unit.add_child(glow)
	return glow


func _level(glow: Glow) -> float:
	return glow._shown
