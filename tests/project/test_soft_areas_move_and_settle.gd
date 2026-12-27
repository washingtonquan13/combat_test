extends AiTestCase
## Chest, belly, seat and thighs lag behind a body that is shaken, by no more than their amount allows, more on a heavier
## area, less under a stiff coat, and are still again soon after. On every one of the seven.


func run() -> void:
	var ids := ["m1", "m2", "m3", "w4", "w5", "w6", "harpy"].filter(func(id: String) -> bool:
		return ResourceLoader.exists("res://assets/characters/vitruvian/%s/body.scn" % id))
	if ids.is_empty():
		print("  (no baked bodies in this checkout: nothing to look at)")
		return
	var row := Node3D.new()
	add_child(row)
	var bodies := {}
	for id: String in ids:
		var body: Node3D = load("res://assets/characters/vitruvian/%s/body.scn" % id).instantiate()
		row.add_child(body)
		bodies[id] = body.find_child("VitruvianBody", true, false)
		check(id + " has its seven areas, each with twins", bodies[id]._soft._areas.size() == 7
				and bodies[id]._soft._areas.all(func(a: Dictionary) -> bool: return a.twins.size() > 0))
	await _shake(bodies, 0.3, 0.0)
	var most := await _shake(bodies, 1.5, 0.05)
	for id: String in ids:
		for a: Dictionary in bodies[id]._soft._areas:
			var limit: float = SoftBody.REACH * a.amount
			check("%s %s moves, within its reach" % [id, a.name], most[id][a.name] > limit * 0.15 and most[id][a.name] <= limit + 1e-5,
					"%.4f of %.4f" % [most[id][a.name], limit])
	await _shake(bodies, 2.0, 0.0)
	var still := await _shake(bodies, 0.1, 0.0)
	for id: String in ids:
		check(id + " is still again", still[id].values().max() < 0.0005, str(still[id]))
	var one: Object = bodies[ids[0]]._soft
	one.give = 0.0
	var stiff := await _shake(bodies, 0.5, 0.05)
	check("nothing moves under a plate", stiff[ids[0]].values().max() == 0.0)


const SoftBody := preload("res://systems/unit_system/soft_body.gd")


## Moves the hips up and down for some seconds, as a clip does; the farthest each area was from its place.
func _shake(bodies: Dictionary, seconds: float, by: float) -> Dictionary:
	var most := {}
	var until := Time.get_ticks_msec() + seconds * 1000.0
	while Time.get_ticks_msec() < until:
		for id: String in bodies:
			var bones: Skeleton3D = bodies[id].get_skeleton()
			var hips := bones.find_bone("Hips")
			bones.set_bone_pose_position(hips, bones.get_bone_rest(hips).origin + Vector3.UP * sin(Time.get_ticks_msec() * 0.018) * by)
		await get_tree().process_frame
		for id: String in bodies:
			for a: Dictionary in bodies[id]._soft._areas:
				most.get_or_add(id, {})[a.name] = maxf(most[id].get(a.name, 0.0), a.off.length())
	return most
