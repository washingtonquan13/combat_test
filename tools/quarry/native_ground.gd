extends SceneTree

# The quarry ground on Terrain3D's own shader: packs the texture slots in the
# layout that shader reads, and writes its Terrain3DAssets and material.
#
#   godot --path . --headless -s tools/quarry/native_ground.gd -- --pack [slot name ...]
#   godot --path . -s tools/quarry/native_ground.gd -- --assets   (needs a window)
#
# --pack writes, in terrain3d/textures_native/:
#   <slot>_albedo_height.res  albedo RGB, height in A (DXT5, mipmapped)
#   <slot>_normal_rough.res   OpenGL normal RGB shortened by the AO, roughness
#                             in A (BC7), as Terrain3DUtil.pack_image bakes it
# Heights are stretched to 0..1 on their 0.5 and 99.5 percentiles: the height
# blend compares them across slots, and displacement pushes by them.
#
# --assets writes quarry_t3d_assets_native.tres and
# quarry_t3d_material_native.tres from SLOTS and MATERIAL below. Both are
# generated: change a number here and run it again.

const DIR := "res://world/goblin_quarry/terrain3d/"
const OUT := DIR + "textures_native/"
const ASSETS := DIR + "quarry_t3d_assets_native.tres"
const MATERIAL_PATH := DIR + "quarry_t3d_material_native.tres"
const TEX := "res://assets/level/quarry/textures/"
const CC0 := TEX + "cc0/"
const SIZE := 2048

# tile: metres one repeat covers. files: the slot whose textures this one
# shares. The order is the texture id the control map names (repaint_native.gd).
# disp: how far the texture's height pushes the drawn ground: up or down by
# disp * tile * 4 cm. Kept near 5 cm where units walk, more on cliffs. Only
# the drawing moves; collision and navigation don't.
# tint: what the texture's linear colour is multiplied by, texture mean to wanted mean.
const SLOTS := [
	{"name": "cliff_rock", "src": TEX + "rock_face_03", "tile": 5.0, "depth": 1.3, "ao": 0.8, "detile": 0.0, "disp": 1.0, "tint": Color(1.30, 1.76, 2.41)},
	{"name": "pale_rock", "files": "cliff_rock", "tile": 4.0, "rough": 0.1, "depth": 1.0, "detile": 0.1, "disp": 0.6, "tint": Color(1.82, 2.52, 3.49)},
	{"name": "dark_rock", "files": "cliff_rock", "tile": 3.5, "depth": 1.4, "detile": 0.1, "rough": 0.15, "disp": 1.0, "tint": Color(0.65, 0.91, 1.33)},
	{"name": "cut_stone", "files": "cliff_rock", "tile": 3.0, "depth": 1.2, "detile": 0.1, "disp": 0.5, "tint": Color(1.56, 2.14, 3.01)},
	{"name": "packed_earth", "src": TEX + "dirt_floor", "tile": 3.0, "depth": 0.9, "detile": 0.15, "disp": 0.3, "tint": Color(0.57, 0.82, 1.22)},
	{"name": "cracked_clay", "src": CC0 + "mud_cracked_dry_riverbed_002", "tile": 1.6, "depth": 1.2, "detile": 0.15, "disp": 0.7, "tint": Color(1.20, 1.39, 1.58)},
	{"name": "gravel", "src": CC0 + "rock_ground_02", "tile": 2.5, "depth": 1.2, "ao": 0.8, "detile": 0.2, "disp": 0.5, "tint": Color(1.58, 1.52, 1.58)},
	{"name": "loose_stones", "src": CC0 + "rocky_trail", "tile": 3.0, "depth": 1.3, "ao": 0.8, "detile": 0.2, "disp": 0.45, "tint": Color(1.01, 1.20, 1.48)},
	{"name": "scree", "src": CC0 + "rocks_ground_01", "tile": 3.5, "depth": 1.3, "ao": 0.9, "detile": 0.2, "disp": 0.5, "tint": Color(1.10, 1.12, 1.15)},
	{"name": "forest_soil", "src": CC0 + "forest_ground_04", "tile": 3.0, "detile": 0.2, "disp": 0.4, "tint": Color(1.18, 1.36, 1.62)},
	{"name": "dry_ground", "src": CC0 + "Ground054", "tile": 2.2, "depth": 0.45, "detile": 0.2, "disp": 0.35, "tint": Color(0.70, 0.78, 0.98)},
	{"name": "turf", "src": CC0 + "Grass004", "tile": 2.5, "detile": 0.2, "disp": 0.4, "tint": Color(0.90, 0.86, 1.41)},
	{"name": "moss", "src": CC0 + "forest_leaves_02", "tile": 3.0, "detile": 0.2, "disp": 0.4, "tint": Color(0.26, 0.56, 0.59)},
	{"name": "mud", "src": CC0 + "brown_mud_03", "tile": 3.0, "detile": 0.15, "rough": 0.1, "disp": 0.3, "tint": Color(0.92, 0.92, 0.98)},
	{"name": "riverbed", "src": CC0 + "river_small_rocks", "tile": 2.5, "depth": 1.3, "ao": 0.8, "detile": 0.2, "rough": 0.25, "disp": 0.8, "tint": Color(1.03, 1.11, 1.21)},
]

