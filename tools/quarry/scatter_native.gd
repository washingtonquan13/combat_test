extends SceneTree

# Puts the pieces scatter_native.py placed into the quarry's Terrain3D regions,
# through Terrain3D's own instancer. The meshes are native_ground.gd's LITTER.
#
#   python tools/quarry/scatter_native.py <work dir>
#   godot --path . --headless -s tools/quarry/scatter_native.gd -- --from=<work dir> --data=<region dir>
#   godot --path . --headless -s tools/quarry/scatter_native.gd -- --from=<work dir> --real
#   godot --path . --headless -s tools/quarry/scatter_native.gd -- --deal --real
#
# Loose stones come in several shapes (KINDS): the places of one kind are dealt
# out among them. --deal does only that, to the pieces already in the regions;
# with --keep=0.1 it leaves one in ten of them.
#
# It replaces every piece of the meshes it knows, then loads the saved regions
# again and counts. Run it after repaint_native.gd --write: the heights and the
# paint it was placed by have to be the ones in the regions.

const DIR := "res://world/goblin_quarry/terrain3d/"
const FLOATS := 16
const KINDS := {
	"chip": ["chip", "chip_b", "chip_c", "chip_d"],
	"stone": ["stone", "stone_b", "stone_c", "stone_d"],
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var opt := {}
	for a: String in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		opt[kv[0]] = kv[1] if kv.size() > 1 else ""
	if opt.has("from") == opt.has("deal") or opt.has("real") == opt.has("data"):
		push_error("usage: see the header")
		quit(1)
		return
	var dir: String = DIR if opt.has("real") else opt.data
	var t3d := await _open(dir)
	var assets := t3d.assets
	var want := {}
	if opt.has("from"):
		for id in assets.get_mesh_count():
			var asset: Terrain3DMeshAsset = assets.get_mesh_asset(id)
			if String(asset.name).get_slice("_", 0) in KINDS and asset.name not in KINDS:
				continue  # dealt its share below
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
	else:
		for id in assets.get_mesh_count():
			want[id] = _count(t3d, id).x
	_deal(t3d, want, float(opt.get("keep", "1")))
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


## Shares each kind's places out evenly among its shapes, cell by cell, and
## notes in want how many each shape should then have.
func _deal(t3d: Terrain3D, want: Dictionary, keep: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20270101
	var id_of := {}
	for id in t3d.assets.get_mesh_count():
		id_of[t3d.assets.get_mesh_asset(id).name] = id
	for kind: String in KINDS:
		var ids: Array = KINDS[kind].map(func(n: String) -> int: return id_of[n])
		for id: int in ids:
			want[id] = 0
		var k := 0
		for loc: Vector2i in t3d.data.get_region_locations():
			var region := t3d.data.get_region(loc)
			var all := {}
			for id: int in ids:
				var held: Dictionary = region.instances.get(id, {})
				for cell: Vector2i in held:
					if not all.has(cell):
						all[cell] = [[], []]
					all[cell][0].append_array(held[cell][0])
					all[cell][1].append_array(Array(held[cell][1]))
				region.instances.erase(id)
			for cell: Vector2i in all:
				var shares: Array = ids.map(func(_id: int) -> Array:
					var xforms: Array[Transform3D] = []
					return [xforms, PackedColorArray(), true])
				for i in all[cell][0].size():
					if keep < 1.0 and rng.randf() >= keep:
						continue
					var s: int = k % ids.size()
					k += 1
					shares[s][0].append(all[cell][0][i])
					shares[s][1].append(all[cell][1][i])
					want[ids[s]] += 1
				for s in ids.size():
					if shares[s][0].is_empty():
						continue
					if not region.instances.has(ids[s]):
						region.instances[ids[s]] = {}
					region.instances[ids[s]][cell] = shares[s]


## How many of a mesh the regions hold, and how many of those are flat.
func _count(t3d: Terrain3D, id: int) -> Vector2i:
	var n := Vector2i.ZERO
	for loc: Vector2i in t3d.data.get_region_locations():
		var cells: Dictionary = t3d.data.get_region(loc).instances.get(id, {})
		for cell: Vector2i in cells:
			for xf: Transform3D in cells[cell][0]:
				n += Vector2i(1, 1 if absf(xf.basis.determinant()) < 1e-9 else 0)
	return n
