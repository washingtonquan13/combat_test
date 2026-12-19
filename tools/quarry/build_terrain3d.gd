extends SceneTree

# The quarry's ground is Terrain3D data: the region files under
# world/goblin_quarry/terrain3d/ (terrain3d_*.res) hold its heights and paint,
# and Terrain3D's editor tools edit them. Nothing at game time reads the bake.
#
#   godot --path . --headless -s tools/quarry/build_terrain3d.gd -- --check
#   godot --path . -s tools/quarry/build_terrain3d.gd -- --stills <out_dir>
#   godot --path . --headless -s tools/quarry/build_terrain3d.gd -- --build <dump>
#
# --check loads quarry_terrain3d.tscn and checks the data and what is built
# from it at load (quarry_terrain3d.gd): the collider against the drawn
# surface, the quarry scene's swap to this ground, the files' sizes.
# --stills (windowed, Forward+) renders the old baked ground (terrain.scn)
# and this one from the same cameras.
#
# --build is the one-off importer that made the data, kept to redo it from
# scratch: it OVERWRITES the region files (and any editing done on them) with
# the bake's shape, from tools/quarry/bake_goblin_quarry.gd
# `-- --dump-heights <file> --dump-cell 0.25`. It writes the region files, five
# packed ground textures, the assets and material resources and
# quarry_terrain3d.tscn, then checks the data against the dump.
#
# Spacing 0.25 m (Terrain3D 1.0.2's finest): the bake's shape (_h) sampled
# finer than its own 0.4 m cell. At 0.4 m, steep rock drew a sawtooth along
# its skylines and feet (each cell's triangle pair folding across the face);
# sampled finer, the folds are smaller and closer together.
#
# Collision: see quarry_terrain3d.gd (height map tiles built from the data on
# load, Terrain3D's own collision off).
#
# The material runs quarry_t3d_ground.gdshader (a shader override: Terrain3D's
# generated shader with the old ground's colour treatment). Its inputs that the
# old ground also has are copied from the old ground's material in terrain.scn,
# so they stay the bake's. The colour map is data, not colour (see the shader):
# R grass paint, G/B wet UV (the bake's _wet), A the dirt paint blurred. The
# control map is built from the paint after the old shader's wash/fill shift.
#
# Terrain3D 1.0.2 has no height-blending switch: its shader always weighs the
# two layers at a pixel by their texture's height (alpha of the albedo).

const DIR := "res://world/goblin_quarry/terrain3d/"
const TEX_DIR := DIR + "textures/"
const SCENE := DIR + "quarry_terrain3d.tscn"
# Hands the Terrain3D node the viewport's camera; builds the collider.
const NODE_SCRIPT := DIR + "quarry_terrain3d.gd"
# The quarry, which draws and collides with this ground in place of the
# bake's (terrain.scn's Ground hidden, its GroundBody off; see _check_swap).
const QUARRY := "res://world/goblin_quarry.tscn"
const ASSETS := DIR + "quarry_t3d_assets.tres"
const MATERIAL := DIR + "quarry_t3d_material.tres"
const OLD_TERRAIN := "res://world/goblin_quarry/terrain.scn"
const ENV := "res://world/goblin_quarry/quarry_environment.tres"
const SRC := "res://assets/level/quarry/textures/"
const BED_SRC := "res://assets/level/forest/textures/"
const SHADER := DIR + "quarry_t3d_ground.gdshader"

const SPACING := 0.25
const REGION := 256
# Terrain3D's mesh_size: LOD 0 (0.25 m) reaches about 2 * MESH_SIZE * SPACING
# from the camera before it morphs to LOD 1.
const MESH_SIZE := 48

