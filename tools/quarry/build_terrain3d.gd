extends SceneTree

# Builds the quarry's ground as Terrain3D data, from the bake's own height and
# paint grid (tools/quarry/bake_goblin_quarry.gd `-- --dump-heights <file>`).
# Milestone 1 of the Terrain3D migration: nothing in the game reads it yet.
#
#   godot --path . --headless -s tools/quarry/build_terrain3d.gd -- --build <dump>
#   godot --path . --headless -s tools/quarry/build_terrain3d.gd -- --check <dump>
#   godot --path . -s tools/quarry/build_terrain3d.gd -- --stills <dump> <out_dir>
#
# --build writes everything under world/goblin_quarry/terrain3d/ from nothing:
# the region files, four packed ground textures, the assets and material
# resources, and quarry_terrain3d.tscn (one Terrain3D node). --check loads that
# scene and measures its heights against the dump. --stills (windowed, Forward+)
# renders the old baked ground and the new one from the same cameras.
#
# Terrain3D 1.0.2 has no height-blending switch: its shader always weighs the
# two layers at a pixel by their texture's height (alpha of the albedo).

const DIR := "res://world/goblin_quarry/terrain3d/"
const TEX_DIR := DIR + "textures/"
const SCENE := DIR + "quarry_terrain3d.tscn"
const ASSETS := DIR + "quarry_t3d_assets.tres"
const MATERIAL := DIR + "quarry_t3d_material.tres"
const OLD_TERRAIN := "res://world/goblin_quarry/terrain.scn"
const ENV := "res://world/goblin_quarry/quarry_environment.tres"
const SRC := "res://assets/level/quarry/textures/"

const SPACING := 0.4
const REGION := 256

# The bake's paint order (rock, soil, grass, dirt) is the texture id order.
# Tiles per metre from quarry_ground.gdshaderinc (rock_tile, soil_tile,
# grass_tile, dirt_tile). Tint: the flat colour the old shader multiplies the
# layer by, where it is a plain multiply (soil, dirt); the rest of the old
# shader's colour work (rock desaturation, grass floor, dirt desaturation,
# drift, damp) has no Terrain3D asset equivalent and is left out.
const LAYERS := [
	{"name": "rock", "src": "rock_face_03", "tile": 0.22, "tint": Color(1, 1, 1)},
	{"name": "soil", "src": "forest_ground_04", "tile": 0.30, "tint": Color(0.72, 0.68, 0.6)},
	{"name": "grass", "src": "grass_path_2", "tile": 0.33, "tint": Color(1, 1, 1)},
	{"name": "dirt", "src": "dirt_floor", "tile": 0.36, "tint": Color(0.74, 0.72, 0.66)},
]
# The old shader's NORMAL_MAP_DEPTH.
const NORMAL_DEPTH := 1.1

# Stills: a spot where soil, grass and dirt paint all meet (picked from the
# dump), seen as the quarry camera sees it: looking toward -Z, focus 1 m over
# the ground, pitch from crpg_camera.gd (65 at 25 m, 35.25 at 8 m).
const SPOT := Vector2(65.6, 22.4)
const SHOTS := [["25", 25.0, 65.0], ["8", 8.0, 35.25]]
const SIZE := Vector2i(1920, 1080)

var nx := 0
var nz := 0
var x0 := 0.0
var z0 := 0.0
var cell := 0.0
var heights := PackedFloat32Array()
var paint := PackedFloat32Array()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- --build|--check|--stills <dump> [out_dir]")
		quit(1)
		return
	if not _read_dump(args[1]):
		quit(1)
		return
	var ok := false
	match args[0]:
		"--build":
			ok = await _build()
		"--check":
			ok = await _check()
		"--stills":
			ok = await _stills(args[2] if args.size() > 2 else "res://reports/terrain3d/m1")
		_:
			push_error("unknown mode %s" % args[0])
	quit(0 if ok else 1)


