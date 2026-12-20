extends SceneTree
## Writes the humanoid profile's reference pose (the rest every game clip is keyed against) for the body lab:
## godot --headless --path . -s res://tools/body_lab/godot/dump_profile.gd
func _init() -> void:
	var p := SkeletonProfileHumanoid.new()
	var out := {}
	for i in p.bone_size:
		var t := p.get_reference_pose(i)
		var q := t.basis.get_rotation_quaternion()
		out[String(p.get_bone_name(i))] = {"parent": String(p.get_bone_parent(i)), "pos": [t.origin.x, t.origin.y, t.origin.z], "rot": [q.x, q.y, q.z, q.w]}
	var f := FileAccess.open("res://reports/body_lab/godot/profile.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, " "))
	f.close()
	for path in ["idle", "run"]:
		var a: Animation = (load("res://assets/locomotion_animations.tres") as AnimationLibrary).get_animation(path)
		print(path, " ", a.length, " tracks ", a.get_track_count())
		for t in a.get_track_count():
			if a.track_get_type(t) != Animation.TYPE_ROTATION_3D:
				print("  ", a.track_get_path(t), " type ", a.track_get_type(t), " first ", a.track_get_key_value(t, 0))
	quit()
