extends SceneTree

# Places the quarry's ground marks (ash, cart ruts, drag marks, cracked mud,
# spills) as Decal nodes, into world/goblin_quarry/ground_dressing.tscn.
#
#   python tools/quarry/decal_textures.py <work dir>
#   godot --path . --position 1960,40 -s tools/quarry/ground_decals.gd -- --from=<work dir>
#
# Each mark sits on Terrain3D's ground and leans with it. To move one by hand,
# edit the scene; a rerun writes the table below again.

const DIR := "res://world/goblin_quarry/"
const OUT := DIR + "decals/"
const SCENE := DIR + "ground_dressing.tscn"
const UNIT_LAYER := 2  # Unit.RENDER_LAYER: a mark never paints a boot

# mark, x, z, turn (degrees; 0 runs along Z), width, length, strength
const MARKS := [
	["ash", 0.0, -48.0, 20, 3.4, 3.2, 1.0],
	["ash", 66.0, -7.0, 75, 3.6, 3.4, 1.0],
	["ash", 59.6, -1.5, 160, 2.0, 1.8, 0.75],
	["ash", 8.6, -44.2, 250, 1.9, 2.1, 0.7],
	["drag", 2.6, -43.6, 35, 1.5, 4.2, 0.9],
	["drag", -5.2, -43.4, -40, 1.4, 4.0, 0.85],
	["drag", 9.0, -53.0, 15, 1.8, 5.0, 0.9],
	["drag", -9.5, -50.2, 80, 1.6, 4.4, 0.9],
	["drag", 69.0, -14.6, 25, 1.5, 4.2, 0.9],
	["drag", 57.2, 3.4, 70, 1.5, 4.0, 0.85],
	["drag", -13.0, -74.5, 10, 1.7, 4.8, 0.9],
	["cracks", 5.4, -54.4, 10, 3.6, 3.2, 0.9],
	["cracks", -7.0, -52.6, 130, 3.0, 3.4, 0.85],
	["cracks", 10.6, -40.8, 60, 3.0, 2.6, 0.85],
	["cracks", 61.5, -12.0, 200, 3.2, 2.8, 0.8],
	["cracks", 16.2, -20.4, 300, 2.8, 3.2, 0.9],
	["spill", -2.9, -40.4, 0, 1.6, 1.5, 0.8],
	["spill", 5.0, -42.9, 110, 1.4, 1.5, 0.8],
	["spill", 54.9, 2.9, 40, 1.7, 1.6, 0.8],
	["spill", 63.4, -4.2, 200, 1.3, 1.4, 0.75],
	["spill", 0.9, 34.7, 70, 1.7, 1.6, 0.85],
]
# Carts use these: [points, where along it the ruts show (metres from its start)].
# Pieces 3.4 m apart join into one track. None where the road fords the stream.
const ROADS := [
	[[Vector2(2, 22), Vector2(8, 0), Vector2(13, -20), Vector2(15.5, -33.5)], [5.0, 8.4, 11.8, 15.2, 27.0, 30.4, 33.8, 37.2]],
	[[Vector2(15.5, -31), Vector2(24, -32.5), Vector2(34, -31.5), Vector2(46, -32), Vector2(57, -33)], [9.0, 12.4, 15.8, 28.0, 31.4]],
	[[Vector2(66, -20), Vector2(66.6, -28), Vector2(64.6, -38), Vector2(67, -48)], [2.0, 5.4, 8.8, 12.2, 19.0, 22.4]],
	[[Vector2(9.5, -50), Vector2(5, -48.5), Vector2(0, -46.5), Vector2(-7, -48)], [2.5, 5.9]],
]
const RUT := Vector2(2.2, 4.4)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var from := ""
	for a: String in OS.get_cmdline_user_args():
		from = a.trim_prefix("--from=") if a.begins_with("--from=") else from
	if from == "":
		push_error("usage: see the header")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for mark in ["ash", "ruts", "drag", "cracks", "spill"]:
		if not _pack(from, mark, "color") or not _pack(from, mark, "normal"):
			quit(1)
			return
	var t: Terrain3D = (load(DIR + "terrain3d/quarry_terrain3d.tscn") as PackedScene).instantiate()
	var had := t.get_node_or_null(^"GroundDressing")
	if had:
		had.free()
	root.add_child(t)
	await process_frame
	var top := Node3D.new()
	top.name = "GroundDressing"
	for m: Array in MARKS:
		_place(top, t, m[0], Vector2(m[1], m[2]), deg_to_rad(m[3]), Vector2(m[4], m[5]), m[6])
	for road: Array in ROADS:
		for along: float in road[1]:
			var left := along
			for i in road[0].size() - 1:
				var a: Vector2 = road[0][i]
				var b: Vector2 = road[0][i + 1]
				if left <= a.distance_to(b):
					var dir := (b - a).normalized()
					_place(top, t, "ruts", a + dir * left, atan2(dir.x, dir.y), RUT, 1.0)
					break
				left -= a.distance_to(b)
	var scene := PackedScene.new()
	scene.pack(top)
	var err := ResourceSaver.save(scene, SCENE)
	print("decals: %d in %s, error %d" % [top.get_child_count(), SCENE, err])
	top.free()
	quit(err)


func _place(top: Node3D, t: Terrain3D, mark: String, at: Vector2, turn: float, size: Vector2, strength: float) -> void:
	var p := Vector3(at.x, 0.0, at.y)
	p.y = t.data.get_surface_height(p)
	# The slope over the mark's own size, not of one texel.
	var e := size.x * 0.5
	var up := Vector3(
		t.data.get_surface_height(p - Vector3(e, 0, 0)) - t.data.get_surface_height(p + Vector3(e, 0, 0)), 2.0 * e,
		t.data.get_surface_height(p - Vector3(0, 0, e)) - t.data.get_surface_height(p + Vector3(0, 0, e))).normalized()
	if up.y < 0.85 or is_nan(p.y):
		push_error("%s at %s is on ground too steep for it" % [mark, at])
	var along := Vector3(sin(turn), 0.0, cos(turn)).slide(up).normalized()
	var d := Decal.new()
	d.size = Vector3(size.x, 1.2, size.y)
	d.texture_albedo = load(OUT + mark + "_color.res")
	d.texture_normal = load(OUT + mark + "_normal.res")
	d.modulate = Color(1, 1, 1, strength)
	d.normal_fade = 0.35
	d.cull_mask = 0xFFFFF & ~(1 << (UNIT_LAYER - 1))
	d.distance_fade_enabled = true
	d.distance_fade_begin = 50.0
	d.distance_fade_length = 15.0
	d.transform = Transform3D(Basis(up.cross(along), up, along), p)
	top.add_child(d, true)
	d.name = "%s%d" % [mark.capitalize(), top.get_child_count()]
	d.owner = top


func _pack(from: String, mark: String, kind: String) -> bool:
	var img := Image.load_from_file(from.path_join("%s_%s.png" % [mark, kind]))
	if img == null:
		push_error("no %s_%s.png in %s" % [mark, kind, from])
		return false
	img.generate_mipmaps(kind == "normal")
	var err := img.compress(Image.COMPRESS_S3TC if kind == "color" else Image.COMPRESS_BPTC,
		Image.COMPRESS_SOURCE_SRGB if kind == "color" else Image.COMPRESS_SOURCE_GENERIC)
	if err == OK:
		err = ResourceSaver.save(ImageTexture.create_from_image(img), OUT + "%s_%s.res" % [mark, kind], ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("can't write %s_%s: %d" % [mark, kind, err])
	return err == OK
