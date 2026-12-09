extends "res://tools/quarry/grass_bench.gd"
## Stills of the quarry's grass from the game camera's distances, and a count
## of the blade cells. Run windowed on the Forward+ build:
##   godot --path <project> res://tools/quarry/grass_snap.tscn -- <out_dir>


func _run() -> void:
	_build()
	var n := 0
	var inst := 0
	var vis := 0
	for c in grass.get_children():
		if c is MultiMeshInstance3D:
			n += 1
			inst += (c as MultiMeshInstance3D).multimesh.instance_count
			if (c as MultiMeshInstance3D).visible:
				vis += 1
	print("grass snap: %d multimesh nodes (%d visible), %d instances, script %s" % [n, vis, inst, grass.get_script()])
	var y := _ground_y(ANCHOR)
	var focus := Vector3(ANCHOR.x, y + FOCUS_OFFSET, ANCHOR.y)
	for s in STATIONS:
		var pitch := deg_to_rad(s[2])
		cam.position = focus + Vector3(0.0, sin(pitch), cos(pitch)) * float(s[1])
		cam.look_at(focus, Vector3.UP)
		await _frames(60)
		sv.get_texture().get_image().save_png(out_dir.path_join("grass_%s.png" % s[0]))
	get_tree().quit()


func _ground_y(p: Vector2) -> float:
	# Mean height of the grass roots near p (blade cells hold their patches
	# relative to the cell node, so go through its transform).
	var sum := 0.0
	var k := 0
	for c in grass.get_children():
		if not c is MultiMeshInstance3D:
			continue
		var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
		for i in mm.instance_count:
			var o: Vector3 = (c as Node3D).transform * mm.get_instance_transform(i).origin
			if Vector2(o.x, o.z).distance_to(p) < 1.5:
				sum += o.y
				k += 1
	return sum / k if k > 0 else 0.0
