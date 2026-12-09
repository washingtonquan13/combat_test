extends "res://tools/props_physics_demo.gd"
## Recorded showcase - NOT a test. A unit that dies by a drop is sent over
## it (Corpse.ledge_push); one that dies away from the edge, or with
## Corpse.ledge_falls off, lies where it died.

const HEIGHT: float = 3.0


func _run() -> void:
	await _wait(1.0)
	await _boot_into_arena()
	_hero = PartyManager.leader
	_hero.set_base_stat(StatIds.DX, 18)
	SelectionManager.select(_hero)
	_origin = _hero.global_position
	_ahead = _hero.visual_forward()
	_right = _ahead.cross(Vector3.UP)

	var centre: Vector3 = _at(-10.0, 0.0)
	var slab := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(12.0, HEIGHT, 6.0)
	var shape := CollisionShape3D.new()
	shape.shape = box
	slab.add_child(shape)
	var mesh := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = box.size
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.42, 0.4, 0.38)
	cube.material = stone
	mesh.mesh = cube
	slab.add_child(mesh)
	WorldManager.spawn_parent().add_child(slab)
	slab.global_transform = Transform3D(Basis.looking_at(_ahead, Vector3.UP), centre + Vector3.UP * HEIGHT * 0.5)
	NavigationGrid.invalidate_region(slab, AABB(centre - Vector3(8, 0, 8), Vector3(16, HEIGHT + 2.0, 16)))
	await _wait(0.5)

	# The slab's edge facing the hero is 3 m nearer than its middle.
	var top: Vector3 = centre + Vector3.UP * HEIGHT
	var off: Unit = _stand(top + _ahead * 2.2 + _right * -4.0)
	var on: Unit = _stand(top + _ahead * 2.2)
	var middle: Unit = _stand(top + _right * 4.0)
	await _wait(1.0)

	_look(top + _ahead * 3.5 + Vector3.DOWN * 1.5, 10.0)
	_say("Three targets on a 3 m slab. First with the ledge fall switched off: it dies where it stands")
	await _wait(3.0)
	Corpse.ledge_falls = false
	_kill(off)
	await _wait(4.0)

	Corpse.ledge_falls = true
	_say("Switched on: one that dies within 1.5 m of the drop is sent over it")
	await _wait(2.5)
	_kill(on)
	await _wait(5.0)

	_say("One that dies away from the edge is left alone")
	await _wait(2.5)
	_kill(middle)
	await _wait(5.0)
	get_tree().quit()


func _stand(at: Vector3) -> Unit:
	var unit: Unit = _dummy(0.0, 0.0)
	unit.set_base_stat(StatIds.HP, 1)
	unit.set_pool(StatIds.HP, 1)
	unit.global_position = at
	return unit


## Killed outright.
func _kill(unit: Unit) -> void:
	unit.take_damage(9999)
