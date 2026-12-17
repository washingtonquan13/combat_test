class_name SorcererBeamMaterials
extends RefCounted
## PoE2 Twilight Order Sorcerer holy fire beam: one ShaderMaterial per PoE render .mat.
## Node maths live in shaders/*.gdshader (PoE: / INFERRED: / NOT IN SOURCE: tags there);
## this file only binds textures, curves and the per-pass contract uniforms.
## Textures are our own procedural stand-ins (bake_textures.py), never PoE pixels.
## Cross-script use: preload this file (headless runs do not resolve new class_names).

const PoeRef := preload("res://tools/holy_lab/poe_ref.gd")
const SHADER_DIR := "res://tools/holy_lab/sorcerer_beam/shaders/"
const TEX_DIR := "res://tools/holy_lab/sorcerer_beam/textures/"

# Spline key types (poe_lib/poe_nodes.gdshaderinc poe_curve8).
const L := 0  # Linear
const F := 1  # Flat
const S := 2  # Smooth
const C := 3  # Custom; INFERRED: the dump gives no slope for /Cust keys, so slope 0.

const PI_ := 3.1415927

static var _tex_cache := {}


## Every material name sorcerer_beam.gd asks for.
static func list() -> PackedStringArray:
	return PackedStringArray([
		"ribbons_charge_render", "art_sparks_render", "main_beam_render", "distortion_render",
		"art_glow_render", "art_descry_circle_render", "imp_sparks_render",
		"sphere_distortion_render", "pinch_cone_render", "flames_render",
		"ball_explosion_render", "pinch_air_render",
		"holy_ribbons_r", "holy_ribbons_r1", "holy_ribbons_r2", "holy_ribbons_r3",
		"ribbons_render", "glow_render", "sparks_render", "dark_glow_render",
		"descry_circle_render", "beamhit_r2", "shimmerwave_render", "hit_sphere_render",
		"shockwave_render", "impact_waves_render", "impact_glow_render",
		"holy_trail", "staffheat",
	])


