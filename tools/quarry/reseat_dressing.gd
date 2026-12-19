extends "res://tools/quarry/regen_grass.gd"

# Puts the quarry's dressing back on the ground after the ground is reshaped:
# every rock, bush and tree in terrain.scn moves up or down with the ground
# under it, with its collider, and the ivy is grown again on the new faces.
# Nothing moves sideways, and what isn't scattered (water, log bridge, cave
# mouth, campfire) stays where it is.
#
#   godot --path . -s tools/quarry/reseat_dressing.gd -- --real
#   godot --path . -s tools/quarry/reseat_dressing.gd -- --work=<dir> --out=<dir>
#
# --real moves terrain.scn from the heights it stands on to the game's, then
# writes those down in terrain3d/height_seat/, so running it twice moves
# nothing twice. Grass is regen_grass.gd's: run that after it.
# --work writes a preview (terrain.scn and grass.scn, moved from the dir's
# height_<x>_<z>.bin to its new_height_<x>_<z>.bin) to --out instead.
#
# Run it windowed: headless Godot saves every MultiMesh transform as zero.

const SEAT := OUT + "terrain3d/height_seat/"
const BASE := OUT + "terrain3d/height_base/"
## A rock or bush whose ground is now steeper than this, and wasn't, is
## dropped: it would hang off a cliff.
const STEEP := 1.5
const HANG := 1.0

