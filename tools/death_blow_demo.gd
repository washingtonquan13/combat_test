extends "res://tools/props_physics_demo.gd"
## Recorded showcase - NOT a test. The hit that kills throws the body
## (Blow, Corpse._strike): away from the attacker, harder for a heavier
## blow, and next to a drop only over it when the blow goes that way
## (Corpse.ledge_push).
##
##   tools/render_movie.sh res://tools/death_blow_demo.tscn demos/death_blow.avi

const SWORD: ItemDefinition = preload("res://data/items/iron_sword.tres")
const GREATSWORD: ItemDefinition = preload("res://data/items/greatsword.tres")
const HEIGHT: float = 3.0
const FLOOR: float = 0.8
const SLOW: float = 0.4


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	_hero.set_base_stat(StatIds.DX, 20)
	SelectionManager.select(_hero)
	_origin = _hero.global_position
	_ahead = _hero.visual_forward()
	_right = _ahead.cross(Vector3.UP)

	# A stone floor over the grass, so a body lying down can be seen. Every
	# blow goes across the view, along the dark line the victims stand on.
	var floor_at: Vector3 = _at(-8.0, 0.0)
	var up: Vector3 = Vector3.UP * FLOOR
	var paving: Node3D = _slab(floor_at, Vector3(16.0, FLOOR, 10.0), Color(0.5, 0.48, 0.45))
	var line: Node3D = _slab(floor_at + up, Vector3(0.12, 0.02, 10.0), Color(0.1, 0.1, 0.1), false)
	await _wait(0.5)
	_hero.global_position = _at(-6.0, 3.0) + up
	var plain: Unit = _stand(_at(-8.0, 0.0) + up)
	await _wait(1.5)

	_say("Before: a death with no blow. The body drops where it stood")
	await _hold(plain.global_position, 5.5, 2.5)
	plain.take_damage(9999)
	await _hold(floor_at + up, 5.5, 4.0)

	_clear_bodies()
	var first: Unit = _stand(_at(-8.0, 0.0) + up)
	_say("A sword swing kills: the body is thrown away from the swing")
	await _fell(first, _at(-8.0, 1.3) + up, SWORD, 12)
	_clear_bodies()
	var second: Unit = _stand(_at(-8.0, 0.0) + up)
	_say("A greatsword at ST 18: the same rule, a heavier blow, a longer fall")
	await _fell(second, _at(-8.0, 1.3) + up, GREATSWORD, 18)

	_clear_bodies()
	_hero.global_position = _origin
	var row: Array[Unit] = []
	for i in 4:
		row.append(_stand(_at(-4.7 - i * 2.2, 0.0) + up))
	_say("Damage and kind set the push. Near to far, all struck from the right: thrust 4, cut 6, crush 8, crush 16")
	var view: Vector3 = _at(-8.0, -2.0) + up
	await _hold(view, 8.5, 3.0)
	var blows: Array = [[4, DamageResolver.WoundType.IMPALING], [6, DamageResolver.WoundType.CUTTING],
			[8, DamageResolver.WoundType.CRUSHING], [16, DamageResolver.WoundType.CRUSHING]]
	Engine.time_scale = SLOW
	for i in 4:
		_blow(row[i], row[i].global_position + _right, blows[i][0], blows[i][1])
	await _hold(view, 8.5, 2.0)
	Engine.time_scale = 1.0
	await _hold(view, 8.5, 4.0)
	paving.queue_free()
	line.queue_free()

	for old in get_tree().root.find_children("*", "Corpse", true, false):
		old.queue_free()
	var centre: Vector3 = _at(-16.0, 0.0)
	for other in get_tree().get_nodes_in_group("units"):
		if other != _hero and other.global_position.distance_to(centre) < 9.0:
			other.visible = false
	_slab(centre, Vector3(12.0, HEIGHT, 6.0), Color(0.42, 0.4, 0.38))
	await _wait(0.5)
	# The slab's edge facing the camera is 3 m nearer than its middle.
	var top: Vector3 = centre + Vector3.UP * HEIGHT
	var none: Unit = _stand(top + _ahead * 2.2 + _right * -4.0)
	var toward: Unit = _stand(top + _ahead * 2.2 + _right * -1.3)
	var away: Unit = _stand(top + _ahead * 2.2 + _right * 1.3)
	var along: Unit = _stand(top + _ahead * 2.2 + _right * 4.0)
	var ledge_view: Vector3 = top + _ahead * 3.0 + Vector3.DOWN * 1.0
	await _wait(1.0)

	_say("By a 3 m drop. No blow (poison, a fall): the old ledge push, over the edge")
	await _hold(ledge_view, 8.0, 3.0)
	none.take_damage(9999)
	await _hold(ledge_view, 8.0, 4.5)

	_say("A blow toward the edge: over it, at the faster of the two speeds")
	await _hold(ledge_view, 8.0, 2.5)
	_blow(toward, toward.global_position - _ahead, 8, DamageResolver.WoundType.CRUSHING)
	await _hold(ledge_view, 8.0, 4.5)

	_say("A blow away from the edge: the blow wins. The body is thrown inward, not back over")
	await _hold(ledge_view, 8.0, 2.5)
	_blow(away, away.global_position + _ahead, 8, DamageResolver.WoundType.CRUSHING)
	await _hold(ledge_view, 8.0, 4.5)

	_say("A blow along the edge: no push over it. Where the thrown body ends up is physics")
	await _hold(ledge_view, 8.0, 2.5)
	_blow(along, along.global_position + _right, 8, DamageResolver.WoundType.CRUSHING)
	await _hold(ledge_view, 8.0, 5.0)
	get_tree().quit()


