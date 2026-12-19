extends SceneTree

# Repaints the quarry's Terrain3D colour and control maps for Terrain3D's own
# shader. The rules are in repaint_native.py; this is its way in and out of the
# region files.
#
#   godot --path . --headless -s tools/quarry/repaint_native.gd -- --export=<work dir>
#   python tools/quarry/repaint_native.py <work dir> [key=value ...]
#   godot --path . --headless -s tools/quarry/repaint_native.gd -- --write=<work dir> --out=<dir>
#   godot --path . --headless -s tools/quarry/repaint_native.gd -- --write=<work dir> --real
#   godot --path . --headless -s tools/quarry/repaint_native.gd -- --restore
#
# --out writes whole region files to another directory, to look at with
# ground_look_ab.gd's data=<dir>; --real writes the quarry's own. The old paint
# comes from paint_base/ every time, so a repaint never builds on the last one,
# --restore puts paint_base/ back, for the old shader.
#
# Hand work survives. paint_last/ holds what this tool last wrote; any texel of
# the quarry's own maps that differs from it was painted or sculpted by hand, and
# is put back over the new output. Add --fresh to a --write to drop the hand work.
# --seed makes paint_last/ from the ground as it is: that calls everything on it
# the tool's own, so it is only for a ground nobody has touched.
#
# Add --heights to a --write to take new_height_*.bin from the work dir too
# (reshape_native.py makes them). The first --real one keeps the heights as they
# were in height_base/, and --export always reads those, so a reshape never
# builds on the last one either.

const DIR := "res://world/goblin_quarry/terrain3d/"
const HEIGHT_BASE := DIR + "height_base/"
const LAST := DIR + "paint_last/"
const KINDS: Array[String] = ["color", "control", "height"]
const REGION := 256

var t3d: Terrain3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var opt := {}
	for a: String in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		opt[kv[0]] = kv[1] if kv.size() > 1 else ""
	t3d = (load(DIR + "quarry_terrain3d.tscn") as PackedScene).instantiate()
	var cam := Camera3D.new()
	root.add_child(cam)
	root.add_child(t3d)
	t3d.set_camera(cam)
	await process_frame
	await process_frame
	var ok := false
	if opt.has("export"):
		ok = _export(opt.export)
	elif opt.has("write") and opt.has("real") != opt.has("out"):
		var maps := _painted(opt.write, opt.has("heights"))
		var kept := maps if opt.has("fresh") else _with_hand_work(maps)
		ok = not kept.is_empty() and _write(kept, DIR if opt.has("real") else String(opt.out))
		if ok and opt.has("real"):
			ok = _remember(maps)
	elif opt.has("seed"):
		ok = _remember(_live())
	elif opt.has("restore"):
		ok = _write(_base(), DIR)
	else:
		push_error("usage: see the header")
	t3d.queue_free()
	quit(0 if ok else 1)


func _base() -> Dictionary:
	var out := {}
	for loc: Vector2i in t3d.data.get_region_locations():
		var tag := "%d_%d.res" % [loc.x, loc.y]
		out[loc] = [load(DIR + "paint_base/color_" + tag), load(DIR + "paint_base/control_" + tag)]
	return out


func _export(dir: String) -> bool:
	DirAccess.make_dir_recursive_absolute(dir)
	var base := _base()
	for loc: Vector2i in base:
		var kept := HEIGHT_BASE + "height_%d_%d.res" % [loc.x, loc.y]
		var now: Image = load(kept) if ResourceLoader.exists(kept) else t3d.data.get_region(loc).height_map
		var h := now.duplicate() as Image
		h.clear_mipmaps()
		h.convert(Image.FORMAT_RF)
		var tag := "_%d_%d.bin" % [loc.x, loc.y]
		_put(dir.path_join("height" + tag), h.get_data())
		_put(dir.path_join("color" + tag), (base[loc][0] as Image).get_data())
		_put(dir.path_join("control" + tag), (base[loc][1] as Image).get_data())
	# The bake's own shapes, so the rules keep no copy of them.
	var k: Dictionary = (load("res://tools/quarry/bake_goblin_quarry.gd") as GDScript).get_script_constant_map()
	var shapes := {}
	for n: String in ["CAMP", "ROAD", "FLOOR_PATH", "STREAM", "POND", "POND_R", "GULLY_HW", "CAVE_MOUTH", "CAVE_FLOOR",
			"CAMP_O", "SADDLE_ROAD", "CAMP_ROAD", "TOWN_PATH", "SPOIL", "X0", "X1", "Z0", "Z1"]:
		shapes[n] = _plain(k[n])
	shapes.CAMP_HALF = (k.RaidCampBuilder as GDScript).get_script_constant_map().HALF
	_put(dir.path_join("shapes.json"), JSON.stringify(shapes).to_utf8_buffer())
	print("repaint: exported %d regions to %s" % [base.size(), dir])
	return true