static func make(name: String) -> Material:
	match name:
		# ---------------------------------------------------------- sprites
		"glow_render", "art_glow_render":   # PoE: art and metadata glow_render are shader-identical
			return _mat("glow", {"bb_mode": 1, "tex_base": "glow_flare_01"}, name)
		"dark_glow_render":
			return _mat("dark_glow", {"bb_mode": 1, "tex_base": "gradient_radial_01"}, name)
		"sparks_render", "art_sparks_render":   # PoE: identical shader; scalexyz_velocity is emitter-side
			return _mat("sparks", {"bb_mode": 2, "tex_base": "gradient_radial_08"}, name)
		"impact_glow_render":
			return _mat("impact_glow", {"bb_mode": 1, "tex_base": "glow_flare_01"}, name)
		"impact_waves_render":
			return _mat("impact_waves", {"bb_mode": 1, "tex_base": "gradient_radial_inverted_border",
				"tex_grit": "noise_cell_01"}, name)
		"flames_render":
			return _mat("flames", {"bb_mode": 1, "tex_base": "fire_flameFB_05",
				"tex_muddle": "turbulent_flow", "tex_grit": "noise_caustic_010"}, name)
		"imp_sparks_render":
			return _mat("imp_sparks", {"bb_mode": 2, "tex_base": "glow_caustic_1_1"}, name)
		"distortion_render":
			return _mat("distortion", {"bb_mode": 1, "tex_base": "poison_shimmer"}, name, "shim")
		"shockwave_render":
			return _mat("shockwave", {"bb_mode": 1, "tex_base": "ring_3_7",
				"tex_muddle1": "zoom_distort_2", "tex_muddle2": "caustics", "tex_grit": "Noise_028",
				"c_mask": _c([[0, 1], [0.4043, 1], [0.878, 0], [1, 0]])}, name)
		"beamhit_r2":
			return _mat("beamhit_r2", {"bb_mode": 1, "tex_mask": "smoke_puff_02",
				"c_remap": _c([[0, 0], [1, 1]]),
				"c_anim": _c([[0, 1], [1, 0]]),
				"c_ashape": _c([[0, 1], [0.3842, 1], [0.7718, 0], [1, 0]]),
				"c_c2c_a": _c([[0, 0], [1, 1]]),
				"c_alife": _c([[0, 1], [0.3462, 1], [1, 0]]),
				"c_c2c_rgb": _c([[0, 0], [1, 1]]),
				"c_lr": _c([[0, 0], [1, 1]]), "c_lg": _c([[0, 0], [1, 0.6265]]),
				"c_lb": _c([[0, 0], [1, 0.1525]]), "c_la": _c([[0, 0], [1, 1]])}, name)
		# ---------------------------------------------------------- meshes
		"descry_circle_render", "art_descry_circle_render":   # PoE: identical shader
			return _mat("descry_circle", {"bb_mode": 0, "tex_base": "descry_circle",
				"tex_grit": "noise_caustic_01"}, name)
		"main_beam_render":
			return _mat("main_beam", {"bb_mode": 0, "p_scale": Vector3(0.4, 2.08, 0.4),
				"tex_base": "noise_cell_painted_01", "tex_muddle": "supercaustics",
				"tex_mask": "gradient_fill_03", "tex_grit": "noise_caustic_011",
				"c_fres": _c([[0, 0, S], [1, 1, S]]),
				"c_c2c": _c([[0, 0], [0.1779, 0.2745], [0.3523, 1], [1, 1]]),
				"c_lr": _c([[0, 0], [1, 0.7288]]), "c_lg": _c([[0, 0], [1, 0.3111]]),
				"c_lb": _c([[0, 0], [1, 0.08029]]),
				"c_la": _c([[0, 0], [0.8724, 0.3137, S], [1, 1]])}, name)
		"hit_sphere_render":
			return _mat("hit_sphere", {"bb_mode": 4, "tex_base": "noise_cell_2",
				"tex_grit": "noise_grain_03"}, name)
		"sphere_distortion_render":
			return _mat("sphere_distortion", {"bb_mode": 0,
				"c_blur": _c([[0, 0], [0.1309, 0.6402, S], [1, 1]])}, name, "shim")
		"shimmerwave_render":
			return _mat("shimmerwave", {"bb_mode": 4, "tex_base": "tile_wind_01"}, name, "shim")
		"pinch_air_render":
			return _mat("pinch_air", {"bb_mode": 0, "p_scale": Vector3(0.98, 2.5774, 0.98),
				"tex_base": "noise_caustic_013",
				"c_mask": _c([[0, 0, F], [0.6191, 0.5098, C], [0.9547, 1, F], [1, 0]]),
				"c_em": _c([[0, 0], [1, 1, F]])}, name)
		"pinch_cone_render":
			return _mat("pinch_cone", {"bb_mode": 0, "p_scale": Vector3(0.56, 2.352, 0.56),
				"tex_base": "Noise_075", "tex_grit": "noise_wave_2_5",
				"c_mask": _c([[0, 0, F], [0.6191, 0.5098, C], [0.9547, 1, F], [1, 0]])}, name)
		"ball_explosion_render":
			return _mat("ball_explosion", {"bb_mode": 0, "tex_base": "noise_smoke_01",
				"tex_muddle": "muddle_double", "c_alpha": _c([[0, 1], [1, 0]])}, name)
		"ribbons_render":
			return _mat("ribbons", {"bb_mode": 0, "tex_base": "gradient_radial_02",
				"tex_muddle": "supercaustics"}, name)
		"ribbons_charge_render":
			return _mat("ribbons_charge", {"bb_mode": 0, "tex_base": "gradient_radial_02",
				"tex_muddle": "supercaustics", "tex_mask": "noise_caustic_014"}, name)
		# ---------------------------------------------------------- trail / staff
		"holy_trail":
			return _mat("holy_trail", {"tex_base": "noise_caustic_01", "tex_muddle": "supercaustics"}, name)
		"staffheat":
			# INFERRED: PoE FadeByTime start = when the effect is applied (material creation here).
			return _mat("staffheat", {"start_time": Time.get_ticks_msec() * 0.001}, name)
		# ---------------------------------------------------------- beam ribbon passes (group 32)
		"holy_ribbons_r":
			return _mat("holy_ribbons_r", {"bb_mode": 3, "tex_mask": "Noise_076", "tex_cm": "Noise_077",
				"c_cm": _c([[0, 0, S], [0.5386, 0.7353, S], [0.8423, 1], [1, 0]]),
				"c_shape": _c([[0, 1], [0.4633, 1, F], [1, 1]]),
				"c_sol": _c([[0, 1], [1, 1, S]]),
				"c_m1": _c([[0, 0], [0.4765, 0], [0.4933, 1], [0.5067, 0], [1, 0]]),
				"c_m0": _c([[0, 1], [0.5269, 0.7778, F], [1, 1]]),
				"c_c2c": _c([[0, 0], [0.3101, 0.1718, S], [0.6185, 0.9092, S], [1, 1]]),
				"c_m2": _c([[0, 1], [0.8691, 0.09804], [1, 1, C]]),
				"c_lr": _c([[0, 0.2458], [1, 1]]), "c_lg": _c([[0, 0.08747], [1, 0.5047]]),
				"c_lb": _c([[0, 0], [1, 0.165]]), "c_la": _c([[0, 0.2941], [1, 1]]),
				"c_alife": _c([[0, 0], [0.09842, 1, S], [1, 0]]),
				"c_remap": _c([[0, 0.1475], [0.4495, 0.7391, S], [1, 1]])}, name)
		"holy_ribbons_r1":
			return _mat("holy_ribbons_r1", {"bb_mode": 3, "tex_mask": "noise_caustic_06", "tex_cm": "Noise_077",
				"c_shape": _c([[0, 1], [0.4633, 1, S], [1, 1]]),
				"c_sol": _c([[0, 1, S], [0.4499, 1, S], [1, 1, F]]),
				"c_cm": _c([[0, 0, S], [0.5419, 0.7843, S], [0.8423, 1], [1, 0]]),
				"c_remap": _c([[0, 0.06944], [0.2512, 0.08796, S], [0.7562, 1.069, F], [1, 1.069]]),
				"c_m1": _c([[0, 0], [0.3893, 0], [0.4748, 0.9902], [0.5906, 0], [1, 0]]),
				"c_m0": _c([[0, 0], [0.2, 1, F], [0.8, 1, F], [1, 0]]),
				"c_c2c": _c([[0, 0], [1, 1]]),
				"c_anim": _c([[0, 1], [0.4829, 0.7451, S], [1, 0]]),
				"c_ashape": _c([[0, 0], [0.2725, 0.2366, S], [1, 1, S]]),
				"c_m2": _c([[0, 1], [0.7349, 0.5686], [1, 0.8431]]),
				"c_lr": _c([[0, 0], [1, 0.9237]]), "c_lg": _c([[0, 0], [1, 0.4408]]),
				"c_lb": _c([[0, 0], [1, 0.1096]]), "c_la": _c([[0, 0], [0.4106, 0.8039, S], [1, 1]]),
				"c_alife": _c([[0, 1, S], [1, 0]])}, name)
		"holy_ribbons_r2":
			return _mat("holy_ribbons_r2", {"bb_mode": 3,
				"c_shape": _c([[0, 0], [0.4144, 0.8431, S], [1, 0.7843]]),
				"c_sol": _c([[0, 1, S], [1, 1, S]]),
				"c_anim": _c([[0, 1], [1, 0]]),
				"c_ashape": _c([[0, 0, S], [0.9163, 0.9992, S], [1, 0]]),
				"c_m1": _c([[0, 0], [0.5, 1], [1, 0]]),
				"c_m0": _c([[0, 0], [0.2, 1, F], [0.8, 1, F], [1, 0]])}, name, "shim")
		"holy_ribbons_r3":
			return _mat("holy_ribbons_r3", {"bb_mode": 3, "tex_mask": "Noise_025", "tex_cm": "Noise_077",
				"c_shape": _c([[0, 1], [0.4748, 1, S], [1, 1]]),
				"c_sol": _c([[0, 1, S], [1, 1, S]]),
				"c_cm": _c([[0, 0], [0.4778, 1], [0.8423, 1], [1, 0]]),
				"c_remap": _c([[0, 0], [0.1495, 0, F], [0.543, 1, F], [1, 1]]),
				"c_m1": _c([[0, 0], [0.5, 1], [1, 0]]),
				"c_m0": _c([[0, 0], [0.2, 1, F], [0.8, 1, F], [1, 0]]),
				"c_anim": _c([[0, 1], [0.609, 0.3582, S], [1, 0]]),
				"c_ashape": _c([[0, 0, S], [0.3178, 0.7634, S], [0.9163, 0.9992, S], [1, 0]]),
				"c_c2c": _c([[0, 0], [1, 1]]),
				"c_anim2": _c([[0, 1], [0.4829, 0.7451, S], [1, 0]]),
				"c_ashape2": _c([[0, 0], [0.7347, 0.2157, S], [1, 1, S]]),
				"c_lr": _c([[0, 0], [1, 1]]), "c_lg": _c([[0, 0], [1, 0.5047]]),
				"c_lb": _c([[0, 0], [1, 0.165]]), "c_la": _c([[0, 0], [1, 1]]),
				"c_alife": _c([[0, 1, S], [1, 0]])}, name)
	push_error("SorcererBeamMaterials: unknown material " + name)
	return null