# Loose pieces for Terrain3D's instancer (scatter_native.gd). The order is the
# mesh id. far: metres it's drawn to.
const LITTER_DIR := "res://world/goblin_quarry/terrain3d/litter/"
const LITTER := [
	{"name": "chip", "mesh": "rock_09_0", "far": 45.0, "dim": 0.55, "shadow": false},
	{"name": "stone", "mesh": "rock_07_0", "far": 80.0, "dim": 0.62},
	{"name": "slab_a", "mesh": "rock_moss_set_02_1", "far": 120.0, "dim": 0.8},
	{"name": "slab_b", "mesh": "rock_moss_set_02_2", "far": 120.0, "dim": 0.8},
	{"name": "slab_c", "mesh": "rock_moss_set_02_3", "far": 120.0, "dim": 0.8},
	{"name": "lump_a", "mesh": "rock_moss_set_01_4", "far": 120.0, "dim": 0.8},
	{"name": "lump_b", "mesh": "rock_moss_set_01_2", "far": 120.0, "dim": 0.8},
	{"name": "twig", "mesh": "dry_branches_medium_01_1", "far": 45.0},
	{"name": "bark", "mesh": "bark_debris_01_0", "far": 30.0, "shadow": false},
]

# Terrain3DMaterial properties, then the native shader's own parameters.
const MATERIAL := {
	"auto_shader_enabled": true,
	"dual_scaling_enabled": true,
	"macro_variation_enabled": true,
	"projection_enabled": true,
}
const PARAMS := {
	"blend_sharpness": 0.28,
	"auto_base_texture": 0,
	"auto_overlay_texture": 9,
	"auto_slope": 1.6,
	"auto_height_reduction": 0.0,
	"dual_scale_texture": 0,
	"dual_scale_reduction": 0.35,
	"tri_scale_reduction": 0.3,
	"dual_scale_near": 15.0,
	"dual_scale_far": 45.0,
	"macro_variation1": Color(1.0, 0.97, 0.92),
	"macro_variation2": Color(0.86, 0.84, 0.8),
	"macro_variation_slope": 0.333,
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ok := false
	if args.size() > 0 and args[0] == "--pack":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
		ok = true
		for s: Dictionary in SLOTS:
			if s.has("src") and (args.size() == 1 or args.slice(1).has(s.name)):
				ok = _pack(s.name, s.src) and ok
	elif args.size() > 0 and args[0] == "--assets":
		ok = await _write_assets()
	else:
		push_error("usage: -- --pack [slot ...] | --assets")
	quit(0 if ok else 1)


# A set is either <id>/<id>_{albedo,normal_gl,ao,rough,height}.jpg or the older
# <id>_{diff,nor_gl}_2k.jpg with AO, roughness, metal and height in one PNG.
func _pack(slot: String, src: String) -> bool:
	var old := FileAccess.file_exists(src + "_armh_2k.png")
	var base := src + "/" + src.get_file()
	var alb := _bytes(src + "_diff_2k.jpg" if old else base + "_albedo.jpg")
	var nor := _bytes(src + "_nor_gl_2k.jpg" if old else base + "_normal_gl.jpg")
	var arm := _bytes(src + "_armh_2k.png") if old else PackedByteArray()
	var ao := arm if old else _bytes(base + "_ao.jpg")
	var rough := arm if old else _bytes(base + "_rough.jpg")
	var hgt := arm if old else _bytes(base + "_height.jpg")
	if alb.is_empty() or nor.is_empty() or ao.is_empty() or rough.is_empty() or hgt.is_empty():
		return false
	var rc := 1 if old else 0
	var hc := 2 if old else 0
	var hist := PackedInt32Array()
	hist.resize(256)
	for p in range(hc, hgt.size(), 4):
		hist[hgt[p]] += 1
	var lo := _pct(hist, 0.005)
	var hi := _pct(hist, 0.995)
	var stretch := PackedByteArray()
	stretch.resize(256)
	# pack_image's AO: the normal's length, 1 in the open down to 0.5.
	var length := PackedFloat32Array()
	length.resize(256)
	for v in 256:
		stretch[v] = clampi(roundi((v - lo) * 255.0 / maxf(hi - lo, 1.0)), 0, 255)
		length[v] = sqrt(v / 255.0) * 0.5 + 0.5
	for p in range(0, alb.size(), 4):
		alb[p + 3] = stretch[hgt[p + hc]]
		var l := length[ao[p]]
		var m := (1.0 - l) * 127.5 + 0.5
		nor[p] = int(nor[p] * l + m)
		nor[p + 1] = int(nor[p + 1] * l + m)
		nor[p + 2] = int(nor[p + 2] * l + m)
		nor[p + 3] = rough[p + rc]
	print("pack: %s from %s, height %d..%d" % [slot, src.get_file(), lo, hi])
	return _save(alb, OUT + slot + "_albedo_height.res", true) and _save(nor, OUT + slot + "_normal_rough.res", false)


func _bytes(path: String) -> PackedByteArray:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null or img.get_size() != Vector2i(SIZE, SIZE):
		push_error("can't read %s at %d px" % [path, SIZE])
		return PackedByteArray()
	img.convert(Image.FORMAT_RGBA8)
	return img.get_data()


func _pct(hist: PackedInt32Array, q: float) -> int:
	var acc := 0
	for v in 256:
		acc += hist[v]
		if acc >= SIZE * SIZE * q:
			return v
	return 255


func _save(data: PackedByteArray, path: String, srgb: bool) -> bool:
	var img := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps(false)
	var err := img.compress(Image.COMPRESS_S3TC if srgb else Image.COMPRESS_BPTC,
		Image.COMPRESS_SOURCE_SRGB if srgb else Image.COMPRESS_SOURCE_GENERIC)
	if err == OK:
		err = ResourceSaver.save(ImageTexture.create_from_image(img), path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("can't write %s: %d" % [path, err])
	return err == OK


func _write_assets() -> bool:
	var assets := Terrain3DAssets.new()
	for i in SLOTS.size():
		var s: Dictionary = SLOTS[i]
		var base: String = OUT + s.get("files", s.name)
		var at := load(base + "_albedo_height.res") as Texture2D
		var nt := load(base + "_normal_rough.res") as Texture2D
		if at == null or nt == null:
			push_error("%s isn't packed: run --pack first" % base)
			return false
		var ta := Terrain3DTextureAsset.new()
		ta.name = s.name
		ta.id = i
		ta.albedo_color = (s.get("tint", Color.WHITE) as Color).linear_to_srgb()
		ta.albedo_texture = at
		ta.normal_texture = nt
		# The control map's default scale reads as 0.5 (build_terrain3d.gd).
		ta.uv_scale = 2.0 / float(s.tile)
		ta.normal_depth = s.get("depth", 1.0)
		ta.ao_strength = s.get("ao", 0.6)
		ta.roughness = s.get("rough", 0.0)
		ta.displacement_scale = s.get("disp", 0.0)
		ta.detiling_rotation = s.get("detile", 0.0)
		ta.detiling_shift = s.get("detile", 0.0)
		assets.set_texture_asset(i, ta)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LITTER_DIR))
	for i in LITTER.size():
		var l: Dictionary = LITTER[i]
		var mi := MeshInstance3D.new()
		mi.name = l.name
		mi.mesh = load("res://world/goblin_quarry/meshes/%s.res" % l.mesh)
		var scene := PackedScene.new()
		scene.pack(mi)
		mi.free()
		var path: String = LITTER_DIR + l.name + ".tscn"
		if ResourceSaver.save(scene, path) != OK:
			push_error("can't save %s" % path)
			return false
		var ma := Terrain3DMeshAsset.new()
		ma.name = l.name
		ma.id = i
		ma.scene_file = load(path)
		ma.cast_shadows = RenderingServer.SHADOW_CASTING_SETTING_ON if l.get("shadow", true) else RenderingServer.SHADOW_CASTING_SETTING_OFF
		ma.lod0_range = l.far
		ma.fade_margin = 4.0
		# Loose stone is dusted with the soil it lies in: darker than the cliff.
		var rock := (load("res://world/goblin_quarry/meshes/%s.res" % l.mesh) as Mesh).surface_get_material(0) as ShaderMaterial
		if rock and l.has("dim"):
			rock = rock.duplicate()
			rock.set_shader_parameter("cliff_tint", Vector3(0.65, 0.86, 1.04) * l.dim)
			var rock_path: String = LITTER_DIR + l.name + "_rock.tres"
			if ResourceSaver.save(rock, rock_path) != OK:
				push_error("can't save %s" % rock_path)
				return false
			ma.material_override = load(rock_path)
		assets.set_mesh_asset(i, ma)
	if ResourceSaver.save(assets, ASSETS) != OK:
		push_error("can't save %s" % ASSETS)
		return false
	print("assets: %d slots in %s" % [SLOTS.size(), ASSETS])
	# A Terrain3DMaterial keeps a parameter only once it is live on a terrain.
	var t := Terrain3D.new()
	t.vertex_spacing = 0.25
	var mat := Terrain3DMaterial.new()
	t.material = mat
	t.assets = assets
	root.add_child(t)
	for i in 3:
		await process_frame
	for k: String in MATERIAL:
		mat.set(k, MATERIAL[k])
	mat.update(Terrain3DMaterial.FULL_REBUILD)
	await process_frame
	mat.get_property_list()  # fills the list of parameters it accepts
	for k: String in PARAMS:
		mat.set_shader_param(k, PARAMS[k])
		if mat.get_shader_param(k) == null:
			push_error("the native shader has no %s" % k)
			return false
	if ResourceSaver.save(mat, MATERIAL_PATH) != OK:
		push_error("can't save %s" % MATERIAL_PATH)
		return false
	print("material: %s" % MATERIAL_PATH)
	return true