func _plain(v: Variant) -> Variant:
	if v is Vector2:
		return [v.x, v.y]
	if v is Array:
		return (v as Array).map(_plain)
	return v


func _put(path: String, bytes: PackedByteArray) -> void:
	FileAccess.open(path, FileAccess.WRITE).store_buffer(bytes)


func _painted(dir: String, heights: bool) -> Dictionary:
	var out := {}
	for loc: Vector2i in t3d.data.get_region_locations():
		var tag := "_%d_%d.bin" % [loc.x, loc.y]
		out[loc] = [
			Image.create_from_data(REGION, REGION, false, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes(dir.path_join("new_color" + tag))),
			Image.create_from_data(REGION, REGION, false, Image.FORMAT_RF, FileAccess.get_file_as_bytes(dir.path_join("new_control" + tag)))]
		if heights:
			out[loc].append(Image.create_from_data(REGION, REGION, false, Image.FORMAT_RF, FileAccess.get_file_as_bytes(dir.path_join("new_height" + tag))))
	return out


func _live() -> Dictionary:
	var out := {}
	for loc: Vector2i in t3d.data.get_region_locations():
		var reg := t3d.data.get_region(loc)
		out[loc] = [reg.color_map, reg.control_map, reg.height_map].map(_bare)
	return out


func _bare(map: Image) -> Image:
	var img := map.duplicate() as Image
	img.clear_mipmaps()
	return img


func _remember(maps: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LAST))
	for loc: Vector2i in maps:
		for i in maps[loc].size():
			var path := LAST + "%s_%d_%d.res" % [KINDS[i], loc.x, loc.y]
			if ResourceSaver.save(_bare(maps[loc][i]), path, ResourceSaver.FLAG_COMPRESS) != OK:
				push_error("repaint: could not save " + path)
				return false
	print("repaint: remembered %d regions" % maps.size())
	return true


# The new maps with every texel put back that isn't as this tool left it.
# Empty when there's nothing to compare with: guessing could cost hand work.
func _with_hand_work(maps: Dictionary) -> Dictionary:
	var out := {}
	var live := _live()
	var count: Array[int] = [0, 0, 0]
	for loc: Vector2i in maps:
		out[loc] = []
		for i in maps[loc].size():
			var path := LAST + "%s_%d_%d.res" % [KINDS[i], loc.x, loc.y]
			if not ResourceLoader.exists(path):
				push_error("repaint: no %s, so hand work can't be told apart. --seed it, or --fresh to drop hand work." % path)
				return {}
			# All three formats are 4 bytes a texel.
			var now: PackedInt32Array = (live[loc][i] as Image).get_data().to_int32_array()
			var last: PackedInt32Array = (load(path) as Image).get_data().to_int32_array()
			var img: Image = maps[loc][i]
			if now != last:
				var made := img.get_data().to_int32_array()
				for t in now.size():
					if now[t] != last[t]:
						made[t] = now[t]
						count[i] += 1
				img = Image.create_from_data(REGION, REGION, false, img.get_format(), made.to_byte_array())
			out[loc].append(img)
	print("repaint: kept hand work on %d colour, %d texture and %d height texels" % count)
	return out


func _write(maps: Dictionary, dir: String) -> bool:
	for loc: Vector2i in maps:
		var reg := t3d.data.get_region(loc)
		var col := (maps[loc][0] as Image).duplicate() as Image
		col.generate_mipmaps()  # as Terrain3D keeps its colour maps
		reg.color_map = col
		reg.control_map = maps[loc][1]
		if maps[loc].size() > 2:
			if dir == DIR:
				_keep_height(loc, reg.height_map)
			reg.height_map = maps[loc][2]
		reg.set_modified(true)
	t3d.data.calc_height_range(true)
	t3d.data.update_maps(Terrain3DRegion.TYPE_MAX, true, false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	t3d.data.save_directory(dir.trim_suffix("/"))
	print("repaint: wrote %d regions to %s" % [maps.size(), dir])
	return true


func _keep_height(loc: Vector2i, h: Image) -> void:
	var path := HEIGHT_BASE + "height_%d_%d.res" % [loc.x, loc.y]
	if ResourceLoader.exists(path):
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(HEIGHT_BASE))
	ResourceSaver.save(h.duplicate(), path, ResourceSaver.FLAG_COMPRESS)