# ------------------------------------------------------------------ helpers
## PoE spline keys [t, v, type, ldt, rdt] -> 10 vec4 (poe_curve8 layout).
static func _c(keys: Array) -> PackedVector4Array:
	assert(keys.size() >= 1 and keys.size() <= 8)
	var t := []; var v := []; var ty := []; var ld := []; var rd := []
	for i in 8:
		if i < keys.size():
			var k: Array = keys[i]
			t.append(float(k[0])); v.append(float(k[1]))
			ty.append(float(k[2]) if k.size() > 2 else 0.0)
			ld.append(float(k[3]) if k.size() > 3 else 0.0)
			rd.append(float(k[4]) if k.size() > 4 else (float(k[3]) if k.size() > 3 else 0.0))
		else:
			t.append(1.0); v.append(float(keys[-1][1])); ty.append(-1.0); ld.append(0.0); rd.append(0.0)
	var out := PackedVector4Array()
	for arr: Array in [t, v, ty, ld, rd]:
		out.append(Vector4(arr[0], arr[1], arr[2], arr[3]))
		out.append(Vector4(arr[4], arr[5], arr[6], arr[7]))
	return out


static func _tex(name_: String) -> Texture2D:
	if _tex_cache.has(name_):
		return _tex_cache[name_]
	var path := TEX_DIR + name_ + ".png"
	var tex: Texture2D = PoeRef.load_tex(name_)   # --poe-ref: PoE2 file at runtime
	if tex != null:
		pass
	elif ResourceLoader.exists(path):
		tex = load(path)
	else:
		# Not yet imported: load the raw PNG and build mips (shaders sample with mipmaps).
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	if tex == null:
		push_warning("SorcererBeamMaterials: missing texture " + path)
	_tex_cache[name_] = tex
	return tex


static func _mat(shader_name: String, params: Dictionary, res_name: String, post_layer := "") -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER_DIR + shader_name + ".gdshader")
	for k: String in params:
		var val = params[k]
		if val is String:
			val = _tex(val)
		m.set_shader_parameter(k, val)
	if post_layer != "":
		# NOT IN SOURCE: PoE writes these into its distortion buffer; the lab has no
		# distortion post pass, so they draw additively as (x+, y+, 0) / (x-, y-) offsets.
		m.set_meta("post_layer", post_layer)
	m.resource_name = res_name
	return m
