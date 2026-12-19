extends SceneTree

# Puts the pieces scatter_native.py placed into the quarry's Terrain3D regions,
# through Terrain3D's own instancer. The meshes are native_ground.gd's LITTER.
#
#   python tools/quarry/scatter_native.py <work dir>
#   godot --path . --headless -s tools/quarry/scatter_native.gd -- --from=<work dir> --data=<region dir>
#   godot --path . --headless -s tools/quarry/scatter_native.gd -- --from=<work dir> --real
#
# It replaces every piece of the meshes it knows, then loads the saved regions
# again and counts. Run it after repaint_native.gd --write: the heights and the
# paint it was placed by have to be the ones in the regions.

const DIR := "res://world/goblin_quarry/terrain3d/"
const FLOATS := 16


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var opt := {}
	for a: String in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		opt[kv[0]] = kv[1] if kv.size() > 1 else ""
	if not opt.has("from") or opt.has("real") == opt.has("data"):
		push_error("usage: see the header")
		quit(1)
		return
	var dir: String = DIR if opt.has("real") else opt.data
	var t3d := await _open(dir)
	var assets := t3d.assets
	var want := {}
	for id in assets.get_mesh_count():
		var asset: Terrain3DMeshAsset = assets.get_mesh_asset(id)
		var f := FileAccess.get_file_as_bytes(String(opt.from).path_join("litter_%s.bin" % asset.name)).to_float32_array()
		var xforms: Array[Transform3D] = []
		var colors := PackedColorArray()
		for i in range(0, f.size(), FLOATS):
			xforms.append(Transform3D(
				Vector3(f[i], f[i + 4], f[i + 8]), Vector3(f[i + 1], f[i + 5], f[i + 9]),
				Vector3(f[i + 2], f[i + 6], f[i + 10]), Vector3(f[i + 3], f[i + 7], f[i + 11])))
			colors.append(Color(f[i + 12], f[i + 13], f[i + 14], f[i + 15]))
		t3d.instancer.clear_by_mesh(id)
		if not xforms.is_empty():
			t3d.instancer.add_transforms(id, xforms, colors, false)
		want[id] = xforms.size()
	for loc: Vector2i in t3d.data.get_region_locations():
		t3d.data.get_region(loc).set_modified(true)
	t3d.data.save_directory(dir.trim_suffix("/"))
	t3d.queue_free()
	await process_frame
	t3d = await _open(dir, true)
	var ok := true
	for id: int in want:
		var got := _count(t3d, id)
		print("scatter: %s %d of %d, %d flattened" % [t3d.assets.get_mesh_asset(id).name, got.x, want[id], got.y])
		ok = ok and got.x == want[id] and got.y == 0
	print("scatter: %s in %s" % ["OK" if ok else "NOT ALL THERE", dir])
	t3d.queue_free()
	quit(0 if ok else 1)


func _open(dir: String, fresh := false) -> Terrain3D:
	var t3d: Terrain3D = (load(DIR + "quarry_terrain3d.tscn") as PackedScene).instantiate()
	t3d.assets = load(DIR + "quarry_t3d_assets_native.tres")
	var cam := Camera3D.new()
	root.add_child(cam)
	root.add_child(t3d)
	t3d.set_camera(cam)
	await process_frame
	if fresh:
		for loc: Vector2i in t3d.data.get_region_locations():
			var path := dir.path_join(Terrain3DUtil.location_to_filename(loc))
			t3d.data.add_region(ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE), false)
	elif dir != DIR:
		t3d.data_directory = dir
	await process_frame
	return t3d


## How many of a mesh the regions hold, and how many of those are flat.
func _count(t3d: Terrain3D, id: int) -> Vector2i:
	var n := Vector2i.ZERO
	for loc: Vector2i in t3d.data.get_region_locations():
		var cells: Dictionary = t3d.data.get_region(loc).instances.get(id, {})
		for cell: Vector2i in cells:
			for xf: Transform3D in cells[cell][0]:
				n += Vector2i(1, 1 if absf(xf.basis.determinant()) < 1e-9 else 0)
	return n