# The bake's paint order (rock, soil, grass, dirt) is the texture id order;
# id 4 is the riverbed, shown by the wet UV, never painted. Tiles per metre
# from quarry_ground.gdshaderinc. Colour is all the shader's (albedo_color
# white). No Terrain3D detiling: it turns each corner's read by that corner's
# cell, so a pixel's four corners read a layer four ways, and the shader reads
# each layer once per pixel (quarry_t3d_ground.gdshader); soil, grass and dirt
# are untiled in the shader instead, as the old ground untiles.
const LAYERS := [
	{"name": "rock", "src": SRC + "rock_face_03", "tile": 0.22},
	{"name": "soil", "src": SRC + "forest_ground_04", "tile": 0.30},
	{"name": "grass", "src": SRC + "grass_path_2", "tile": 0.33},
	{"name": "dirt", "src": SRC + "dirt_floor", "tile": 0.36},
	{"name": "bed", "src": BED_SRC + "river_small_rocks", "tile": 0.45},
]
# The old shader's NORMAL_MAP_DEPTH.
const NORMAL_DEPTH := 1.1
# The old ground's inputs the new shader shares, copied from its material
# (old name -> new name).
const SHARED_PARAMS := {
	"terrain_relief": "terrain_relief", "terrain_masks": "terrain_masks", "relief_rect": "relief_rect",
	"relief_amount": "relief_amount", "occlusion_amount": "occlusion_amount", "shape_paint": "shape_paint",
	"soil_albedo": "ground_soil", "grass_albedo": "ground_grass",
	"rock_tile": "rock_tile", "bed_tile": "bed_tile", "grass_tile": "grass_tile", "dirt_tile": "dirt_tile",
	"grass_far_start": "grass_far_start", "grass_far_end": "grass_far_end",
	"field_cover": "field_cover", "field_shade": "field_shade",
	"dry_tip": "dry_tip", "fresh": "fresh", "lush": "lush", "sunny": "sunny",
	"floor_cover": "floor_cover", "floor_shade": "floor_shade", "variation": "variation",
}
# Terrain3D's own height blend, sharpened to near the old ground's (0.18
# blend depth on half-height textures): a soft blend lets washed dirt haze
# through grass and rock.
const T3D_PARAMS := {"blend_sharpness": 0.8}
# How far the path's "core" (colour map A) reaches in: the dirt paint box
# blurred twice by this many metres each side.
const CORE_BLUR_M := 1.2

# Stills: a spot where soil, grass and dirt paint all meet, seen as the quarry
# camera sees it: looking toward -Z, focus 1 m over the ground, pitch from
# crpg_camera.gd (65 at 25 m, 35.25 at 8 m). Then a steep rock face (m4's
# camera) and the cliff top behind it, close.
const SPOT := Vector2(65.6, 22.4)
const SHOTS := [["25", 25.0, 65.0], ["8", 8.0, 35.25]]
const ROCK_CAM := Vector3(76.21589, 6.777644, 22.40775)
const ROCK_AT := Vector3(81.6, 3.777644, 32.0)
const SIZE := Vector2i(1920, 1080)
const BENCH_WARM := 3.0
const BENCH_TIME := 4.0

var nx := 0
var nz := 0
var x0 := 0.0
var z0 := 0.0
var cell := 0.0
var heights := PackedFloat32Array()
var paint := PackedFloat32Array()
var wet := PackedFloat32Array()
# The paint after the old shader's wash/fill shift: what the control map holds.
var cpaint := PackedFloat32Array()
var old_params := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ok := false
	match args[0] if args.size() > 0 else "":
		"--build":
			ok = args.size() > 1 and _read_dump(args[1]) and _read_old_ground() and await _build()
		"--check":
			ok = await _check()
		"--stills":
			ok = await _stills(args[1] if args.size() > 1 else "res://reports/terrain3d/stills")
		_:
			push_error("usage: -- --check | --stills [out_dir] | --build <dump>")
	quit(0 if ok else 1)


# ------------------------------------------------------------------ import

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
	wet = f.get_buffer(nx * nz * 8).to_float32_array()
	if heights.size() != nx * nz or paint.size() != nx * nz * 4 or wet.size() != nx * nz * 2:
		push_error("dump is short (an old one, without the wet UV?)")
		return false
	# Every sample must land on a Terrain3D vertex.
	if not is_equal_approx(cell, SPACING) or absf(x0 / SPACING - roundf(x0 / SPACING)) > 1e-4 or absf(z0 / SPACING - roundf(z0 / SPACING)) > 1e-4:
		push_error("grid (%f, %f, %f) is not on the %.2f m vertex grid: dump with --dump-cell %.2f" % [x0, z0, cell, SPACING, SPACING])
		return false
	print("dump: %d x %d from (%.1f, %.1f), cell %.2f" % [nx, nz, x0, z0, cell])
	return true


func _h(ix: int, iz: int) -> float:
	return heights[clampi(ix, 0, nx - 1) + clampi(iz, 0, nz - 1) * nx]


