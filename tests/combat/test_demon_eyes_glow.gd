extends AiTestCase
## Glowing eyes: steady in peace, swelling and fading in a fight without a
## jump, and out when their owner is down, dead or a corpse. A body's glow is its own.

const Glow := preload("res://systems/unit_system/eye_glow.gd")
const LOOK := {"calm": 1.5, "weak": 1.0, "strong": 9.0}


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
	var swells := 0
	var jump := 0.0
	var low := INF
	var high := 0.0
	var was := _level(glow)
	for i in 60 * 30:
		glow.advance(1.0 / 60.0)
		var now := _level(glow)
		if now > 4.0 and was <= 4.0:
			swells += 1
		jump = maxf(jump, maxf(now / was, was / now))
		low = minf(low, now)
		high = maxf(high, now)
		was = now
	check("it swells and fades all through a fight", swells >= 13 and swells <= 21, str(swells))
	check("from weak to strong", absf(low - LOOK.weak) < 0.05 and absf(high - LOOK.strong) < 0.1, "%s %s" % [low, high])
	check("without a jump", jump < 1.15, str(jump))
	check("another body's eyes are not touched", _level(other) == LOOK.calm)

	CombatManager.end_combat(&"", fight)
	glow.advance(1.0)
	check("steady again after it", _level(glow) == LOOK.calm)

	hero.set_pool(StatIds.HP, -3)
	hero.apply_status(UnitCombat.downed_status())
	other.advance(1.0)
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