func _read_dump(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("can't open dump %s" % path)
		return false
	nx = f.get_32()
	nz = f.get_32()
	x0 = f.get_float()
	z0 = f.get_float()
	cell = f.get_float()
	heights = f.get_buffer(nx * nz * 4).to_float32_array()
	paint = f.get_buffer(nx * nz * 16).to_float32_array()
	if heights.size() != nx * nz or paint.size() != nx * nz * 4:
		push_error("dump is short")
		return false
	# Every sample must land on a Terrain3D vertex.
	if not is_equal_approx(cell, SPACING) or absf(x0 / SPACING - roundf(x0 / SPACING)) > 1e-4 or absf(z0 / SPACING - roundf(z0 / SPACING)) > 1e-4:
		push_error("grid (%f, %f, %f) is not on the %.2f m vertex grid" % [x0, z0, cell, SPACING])
		return false
	print("dump: %d x %d from (%.1f, %.1f), cell %.2f" % [nx, nz, x0, z0, cell])
	return true


func _h(ix: int, iz: int) -> float:
	return heights[clampi(ix, 0, nx - 1) + clampi(iz, 0, nz - 1) * nx]


# ------------------------------------------------------------------ build

func _build() -> bool:
	var t0 := Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEX_DIR))
	_clear_regions()
	var assets := _build_assets()
	if assets == null:
		return false
	var mat := Terrain3DMaterial.new()
	# Outside the regions nothing is drawn, as the old ground ended at its grid.
	mat.world_background = Terrain3DMaterial.NONE
	if ResourceSaver.save(mat, MATERIAL) != OK:
		push_error("can't save %s" % MATERIAL)
		return false

	var t := Terrain3D.new()
	t.vertex_spacing = SPACING
	if t.region_size != REGION:
		t.change_region_size(REGION)
	t.material = load(MATERIAL)
	t.assets = load(ASSETS)
	var cam := Camera3D.new()
	root.add_child(cam)
	root.add_child(t)
	t.set_camera(cam)
	await process_frame

	var images := _region_images()
	t.data.import_images([images[0], images[1], null], images[2], 0.0, 1.0)
	t.data.save_directory(DIR.trim_suffix("/"))
	print("build: %d regions at %s, spacing %.2f, region size %d" % [t.data.get_region_count(), str(t.data.get_region_locations()), t.vertex_spacing, t.region_size])
	t.queue_free()
	cam.queue_free()
	await process_frame

	# The scene: one Terrain3D node pointing at the saved data and resources.
	var node := Terrain3D.new()
	node.name = "QuarryTerrain3D"
	node.vertex_spacing = SPACING
	if node.region_size != REGION:
		node.change_region_size(REGION)
	node.material = load(MATERIAL)
	node.assets = load(ASSETS)
	node.data_directory = DIR.trim_suffix("/")
	var packed := PackedScene.new()
	packed.pack(node)
	var err := ResourceSaver.save(packed, SCENE)
	node.free()
	if err != OK:
		push_error("can't save %s: %d" % [SCENE, err])
		return false
	print("build: done in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	return true


func _clear_regions() -> void:
	# Region files from an earlier build: a smaller grid would leave strays.
	var d := DirAccess.open(DIR)
	if d == null:
		return
	for f in d.get_files():
		if f.begins_with("terrain3d") and f.ends_with(".res"):
			d.remove(f)


func _region_images() -> Array:
	# The grid padded out to whole regions. Inside a region but outside the
	# grid the edge sample is carried straight out (no cliff, no hole): a
	# hole would also drop the grid's outer ring of cells, since Terrain3D
	# discards every triangle touching a hole vertex.
	var ox := roundi(x0 / SPACING)
	var oz := roundi(z0 / SPACING)
	var rx0 := floori(float(ox) / REGION) * REGION
	var rz0 := floori(float(oz) / REGION) * REGION
	var rx1 := ceili(float(ox + nx) / REGION) * REGION
	var rz1 := ceili(float(oz + nz) / REGION) * REGION
	var w := rx1 - rx0
	var d := rz1 - rz0
	var hs := PackedFloat32Array()
	hs.resize(w * d)
	var cs := PackedInt32Array()
	cs.resize(w * d)
	# One control value per grid sample, then the same padding as the heights.
	var grid_ctrl := PackedInt32Array()
	grid_ctrl.resize(nx * nz)
	for i in nx * nz:
		grid_ctrl[i] = _control(i)
	for pz in d:
		var iz := clampi(rz0 + pz - oz, 0, nz - 1)
		for px in w:
			var ix := clampi(rx0 + px - ox, 0, nx - 1)
			hs[px + pz * w] = heights[ix + iz * nx]
			cs[px + pz * w] = grid_ctrl[ix + iz * nx]
	var himg := Image.create_from_data(w, d, false, Image.FORMAT_RF, hs.to_byte_array())
	var cimg := Image.create_from_data(w, d, false, Image.FORMAT_RF, cs.to_byte_array())
	print("build: images %d x %d from vertex (%d, %d)" % [w, d, rx0, rz0])
	return [himg, cimg, Vector3(rx0 * SPACING, 0.0, rz0 * SPACING)]


func _control(i: int) -> int:
	# Base: the heaviest layer. Overlay: the second. Blend: the overlay's share
	# of the two (0 = all base), so it never passes 0.5.
	var a := -1
	var b := -1
	for k in 4:
		var v := paint[i * 4 + k]
		if a < 0 or v > paint[i * 4 + a]:
			b = a
			a = k
		elif b < 0 or v > paint[i * 4 + b]:
			b = k
	var wa := paint[i * 4 + a]
	var wb := paint[i * 4 + b]
	var blend := wb / (wa + wb) if wa + wb > 0.0 else 0.0
	return Terrain3DUtil.enc_base(a) | Terrain3DUtil.enc_overlay(b) | Terrain3DUtil.enc_blend(roundi(blend * 255.0))


func _build_assets() -> Terrain3DAssets:
	var assets := Terrain3DAssets.new()
	# Terrain3D 1.0.2's shader scales every texture's UV by the control map's
	# scale field, which decodes to 0.5 at the default (0) bits
	# (DECODE_SCALE in its shader), so uv_scale is twice the tile wanted.
	var control_scale := 0.9 - float((0 + 3) % 8 + 1) * 0.1
	for i in LAYERS.size():
		var l: Dictionary = LAYERS[i]
		var diff := _src_image(l.src + "_diff_2k.jpg")
		var nor := _src_image(l.src + "_nor_gl_2k.jpg")
		var armh := _src_image(l.src + "_armh_2k.png")
		if diff == null or nor == null or armh == null:
			return null
		# ARM-height: R ambient occlusion, G roughness, B height.
		var alb := Terrain3DUtil.pack_image(diff, armh, false, false, false, 2)
		var nrm := Terrain3DUtil.pack_image(nor, armh, false, false, false, 1)
		_check_pack(alb, armh, 2, l.name + " albedo+height")
		_check_pack(nrm, armh, 1, l.name + " normal+roughness")
		var alb_path := TEX_DIR + "%s_albedo_height.res" % l.name
		var nrm_path := TEX_DIR + "%s_normal_rough.res" % l.name
		if not _save_texture(alb, alb_path, true) or not _save_texture(nrm, nrm_path, false):
			return null
		var ta := Terrain3DTextureAsset.new()
		ta.name = l.name
		ta.id = i
		ta.albedo_texture = load(alb_path)
		ta.normal_texture = load(nrm_path)
		ta.albedo_color = l.tint
		ta.uv_scale = l.tile / control_scale
		ta.normal_depth = NORMAL_DEPTH
		assets.set_texture(i, ta)
	if ResourceSaver.save(assets, ASSETS) != OK:
		push_error("can't save %s" % ASSETS)
		return null
	return assets


func _src_image(file: String) -> Image:
	# The source file itself, not its import: the import is already
	# VRAM-compressed, and packing that would compress it twice.
	var img := Image.load_from_file(ProjectSettings.globalize_path(SRC + file))
	if img == null or img.is_empty():
		push_error("can't read %s" % file)
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


func _check_pack(packed: Image, src: Image, channel: int, what: String) -> void:
	# pack_image's alpha_channel index is only documented by name; make sure
	# the alpha holds the channel meant.
	var worst := 0.0
	for p: Vector2i in [Vector2i(3, 5), Vector2i(700, 1200), Vector2i(1500, 300), Vector2i(2000, 2000)]:
		worst = maxf(worst, absf(packed.get_pixelv(p).a - src.get_pixelv(p)[channel]))
	if worst > 0.01:
		push_error("%s: alpha doesn't match source channel %d (off by %.3f)" % [what, channel, worst])


func _save_texture(img: Image, path: String, srgb: bool) -> bool:
	# DXT5 with mipmaps: what Terrain3D wants for its texture arrays, and every
	# layer the same size and format. Saved as .res so nothing needs importing.
	img.generate_mipmaps(not srgb)
	var err := img.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_SRGB if srgb else Image.COMPRESS_SOURCE_GENERIC)
	if err != OK:
		push_error("can't compress %s: %d" % [path, err])
		return false
	err = ResourceSaver.save(ImageTexture.create_from_image(img), path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("can't save %s: %d" % [path, err])
		return false
	return true


# ------------------------------------------------------------------ check

func _gy(x: float, z: float) -> float:
	# The old ground's height: each cell split on (ix+1, iz)-(ix, iz+1), as
	# the bake's _gy.
	var fx := (x - x0) / cell
	var fz := (z - z0) / cell
	var ix := clampi(int(floor(fx)), 0, nx - 2)
	var iz := clampi(int(floor(fz)), 0, nz - 2)
	fx -= ix
	fz -= iz
	var ha := _h(ix, iz)
	var hb := _h(ix + 1, iz)
	var hc := _h(ix, iz + 1)
	var hd := _h(ix + 1, iz + 1)
	if fx + fz <= 1.0:
		return ha + (hb - ha) * fx + (hc - ha) * fz
	return hd + (hc - hd) * (1.0 - fx) + (hb - hd) * (1.0 - fz)


func _check() -> bool:
	var t0 := Time.get_ticks_msec()
	var t: Terrain3D = (load(SCENE) as PackedScene).instantiate()
	var cam := Camera3D.new()
	root.add_child(cam)
	root.add_child(t)
	t.set_camera(cam)
	await process_frame
	await process_frame
	var data := t.data
	print("check: Terrain3D %s, %d regions %s, spacing %.2f, region size %d, collision mode %d" % [
		t.get_version(), data.get_region_count(), str(data.get_region_locations()), t.vertex_spacing, t.region_size, t.collision_mode])

	# Every grid sample: should be exact.
	var worst := 0.0
	var worst_at := Vector2.ZERO
	var nan := 0
	for iz in nz:
		for ix in nx:
			var x := x0 + ix * cell
			var z := z0 + iz * cell
			var v := data.get_height(Vector3(x, 0.0, z))
			if is_nan(v):
				nan += 1
				continue
			var e := absf(v - heights[ix + iz * nx])
			if e > worst:
				worst = e
				worst_at = Vector2(x, z)
	print("check: grid samples %d, max |error| %.6f m at %s, NaN %d" % [nx * nz, worst, worst_at, nan])

	# Off the samples, against the old triangles: every cell centre, then
	# random points.
	var errs := PackedFloat32Array()
	for iz in nz - 1:
		for ix in nx - 1:
			var x := x0 + (ix + 0.5) * cell
			var z := z0 + (iz + 0.5) * cell
			errs.append(absf(data.get_height(Vector3(x, 0.0, z)) - _gy(x, z)))
	_report("cell centres", errs)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	errs = PackedFloat32Array()
	for i in 200000:
		var x := rng.randf_range(x0, x0 + (nx - 1) * cell)
		var z := rng.randf_range(z0, z0 + (nz - 1) * cell)
		errs.append(absf(data.get_height(Vector3(x, 0.0, z)) - _gy(x, z)))
	_report("random points", errs)

	# The paint: base and overlay ids at a spread of samples.
	var bad := 0
	var n := 0
	for iz in range(0, nz, 7):
		for ix in range(0, nx, 7):
			var i := ix + iz * nx
			var want := _control(i)
			var p := Vector3(x0 + ix * cell, 0.0, z0 + iz * cell)
			n += 1
			if data.get_control_base_id(p) != Terrain3DUtil.get_base(want) or data.get_control_overlay_id(p) != Terrain3DUtil.get_overlay(want) or absi(roundi(data.get_control_blend(p) * 255.0) - Terrain3DUtil.get_blend(want)) > 1:
				bad += 1
	print("check: control at %d samples, %d differ" % [n, bad])

	_check_old_ground()

	var total := 0
	var files := 0
	for d: String in [DIR, TEX_DIR]:
		for f in DirAccess.get_files_at(d):
			total += FileAccess.get_file_as_bytes(d + f).size()
			files += 1
	print("check: %d files under %s, %.1f MB" % [files, DIR, total / 1048576.0])
	print("check: display server %s, done in %.1f s" % [DisplayServer.get_name(), (Time.get_ticks_msec() - t0) / 1000.0])
	return worst < 1e-4 and nan == 0 and bad == 0


func _report(what: String, errs: PackedFloat32Array) -> void:
	var s := errs.duplicate()
	s.sort()
	var mean := 0.0
	for e in s:
		mean += e
	mean /= s.size()
	print("check: %s vs old triangles (%d): mean %.4f m, p99 %.4f m, max %.4f m" % [what, s.size(), mean, s[int(s.size() * 0.99)], s[s.size() - 1]])


func _check_old_ground() -> void:
	# The stills compare against terrain.scn, so make sure its ground is the
	# same grid the dump holds (it is baked separately, maybe from older code).
	var old: Node = (load(OLD_TERRAIN) as PackedScene).instantiate()
	var ground := old.get_node_or_null("Ground")
	if ground == null:
		print("check: terrain.scn has no Ground node")
		old.free()
		return
	var worst := 0.0
	var n := 0
	for mi: MeshInstance3D in ground.find_children("*", "MeshInstance3D", true, false):
		var verts: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var xf := mi.global_transform if mi.is_inside_tree() else mi.transform
		for v in verts:
			var w := xf * v
			var ix := roundi((w.x - x0) / cell)
			var iz := roundi((w.z - z0) / cell)
			worst = maxf(worst, absf(w.y - _h(ix, iz)))
			n += 1
	print("check: terrain.scn ground, %d vertices vs dump: max |error| %.6f m" % [n, worst])
	old.free()


# ------------------------------------------------------------------ stills

func _stills(out_dir: String) -> bool:
	if DisplayServer.get_name() == "headless":
		push_error("stills need a window (Forward+)")
		return false
	var out := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(480, 270)
	var sv := SubViewport.new()
	sv.size = SIZE
	sv.own_world_3d = true
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.use_taa = ProjectSettings.get_setting("rendering/anti_aliasing/quality/use_taa", false)
	sv.msaa_3d = ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)
	sv.screen_space_aa = ProjectSettings.get_setting("rendering/anti_aliasing/quality/screen_space_aa", 0)
	root.add_child(sv)
	var we := WorldEnvironment.new()
	we.environment = load(ENV)
	sv.add_child(we)
	# The quarry scene's sun, as tools/quarry/grass_bench.gd sets it.
	var sun := DirectionalLight3D.new()
	sun.transform = Transform3D(Basis(Vector3(0.469472, 0, 0.882948), Vector3(0.543597, 0.788011, -0.289036), Vector3(-0.695772, 0.615662, 0.369949)), Vector3(0, 10, 0))
	sun.light_color = Color(1, 0.93, 0.8)
	sun.light_energy = 2.3
	sun.light_volumetric_fog_energy = 1.4
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.92
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 75.0
	sv.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 75.0
	cam.far = 400.0
	sv.add_child(cam)
	cam.current = true

	# Old: the baked ground alone (grass, plants, rocks, props hidden).
	var old: Node3D = (load(OLD_TERRAIN) as PackedScene).instantiate()
	sv.add_child(old)
	for c in old.get_children():
		if c is Node3D and c.name != "Ground":
			c.visible = false
	var t: Terrain3D = (load(SCENE) as PackedScene).instantiate()
	sv.add_child(t)
	t.set_camera(cam)

	var ix := roundi((SPOT.x - x0) / cell)
	var iz := roundi((SPOT.y - z0) / cell)
	var focus := Vector3(SPOT.x, _h(ix, iz) + 1.0, SPOT.y)
	for shot in SHOTS:
		var pitch := deg_to_rad(shot[2])
		cam.position = focus + Vector3(0.0, sin(pitch), cos(pitch)) * float(shot[1])
		cam.look_at(focus, Vector3.UP)
		for which in ["old", "new"]:
			old.visible = which == "old"
			t.visible = which == "new"
			for i in 90:
				await process_frame
			var path := out.path_join("%s_%s.png" % [which, shot[0]])
			sv.get_texture().get_image().save_png(path)
			print("stills: %s" % path)
	print("stills: spot %s, ground %.2f, %s" % [SPOT, focus.y - 1.0, RenderingServer.get_video_adapter_name()])
	return true
