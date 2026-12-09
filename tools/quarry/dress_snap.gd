extends "res://tools/quarry/grass_bench.gd"
## Stills of the quarry's trees and stones as the game camera and a close eye
## see them. Finds one or two placed copies of each kind by mesh name. Run
## windowed on the Forward+ build:
##   godot --path <project> res://tools/quarry/dress_snap.tscn -- <out_dir>

const KINDS := ["gen_elder_0_near", "gen_elder_1_near", "gen_elder_2_near", "rock_moss_set_01", "rock_moss_set_02", "rock_face", "rock_07", "rock_09", "coast_rocks"]
## Name, distance, pitch.
const VIEWS := [["game", 14.0, 50.0], ["close", 5.0, 16.0]]


func _spots() -> Dictionary:
	var out := {}
	var stack: Array[Node] = [terrain]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var at := []
		var path := ""
		if n is MultiMeshInstance3D and n.multimesh != null and n.multimesh.mesh != null:
			path = n.multimesh.mesh.resource_path
			var mm: MultiMesh = n.multimesh
			# The biggest copy in the batch: the one the eye lands on.
			var best := 0
			for i in mm.instance_count:
				if mm.get_instance_transform(i).basis.get_scale().x > mm.get_instance_transform(best).basis.get_scale().x:
					best = i
			if mm.instance_count > 0:
				at.append((n.global_transform * mm.get_instance_transform(best)).origin)
		elif n is MeshInstance3D and n.mesh != null:
			path = n.mesh.resource_path
			at.append(n.global_position)
		for k: String in KINDS:
			if path.contains(k):
				if not out.has(k):
					out[k] = []
				if out[k].size() < 2:
					out[k].append_array(at)
	return out


func _run() -> void:
	_build()
	await _frames(200)
	var spots := _spots()
	for k: String in KINDS:
		if not spots.has(k):
			print("dress snap: no %s found" % k)
			continue
		var tree := k.begins_with("gen_")
		var p: Vector3 = spots[k][0]
		for v in VIEWS:
			var dist: float = v[1] * ((3.2 if v[0] == "game" else 6.5) if tree else 1.0)
			var focus := p + Vector3(0, 8.0 if tree else 0.3, 0)
			var pitch := deg_to_rad(v[2])
			cam.position = focus + Vector3(0.0, sin(pitch), cos(pitch)) * dist
			cam.look_at(focus, Vector3.UP)
			await _frames(40)
			sv.get_texture().get_image().save_png(out_dir.path_join("%s_%s.png" % [k.trim_suffix("_"), v[0]]))
		print("dress snap: %s at %s" % [k, p])
	get_tree().quit()
