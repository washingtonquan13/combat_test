extends AiTestCase
## Glowing eyes: they swell now and then in peace, more often in talk, without
## a rest in a fight, stay bright while a power is worked, and go out when
## their owner is down, dead or a corpse. A body's glow is its own.

const Glow := preload("res://systems/unit_system/eye_glow.gd")
const LOOK := {"calm": 1.5, "strong": 9.0, "exert": 14.0}


func wants_world() -> bool:
	return true


func run() -> void:
	var foe: Unit = spawn_unit(&"enemy", 10, 10, 10, [melee()], Vector3.ZERO)
	var hero: Unit = spawn_unit(&"player", 10, 10, 10, [melee()], Vector3(3, 0, 0))
	var glow := _on(foe)
	var other := _on(hero)
	_a_body_lights_its_own(foe)

	var idle := _watch(glow)
	check("idle: long rests between the swells", idle.swells >= 10 and idle.swells <= 16, str(idle.swells))
	var fight: Encounter = CombatManager.start_combat([foe, hero] as Array[Unit])
	check("the fight runs", foe.in_combat())
	var fighting := _watch(glow)
	check("a fight: one after another", fighting.swells >= 21 and fighting.swells <= 29, str(fighting.swells))

	var talk := Conversation.new(null, {"demon": foe, "player": hero})
	Conversations.current = talk
	var talking := _watch(glow)
	Conversations.current = null
	check("talk, even in a fight: between the two", talking.swells > idle.swells and talking.swells < 21, str(talking.swells))

	for seen: Dictionary in [idle, fighting, talking]:
		check("never under the calm glow, up to nearly all of the strong", absf(seen.low - LOOK.calm) < 0.05
			and seen.high <= LOOK.strong + 0.01 and seen.high > LOOK.strong * 0.9, "%s %s" % [seen.low, seen.high])
		check("without a jump", seen.jump < 1.15, str(seen.jump))
	check("held at its brightest before it fades", fighting.held / 60.0 / fighting.swells > 0.6, str(fighting.held))
	check("slower to fade than to rise", fighting.falling > fighting.rising * 1.2, "%s %s" % [fighting.falling, fighting.rising])

	var power := Ability.new()
	foe.current_action = AbilityAction.new(foe, hero, power, {})
	check("the power is no attack", not power.is_attack())
	glow.advance(1.0)
	var held := _level(glow)
	glow.advance(1.0)
	check("bright and steady while a power is worked", is_equal_approx(held, LOOK.exert) and is_equal_approx(_level(glow), held), str(held))
	foe.current_action = AbilityAction.new(foe, hero, melee(), {})
	glow.advance(1.0)
	check("a blow with a weapon is not that", _level(glow) <= LOOK.strong + 0.01)
	foe.current_action = null
	check("another body's eyes are not touched", _level(other) == LOOK.calm)
	CombatManager.end_combat(&"", fight)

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


## A minute of it.
func _watch(glow: Glow) -> Dictionary:
	glow.advance(0.0)
	while _level(glow) > LOOK.calm + 0.001: # let the one under way end
		glow.advance(1.0 / 60.0)
	var seen := {swells = 0, low = INF, high = 0.0, jump = 0.0, rising = 0, falling = 0, held = 0}
	var was := _level(glow)
	for i in 60 * 60:
		glow.advance(1.0 / 60.0)
		var now := _level(glow)
		if now > 4.0 and was <= 4.0:
			seen.swells += 1
		seen.jump = maxf(seen.jump, maxf(now / was, was / now))
		seen.low = minf(seen.low, now)
		seen.high = maxf(seen.high, now)
		seen.held += int(now == was and now > LOOK.strong * 0.89)
		seen.rising += int(now > was)
		seen.falling += int(now < was)
		was = now
	return seen


## The whole way in the game: a baked body whose person has the setting.
func _a_body_lights_its_own(unit: Unit) -> void:
	var model: Node3D = (load("res://scenes/character_models/vitruvian_w4_model.tscn") as PackedScene).instantiate()
	var body: Node = model.find_children("VitruvianBody", "", true, false)[0]
	body.person = body.person.duplicate()
	body.person.eye_glow = LOOK
	unit.add_child(model)
	if body.person.eyes or ResourceLoader.exists(body.ROUND_EYE): # the paid eye is not in git, and the HumanShaders one has no glow
		var found := body.get_children().filter(func(n: Node) -> bool: return n is Glow)
		check("a body lights its own eyes and knows whose they are", found.size() == 1 and found[0].unit == unit)
		var eye: ShaderMaterial = body.glowing_eyes()[0]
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