func _read_old_ground() -> bool:
	# The old ground's material (the shared inputs) and the wash/fill shift
	# its shader puts on the paint, from the masks at each sample (bilinear
	# on texel centres, as the GPU reads it).
	var old: Node = (load(OLD_TERRAIN) as PackedScene).instantiate()
	var ground := old.get_node_or_null("Ground")
	var tiles: Array = ground.find_children("*", "MeshInstance3D", true, false) if ground else []
	if tiles.is_empty():
		push_error("terrain.scn has no Ground tiles")
		old.free()
		return false
	var mat := (tiles[0] as MeshInstance3D).material_override as ShaderMaterial
	for k: String in SHARED_PARAMS:
		var v: Variant = mat.get_shader_parameter(k)
		if v != null:
			old_params[SHARED_PARAMS[k]] = v
	old.free()
	var masks_tex: Texture2D = old_params.get("terrain_masks")
	var rect: Vector4 = old_params.get("relief_rect", Vector4(0, 0, 1, 1))
	var shape_paint: float = old_params.get("shape_paint", 0.0)
	var masks := Image.load_from_file(ProjectSettings.globalize_path(masks_tex.resource_path))
	masks.convert(Image.FORMAT_RGBF)
	var mw := masks.get_width()
	var mh := masks.get_height()
	cpaint = paint.duplicate()
	for iz in nz:
		for ix in nx:
			var i := ix + iz * nx
			var u := ((x0 + ix * cell) - rect.x) * rect.z * mw - 0.5
			var v := ((z0 + iz * cell) - rect.y) * rect.w * mh - 0.5
			var px := clampi(floori(u), 0, mw - 2)
			var py := clampi(floori(v), 0, mh - 2)
			var fx := clampf(u - px, 0.0, 1.0)
			var fy := clampf(v - py, 0.0, 1.0)
			var s := masks.get_pixel(px, py).lerp(masks.get_pixel(px + 1, py), fx).lerp(
				masks.get_pixel(px, py + 1).lerp(masks.get_pixel(px + 1, py + 1), fx), fy)
			var hollow := (s.g - 0.5) * 2.0
			var wash := clampf(maxf(-hollow, 0.0) * 0.5 + s.r, 0.0, 1.0) * shape_paint
			var fill := maxf(hollow, 0.0) * shape_paint
			var g := paint[i * 4 + 2]
			cpaint[i * 4 + 3] += wash * 0.45 * (1.0 - g)
			cpaint[i * 4 + 1] += fill * 0.45 * (1.0 - g)
	print("old ground: %d params, masks %d x %d" % [old_params.size(), mw, mh])
	return true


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
	mat.auto_shader_enabled = false
	mat.dual_scaling_enabled = false

	var t := Terrain3D.new()
	t.vertex_spacing = SPACING
	if t.region_size != REGION:
		t.change_region_size(REGION)
	t.material = mat
	t.assets = load(ASSETS)
	var cam := Camera3D.new()
	root.add_child(cam)
	root.add_child(t)
	t.set_camera(cam)
	await process_frame
	# The override is set before it is switched on, so Terrain3D doesn't
	# generate one; the parameters after, once it knows the shader's uniforms.
	mat.shader_override = load(SHADER)
	mat.shader_override_enabled = true
	await process_frame
	var params := old_params.duplicate()
	params.merge(T3D_PARAMS)
	for k: String in params:
		mat.set_shader_param(k, params[k])
	# get_shader_param reads the rendering server, which headless doesn't
	# keep; the material's own copy (what it saves) is checked instead.
	var stored: Dictionary = mat._get_shader_parameters()
	var missing := []
	for k: String in params:
		if stored.get(k) == null:
			missing.append(k)
	if not missing.is_empty():
		push_error("material didn't take %s" % str(missing))
		return false
	if ResourceSaver.save(mat, MATERIAL) != OK:
		push_error("can't save %s" % MATERIAL)
		return false
	print("build: material %s, override %s, %d params" % [MATERIAL, SHADER, params.size()])

	var images := _region_images()
	t.data.import_images([images[0], images[1], images[3]], images[2], 0.0, 1.0)
	t.data.save_directory(DIR.trim_suffix("/"))
	print("build: %d regions at %s, spacing %.2f, region size %d" % [t.data.get_region_count(), str(t.data.get_region_locations()), t.vertex_spacing, t.region_size])
	t.queue_free()
	cam.queue_free()
	await process_frame

	# The scene: one Terrain3D node pointing at the saved data and resources,
	# and the empty GroundBody its script fills at load.
	var node := Terrain3D.new()
	node.name = "QuarryTerrain3D"
	node.vertex_spacing = SPACING
	if node.region_size != REGION:
		node.change_region_size(REGION)
	node.mesh_size = MESH_SIZE
	node.material = load(MATERIAL)
	node.assets = load(ASSETS)
	node.data_directory = DIR.trim_suffix("/")
	node.collision_mode = 0  # DISABLED: GroundBody collides instead
	node.set_script(load(NODE_SCRIPT))
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	node.add_child(body)
	body.owner = node
	var packed := PackedScene.new()
	packed.pack(node)
	var err := ResourceSaver.save(packed, SCENE)
	node.free()
	if err != OK:
		push_error("can't save %s: %d" % [SCENE, err])
		return false
	print("build: wrote in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	return await _verify_import()


func _verify_import() -> bool:
	# The saved data, loaded back, against the dump: every height exact, the
	# paint and colour at a spread of samples.
	var t: Terrain3D = (load(SCENE) as PackedScene).instantiate()
	root.add_child(t)
	await process_frame
	var data := t.data
	var worst := 0.0
	var nan := 0
	for iz in nz:
		for ix in nx:
			var v := data.get_surface_height(Vector3(x0 + ix * cell, 0.0, z0 + iz * cell))
			if is_nan(v):
				nan += 1
			else:
				worst = maxf(worst, absf(v - heights[ix + iz * nx]))
	var bad := 0
	var n := 0
	for iz in range(0, nz, 7):
		for ix in range(0, nx, 7):
			var want := _control(ix + iz * nx)
			var p := Vector3(x0 + ix * cell, 0.0, z0 + iz * cell)
			n += 1
			if data.get_control_base_id(p) != Terrain3DUtil.get_base(want) or data.get_control_overlay_id(p) != Terrain3DUtil.get_overlay(want) or absi(roundi(data.get_control_blend(p) * 255.0) - Terrain3DUtil.get_blend(want)) > 1:
				bad += 1
	# The colour map read from the region images (get_color returns alpha 1).
	var cols := _colour_data()
	var cworst := 0.0
	for iz in range(3, nz, 53):
		for ix in range(5, nx, 47):
			var i := ix + iz * nx
			var p := Vector3(x0 + ix * cell, 0.0, z0 + iz * cell)
			var reg := data.get_regionp(p)
			var lp := Vector2i(roundi(p.x / SPACING), roundi(p.z / SPACING)) - reg.location * REGION
			var got := reg.color_map.get_pixelv(lp)
			for k in 4:
				cworst = maxf(cworst, absf(got[k] * 255.0 - cols[i * 4 + k]))
	print("build: loaded back: %d heights, max |error| %.6f m, NaN %d; control at %d samples, %d differ; colour max error %.1f / 255" % [
		nx * nz, worst, nan, n, bad, cworst])
	t.queue_free()
	return worst < 1e-4 and nan == 0 and bad == 0 and cworst <= 1.0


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
	var col := PackedByteArray()
	col.resize(w * d * 4)
	var grid_col := _colour_data()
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
			for k in 4:
				col[(px + pz * w) * 4 + k] = grid_col[(ix + iz * nx) * 4 + k]
	var himg := Image.create_from_data(w, d, false, Image.FORMAT_RF, hs.to_byte_array())
	var cimg := Image.create_from_data(w, d, false, Image.FORMAT_RF, cs.to_byte_array())
	var colimg := Image.create_from_data(w, d, false, Image.FORMAT_RGBA8, col)
	print("build: images %d x %d from vertex (%d, %d)" % [w, d, rx0, rz0])
	return [himg, cimg, Vector3(rx0 * SPACING, 0.0, rz0 * SPACING), colimg]


func _colour_data() -> PackedByteArray:
	# Per grid sample, as bytes: R grass paint, G wet.x, B wet.y, A the dirt
	# paint blurred (how deep inside a path).
	var core := PackedFloat32Array()
	core.resize(nx * nz)
	for i in nx * nz:
		core[i] = paint[i * 4 + 3]
	var r := roundi(CORE_BLUR_M / cell)
	for pass_i in 2:
		core = _box(core, r)
	var out := PackedByteArray()
	out.resize(nx * nz * 4)
	for i in nx * nz:
		out[i * 4] = clampi(roundi(paint[i * 4 + 2] * 255.0), 0, 255)
		out[i * 4 + 1] = clampi(roundi(wet[i * 2] * 255.0), 0, 255)
		out[i * 4 + 2] = clampi(roundi(wet[i * 2 + 1] * 255.0), 0, 255)
		out[i * 4 + 3] = clampi(roundi(core[i] * 255.0), 0, 255)
	return out


func _box(src: PackedFloat32Array, r: int) -> PackedFloat32Array:
	# Separable box blur over the grid, edges clamped, as running sums.
	var n := 2 * r + 1
	var tmp := PackedFloat32Array()
	tmp.resize(nx * nz)
	for iz in nz:
		var row := iz * nx
		var s := 0.0
		for k in range(-r, r + 1):
			s += src[clampi(k, 0, nx - 1) + row]
		for ix in nx:
			tmp[ix + row] = s / n
			s += src[mini(ix + r + 1, nx - 1) + row] - src[maxi(ix - r, 0) + row]
	var out := PackedFloat32Array()
	out.resize(nx * nz)
	for ix in nx:
		var s := 0.0
		for k in range(-r, r + 1):
			s += tmp[ix + clampi(k, 0, nz - 1) * nx]
		for iz in nz:
			out[ix + iz * nx] = s / n
			s += tmp[ix + mini(iz + r + 1, nz - 1) * nx] - tmp[ix + maxi(iz - r, 0) * nx]
	return out


func _control(i: int) -> int:
	# Base: the heaviest layer of the paint. Overlay: the second. Blend: the
	# overlay's share of the two (0 = all base), so it never passes 0.5. The
	# exact paint, as the old ground's vertices held it: the shader blends it
	# as the old ground did, so a blurred paint would widen every edge.
	var a := _top(cpaint, i, -1)
	var b := _top(cpaint, i, a)
	var wa := cpaint[i * 4 + a]
	var wb := cpaint[i * 4 + b]
	var blend := minf(wb / (wa + wb), 0.5) if wa + wb > 0.0 else 0.0
	return Terrain3DUtil.enc_base(a) | Terrain3DUtil.enc_overlay(b) | Terrain3DUtil.enc_blend(roundi(blend * 255.0))


func _top(p: PackedFloat32Array, i: int, skip: int) -> int:
	# The heaviest of the four layers at sample i, other than skip.
	var best := -1
	for k in 4:
		if k != skip and (best < 0 or p[i * 4 + k] > p[i * 4 + best]):
			best = k
	return best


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
		if diff.get_size() != Vector2i(2048, 2048) or nor.get_size() != diff.get_size() or armh.get_size() != diff.get_size():
			push_error("%s: textures aren't all 2048" % l.name)
			return null
		# ARM-height: R ambient occlusion, G roughness, B height.
		var alb := Terrain3DUtil.pack_image(diff, armh, null, false, false, false, 2)
		_check_pack(alb, armh, 2, l.name + " albedo+height")
		var nrm := _pack_normal(nor, armh)
		var alb_path := TEX_DIR + "%s_albedo_height.res" % l.name
		var nrm_path := TEX_DIR + "%s_normal_rough.res" % l.name
		if not _save_texture(alb, alb_path, true) or not _save_texture(nrm, nrm_path, false):
			return null
		var ta := Terrain3DTextureAsset.new()
		ta.name = l.name
		ta.id = i
		ta.albedo_texture = load(alb_path)
		ta.normal_texture = load(nrm_path)
		ta.albedo_color = Color(1, 1, 1)
		ta.uv_scale = l.tile / control_scale
		ta.normal_depth = NORMAL_DEPTH
		ta.detiling_rotation = 0.0
		ta.detiling_shift = 0.0
		assets.set_texture_asset(i, ta)
	if ResourceSaver.save(assets, ASSETS) != OK:
		push_error("can't save %s" % ASSETS)
		return null
	return assets


func _pack_normal(nor: Image, armh: Image) -> Image:
	# Normal RG, ambient occlusion in B (the shader rebuilds the normal's Z),
	# roughness in A.
	var n := nor.get_data()
	var a := armh.get_data()
	for p in range(0, n.size(), 4):
		n[p + 2] = a[p]
		n[p + 3] = a[p + 1]
	return Image.create_from_data(nor.get_width(), nor.get_height(), false, Image.FORMAT_RGBA8, n)


func _src_image(file: String) -> Image:
	# The source file itself, not its import: the import is already
	# VRAM-compressed, and packing that would compress it twice.
	var img := Image.load_from_file(ProjectSettings.globalize_path(file))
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
	# With mipmaps, every layer the same size and format (Terrain3D's arrays).
	# Saved as .res so nothing needs importing. Albedo + height: DXT5. Normal +
	# AO + roughness: BC7, because DXT5 fits R, G and B to one line per block,
	# and the AO in B (dark in every crevice) bends the normal's RG there.
	# No renormalising: the normal texture's B is ambient occlusion.
	img.generate_mipmaps(false)
	var mode := Image.COMPRESS_S3TC if srgb else Image.COMPRESS_BPTC
	var err := img.compress(mode, Image.COMPRESS_SOURCE_SRGB if srgb else Image.COMPRESS_SOURCE_GENERIC)
	if err != OK:
		push_error("can't compress %s: %d" % [path, err])
		return false
	err = ResourceSaver.save(ImageTexture.create_from_image(img), path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("can't save %s: %d" % [path, err])
		return false
	return true


# ------------------------------------------------------------------ check
# From the Terrain3D data alone: no dump, no bake.

# Vertex heights over the collider's rect (and a ring round it), read from the
# region images: _vh(ix, iz) is vertex (ix, iz) in world vertex units.
var vgx := 0
var vgz := 0
var vgn := 0
var vgm := 0
var vgrid := PackedFloat32Array()


func _vh(ix: int, iz: int) -> float:
	return vgrid[clampi(ix - vgx, 0, vgn - 1) + clampi(iz - vgz, 0, vgm - 1) * vgn]


func _drawn_y(x: float, z: float, s: float) -> float:
	# The drawn (LOD 0) height: Terrain3D splits each cell on
	# (ix, iz)-(ix+1, iz+1).
	var fx := x / s
	var fz := z / s
	var ix := floori(fx)
	var iz := floori(fz)
	fx -= ix
	fz -= iz
	var ha := _vh(ix, iz)
	var hd := _vh(ix + 1, iz + 1)
	if fx >= fz:
		return ha + (_vh(ix + 1, iz) - ha) * fx + (hd - _vh(ix + 1, iz)) * fz
	return ha + (_vh(ix, iz + 1) - ha) * fz + (hd - _vh(ix, iz + 1)) * fx


func _anti_y(x: float, z: float, s: float) -> float:
	# The same vertices split on (ix+1, iz)-(ix, iz+1): how the nav grid
	# (build_tri_shape) triangulates a turned height map tile.
	var fx := x / s
	var fz := z / s
	var ix := floori(fx)
	var iz := floori(fz)
	fx -= ix
	fz -= iz
	var ha := _vh(ix, iz)
	var hb := _vh(ix + 1, iz)
	var hc := _vh(ix, iz + 1)
	var hd := _vh(ix + 1, iz + 1)
	if fx + fz <= 1.0:
		return ha + (hb - ha) * fx + (hc - ha) * fz
	return hd + (hc - hd) * (1.0 - fx) + (hb - hd) * (1.0 - fz)


func _check() -> bool:
	var t0 := Time.get_ticks_msec()
	var t: Terrain3D = (load(SCENE) as PackedScene).instantiate()
	var cam := Camera3D.new()
	root.add_child(cam)
	var tb := Time.get_ticks_usec()
	root.add_child(t)  # builds the collider (quarry_terrain3d.gd _enter_tree)
	var load_ms := (Time.get_ticks_usec() - tb) / 1000.0
	t.set_camera(cam)
	await process_frame
	await process_frame
	var data := t.data
	var s := t.vertex_spacing
	print("check: Terrain3D %s, %d regions %s, spacing %.2f, region size %d, mesh size %d, collision mode %d, script %s" % [
		t.get_version(), data.get_region_count(), str(data.get_region_locations()), s, t.region_size, t.mesh_size,
		t.collision_mode, t.get_script().resource_path if t.get_script() else "none"])

	# Every height in every region: no NaN (a hole), and the range.
	var nan := 0
	var lo := INF
	var hi := -INF
	for loc: Vector2i in data.get_region_locations():
		for v in data.get_region(loc).height_map.get_data().to_float32_array():
			if is_nan(v):
				nan += 1
			else:
				lo = minf(lo, v)
				hi = maxf(hi, v)
	print("check: heights %.2f .. %.2f m, %d NaN" % [lo, hi, nan])

	var rect: Rect2 = t.collision_rect
	vgx = floori(rect.position.x / s) - 2
	vgz = floori(rect.position.y / s) - 2
	vgn = ceili(rect.end.x / s) + 3 - vgx
	vgm = ceili(rect.end.y / s) + 3 - vgz
	vgrid = t._heights(vgx, vgz, maxi(vgn, vgm)).get_data().to_float32_array()
	vgn = maxi(vgn, vgm)
	vgm = vgn

	var col_ok := await _check_collision(t, load_ms)
	var swap_ok := _check_swap()

	var total := 0
	var files := 0
	for d: String in [DIR, TEX_DIR]:
		for f in DirAccess.get_files_at(d):
			total += FileAccess.get_file_as_bytes(d + f).size()
			files += 1
	var regions := 0
	for f in DirAccess.get_files_at(DIR):
		if f.begins_with("terrain3d") and f.ends_with(".res"):
			regions += FileAccess.get_file_as_bytes(DIR + f).size()
	print("check: %d files under %s, %.1f MB (region files %.1f MB)" % [files, DIR, total / 1048576.0, regions / 1048576.0])
	print("check: display server %s, done in %.1f s" % [DisplayServer.get_name(), (Time.get_ticks_msec() - t0) / 1000.0])
	return nan == 0 and col_ok and swap_ok and t.get_script() != null and t.collision_mode == 0


func _check_swap() -> bool:
	# The quarry instances this scene under LevelGeometry and switches the
	# bake's ground off by overrides on terrain.scn's nodes (which a plain bake
	# keeps, since it keeps their names): Ground hidden, GroundBody on no layer,
	# its shape disabled. Read from the packed scene, not instanced.
	var state := (load(QUARRY) as PackedScene).get_state()
	var want := {
		"LevelGeometry/Terrain/Ground": ["visible", false],
		"LevelGeometry/Terrain/GroundBody": ["collision_layer", 0],
		"LevelGeometry/Terrain/GroundBody/Collision": ["disabled", true],
	}
	var seen := {}
	var t3d := ""
	for i in state.get_node_count():
		var path := str(state.get_node_path(i)).trim_prefix("./")
		if path == "LevelGeometry/Terrain3D" and state.get_node_instance(i):
			t3d = state.get_node_instance(i).resource_path
		if want.has(path):
			for p in state.get_node_property_count(i):
				if state.get_node_property_name(i, p) == want[path][0] and state.get_node_property_value(i, p) == want[path][1]:
					seen[path] = true
	var ok := t3d == SCENE and seen.size() == want.size()
	print("check: quarry swap %s: LevelGeometry/Terrain3D -> %s, overrides %d of %d" % ["ok" if ok else "MISSING", t3d if t3d else "none", seen.size(), want.size()])
	return ok


func _check_collision(t: Terrain3D, load_ms: float) -> bool:
	# GroundBody as quarry_terrain3d.gd built it at load: layer 1, square
	# height map tiles covering the rect, every sample (through its tile's
	# transform) on the vertex the data holds there; then rays (mask 1, as
	# clicks) against the drawn surface.
	var s := t.vertex_spacing
	var body := t.get_node_or_null("GroundBody") as StaticBody3D
	if body == null or body.get_child_count() == 0:
		print("check: collider missing")
		return false
	var tiles := 0
	var samples := 0
	var worst := 0.0
	var off := 0
	var cover := Rect2()
	for c in body.get_children():
		var col := c as CollisionShape3D
		var hm := col.shape as HeightMapShape3D if col else null
		if hm == null or hm.map_width != hm.map_depth:
			print("check: %s is not a square height map" % c.name)
			return false
		tiles += 1
		var w := hm.map_width
		var md := hm.map_data
		for j in w:
			for i in w:
				var p := col.transform * Vector3(i - (w - 1) * 0.5, md[i + j * w], j - (w - 1) * 0.5)
				var fx := p.x / s
				var fz := p.z / s
				if absf(fx - roundf(fx)) > 1e-3 or absf(fz - roundf(fz)) > 1e-3:
					off += 1
					continue
				worst = maxf(worst, absf(p.y - _vh(roundi(fx), roundi(fz))))
				samples += 1
		var a := col.transform * Vector3(-(w - 1) * 0.5, 0, -(w - 1) * 0.5)
		var b := col.transform * Vector3((w - 1) * 0.5, 0, (w - 1) * 0.5)
		var r := Rect2(Vector2(minf(a.x, b.x), minf(a.z, b.z)), (Vector2(a.x, a.z) - Vector2(b.x, b.z)).abs())
		cover = r if cover.size == Vector2.ZERO else cover.merge(r)
	var tb := Time.get_ticks_usec()
	t.build_collision()
	var rebuild_ms := (Time.get_ticks_usec() - tb) / 1000.0
	print("check: collider layer %d, %d tiles, %d samples, max |sample - data| %.6f m, %d off the vertex grid, covers %s (rect %s); load %.0f ms, rebuild %.0f ms" % [
		body.collision_layer, tiles, samples, worst, off, cover, t.collision_rect, load_ms, rebuild_ms])
	for i in 3:
		await physics_frame
	var space := t.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	var drawn := PackedFloat32Array()
	var nav := PackedFloat32Array()
	var rect: Rect2 = t.collision_rect
	var miss := 0
	for i in 50000:
		var x := rng.randf_range(rect.position.x, rect.end.x)
		var z := rng.randf_range(rect.position.y, rect.end.y)
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 300.0, z), Vector3(x, -300.0, z), 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			miss += 1
			continue
		var d := _drawn_y(x, z, s)
		drawn.append(absf(hit.position.y - d))
		nav.append(absf(_anti_y(x, z, s) - d))
	print("check: collider rays %d, %d missed" % [drawn.size() + miss, miss])
	_gap("collider (Jolt) vs drawn", drawn)
	_gap("nav grid's triangles vs drawn", nav)
	drawn.sort()
	return body.collision_layer & 1 != 0 and worst < 1e-4 and off == 0 and cover.is_equal_approx(rect) \
		and miss == 0 and drawn[-1] < 0.01


func _gap(what: String, errs: PackedFloat32Array) -> void:
	var e := errs.duplicate()
	e.sort()
	print("check: %s: p99 %.4f m, max %.4f m" % [what, e[int(e.size() * 0.99)], e[e.size() - 1]])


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
	preload("res://tools/render_preview.gd").attach(sv)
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

	var focus := Vector3(SPOT.x, t.data.get_surface_height(Vector3(SPOT.x, 0.0, SPOT.y)) + 1.0, SPOT.y)
	var views := []
	for shot in SHOTS:
		var pitch := deg_to_rad(shot[2])
		views.append([shot[0], focus + Vector3(0.0, sin(pitch), cos(pitch)) * float(shot[1]), focus])
	views.append(["rock", ROCK_CAM, ROCK_AT])
	for view in views:
		cam.position = view[1]
		cam.look_at(view[2], Vector3.UP)
		for which in ["old", "new"]:
			old.visible = which == "old"
			t.visible = which == "new"
			for i in 90:
				await process_frame
			var path := out.path_join("%s_%s.png" % [which, view[0]])
			sv.get_texture().get_image().save_png(path)
			print("stills: %s" % path)

	# Frame cost at the 25 m view, each ground alone: the SubViewport's GPU
	# time as the renderer measures it, averaged after a warm-up.
	cam.position = views[0][1]
	cam.look_at(views[0][2], Vector3.UP)
	var rid := sv.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	for which in ["old", "new", "old", "new"]:
		old.visible = which == "old"
		t.visible = which == "new"
		var start := Time.get_ticks_usec()
		while Time.get_ticks_usec() - start < BENCH_WARM * 1e6:
			await process_frame
		var gpu := 0.0
		var frames := 0
		start = Time.get_ticks_usec()
		while Time.get_ticks_usec() - start < BENCH_TIME * 1e6:
			await process_frame
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
			frames += 1
		print("bench: %s ground alone, 25 m view %s: GPU %.3f ms, %d frames" % [which, SIZE, gpu / frames, frames])
	return true