var _was := {}


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Run reseat_dressing.gd windowed: headless Godot saves every MultiMesh transform as zero.")
		quit(1)
		return
	var work := ""
	var out := ""
	var real := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--work="):
			work = a.trim_prefix("--work=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a == "--real":
			real = true
	if real == (work != "" and out != ""):
		push_error("Pass --real, or --work=<dir> and --out=<dir>.")
		quit(1)
		return
	_shape()
	_plan_trees()
	_walk_in_house(load("res://tools/quarry/prop_gen.gd").new())
	if real:
		_load_heights()
		_was = _read_heights(SEAT if DirAccess.dir_exists_absolute(SEAT) else BASE)
	else:
		_heights = _bins(work, "new_height_")
		_was = _bins(work, "height_")
	if _was.size() != _heights.size() or _was.is_empty():
		push_error("Heights missing: %d regions before, %d after." % [_was.size(), _heights.size()])
		quit(1)
		return
	var scene: Node = load(OUT + "terrain.scn").instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	_reseat(scene)
	_tint_mouth((scene.get_node("CaveMouth/Rock") as MeshInstance3D).mesh.surface_get_material(0))
	var old := scene.get_node("Vines")
	scene.remove_child(old)
	old.free()
	_vines(scene)
	for n: Node in [scene.get_node("Vines")] + scene.get_node("Vines").get_children():
		n.owner = scene
	var ok := _save(scene, (OUT if real else out + "/") + "terrain.scn")
	if real and ok:
		DirAccess.make_dir_recursive_absolute(SEAT)
		for loc: Vector2i in _heights:
			var img := Image.create_from_data(int(TURF_REGION), int(TURF_REGION), false, Image.FORMAT_RF, (_heights[loc] as PackedFloat32Array).to_byte_array())
			ok = ResourceSaver.save(img, SEAT + "height_%d_%d.res" % [loc.x, loc.y], ResourceSaver.FLAG_COMPRESS) == OK and ok
	elif not real:
		var grass: Node = load(OUT + "grass.scn").instantiate()
		_move_meshes(grass, INF)
		ok = _save(grass, out + "/grass.scn") and ok
	print("reseat: %s" % ("OK" if ok else "FAILED"))
	quit(0 if ok else 1)


func _save(node: Node, path: String) -> bool:
	var packed := PackedScene.new()
	packed.pack(node)
	return ResourceSaver.save(packed, path, ResourceSaver.FLAG_COMPRESS) == OK


func _bins(dir: String, prefix: String) -> Dictionary:
	var got := {}
	for f in DirAccess.get_files_at(dir):
		if f.begins_with(prefix) and f.ends_with(".bin"):
			var p := f.trim_prefix(prefix).trim_suffix(".bin").split("_")
			got[Vector2i(int(p[0]), int(p[1]))] = FileAccess.get_file_as_bytes(dir.path_join(f)).to_float32_array()
	return got


func _read_heights(dir: String) -> Dictionary:
	var got := {}
	for f in ResourceLoader.list_directory(dir):
		if f.ends_with(".res"):
			var p := f.trim_prefix("height_").trim_suffix(".res").split("_")
			got[Vector2i(int(p[0]), int(p[1]))] = (load(dir + f) as Image).get_data().to_float32_array()
	return got


## The ground before, at (x, z).
func _old_y(x: float, z: float) -> float:
	var now := _heights
	_heights = _was
	var y := _gy(x, z)
	_heights = now
	return y


func _slope(x: float, z: float) -> float:
	return Vector2(_gy(x + 0.5, z) - _gy(x - 0.5, z), _gy(x, z + 0.5) - _gy(x, z - 0.5)).length()


func _old_slope(x: float, z: float) -> float:
	return Vector2(_old_y(x + 0.5, z) - _old_y(x - 0.5, z), _old_y(x, z + 0.5) - _old_y(x, z - 0.5)).length()


func _hangs(at: Vector3) -> bool:
	return _slope(at.x, at.z) > STEEP and _old_slope(at.x, at.z) < HANG


func _reseat(scene: Node) -> void:
	_move_meshes(scene.get_node("Clutter"), STEEP)
	var moved := 0
	for c: CollisionShape3D in scene.get_node("Obstacles").get_children():
		var at := c.position
		if _hangs(at) and not c.shape is CylinderShape3D:
			c.free()
			continue
		c.position.y += _gy(at.x, at.z) - _old_y(at.x, at.z)
		moved += 1
	print("reseat: %d colliders kept" % moved)


## Trees are told by name: they stay whatever the slope, as their colliders do.
func _move_meshes(under: Node, steep: float) -> void:
	var kept := 0
	var dropped := {}
	var most := 0.0
	for n in under.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := n as MultiMeshInstance3D
		var mm := mmi.multimesh
		var to_world := mmi.transform
		var keep: Array[int] = []
		var at: Array[Transform3D] = []
		for i in mm.instance_count:
			var t := to_world * mm.get_instance_transform(i)
			var p := t.origin
			if steep < INF and not _is_tree(mmi.name) and _hangs(p):
				var kind := String(mmi.name).left(12)
				dropped[kind] = int(dropped.get(kind, 0)) + 1
				continue
			var dy := _gy(p.x, p.z) - _old_y(p.x, p.z)
			most = maxf(most, absf(dy))
			t.origin.y += dy
			keep.append(i)
			at.append(to_world.affine_inverse() * t)
		kept += keep.size()
		if keep.is_empty():
			mmi.get_parent().remove_child(mmi)
			mmi.free()
			continue
		var colors: Array[Color] = []
		var custom: Array[Color] = []
		for i in keep:
			if mm.use_colors:
				colors.append(mm.get_instance_color(i))
			if mm.use_custom_data:
				custom.append(mm.get_instance_custom_data(i))
		if keep.size() != mm.instance_count:
			mm.instance_count = keep.size()
		for j in keep.size():
			mm.set_instance_transform(j, at[j])
			if mm.use_colors:
				mm.set_instance_color(j, colors[j])
			if mm.use_custom_data:
				mm.set_instance_custom_data(j, custom[j])
	print("reseat: %s: %d pieces kept, moved up to %.1f m, dropped %s" % [under.name, kept, most, dropped])


func _is_tree(n: String) -> bool:
	for k in ["tree", "elder", "fir", "oak", "trunk", "log", "stump"]:
		if n.to_lower().contains(k):
			return true
	return false