## The hero walks to `from` and attacks `target` with `weapon`, slowed
## from the release of the swing.
func _fell(target: Unit, from: Vector3, weapon: ItemDefinition, st: int) -> void:
	for key in [EquipSlot.Slot.SET_1_MAIN_HAND, EquipSlot.Slot.SET_1_OFF_HAND]:
		if _hero.get_equipped_item(key):
			_hero.unequip_item(key)
	_hero.equip_item(EquipSlot.Slot.SET_1_MAIN_HAND, ItemInstance.new(weapon))
	_hero.set_base_stat(StatIds.ST, st)
	var spot: Vector3 = target.global_position + (target.global_position - from).normalized() * 1.5
	_hero.global_position = from
	await _hold(spot, 6.0, 1.5)
	var tries := 0
	while is_instance_valid(target) and target.is_alive() and tries < 3:
		tries += 1
		_hero.reset_turn_actions()
		var attack: Ability = _hero.combat_abilities()[0]
		var slow := func(_action: AbilityAction) -> void: Engine.time_scale = SLOW
		_hero.cast_released.connect(slow, CONNECT_ONE_SHOT)
		await _hero.use_ability(attack, target)
		if _hero.cast_released.is_connected(slow):
			_hero.cast_released.disconnect(slow)
		await _hold(spot, 6.0, 0.6)
		if is_instance_valid(target) and target.is_alive():
			Engine.time_scale = 1.0
	print("== (%s: %d tries, blow %s)" % [weapon.item_name, tries,
			"%.1f m/s" % target.last_blow.speed if is_instance_valid(target) and target.last_blow else "none"])
	await _hold(spot, 6.0, 1.0)
	Engine.time_scale = 1.0
	await _hold(spot, 6.0, 3.0)


func _stand(at: Vector3) -> Unit:
	var unit: Unit = _dummy(0.0, 0.0)
	unit.set_base_stat(StatIds.HP, 1)
	unit.set_pool(StatIds.HP, 1)
	unit.set_base_stat(StatIds.DX, 3)
	# A summon dies outright; a party member would only go Downed first.
	unit.summoned_by = _hero
	unit.global_position = at
	return unit


## Killed outright by `raw` points of `kind` from `from`.
func _blow(unit: Unit, from: Vector3, raw: int, kind: DamageResolver.WoundType) -> void:
	var blow: Blow = Blow.struck(unit, from, raw, kind)
	print("== (blow %d of kind %d: %.1f m/s)" % [raw, kind, blow.speed if blow else 0.0])
	unit.take_damage(9999, false, blow)


## A box standing on the ground at `base`: `size` is across, up, along the
## view.
func _slab(base: Vector3, size: Vector3, colour: Color, solid: bool = true) -> Node3D:
	var slab := StaticBody3D.new()
	if solid:
		var box := BoxShape3D.new()
		box.size = size
		var shape := CollisionShape3D.new()
		shape.shape = box
		slab.add_child(shape)
	var mesh := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = size
	var stone := StandardMaterial3D.new()
	stone.albedo_color = colour
	cube.material = stone
	mesh.mesh = cube
	slab.add_child(mesh)
	WorldManager.spawn_parent().add_child(slab)
	slab.global_transform = Transform3D(Basis.looking_at(_ahead, Vector3.UP), base + Vector3.UP * size.y * 0.5)
	if solid:
		NavigationGrid.invalidate_region(slab, AABB(base - Vector3(11, 0, 11), Vector3(22, size.y + 2.0, 22)))
	return slab


func _clear_bodies() -> void:
	for old in get_tree().root.find_children("*", "Corpse", true, false):
		old.queue_free()
