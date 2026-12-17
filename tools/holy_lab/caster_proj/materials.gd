class_name CasterProjMaterials
extends RefCounted
## Materials for the PoE2 Twilight Order caster holy projectile (holy_proj.ao).
## One ShaderMaterial per PoE .mat. Curve values are the .mat's own keys
## (PoE: types from the folded graph; 4-significant-figure decimals except
## Custom slopes, which are full precision).
## Curve key: [t, v, type, ldt, rdt]; type L linear, F flat, S smooth, C custom.
## Textures under textures/ are our own procedural bakes (bake_textures.py),
## NOT PoE pixels; each stands in for the named PoE texture's role.

const PoeRef := preload("res://tools/holy_lab/poe_ref.gd")
const SHADER_DIR := "res://tools/holy_lab/caster_proj/shaders/"
const TEX_DIR := "res://tools/holy_lab/caster_proj/textures/"

const L := 0
const F := 1
const S := 2
const C := 3

static var _tex_cache := {}


static func list() -> PackedStringArray:
	return PackedStringArray([
		"blurtrail_01_r", "light_proj_trail_01", "light_proj_trail_02_r", "projectile_main",
		"light_imp_core_01_r", "imp_shim_01_r", "light_imp_embers_01_r",
		"light_imp_sparks_01_r", "light_proj_dropbolt_01_r", "core_r", "explosion_flare_r",
	])


static func make(mat_name: String) -> Material:
	match mat_name.to_lower():
		"explosion_flare_r": return _flare()
		"imp_shim_01_r": return _shim()
		"light_imp_core_01_r": return _imp_core()
		"light_imp_embers_01_r": return _embers()
		"light_imp_sparks_01_r": return _sparks()
		"light_proj_dropbolt_01_r": return _dropbolt()
		"core_r": return _core()
		"blurtrail_01_r": return _blurtrail()
		"light_proj_trail_01": return _trail_01()
		"light_proj_trail_02_r": return _trail_02()
		"projectile_main": return _projectile_main()
	push_warning("CasterProjMaterials: no material '%s'" % mat_name)
	return null


# ------------------------------------------------------------------ helpers
## Packs up to 8 keys into the PCURVE_U vec4[10] layout (poe_lib/poe_nodes.gdshaderinc).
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
		push_warning("CasterProjMaterials: missing texture " + path)
	_tex_cache[name_] = tex
	return tex


static func _mat(shader_name: String, params: Dictionary, post_layer := "") -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER_DIR + shader_name + ".gdshader")
	for k: String in params:
		var val = params[k]
		if val is String:
			val = _tex(val)
		m.set_shader_parameter(k, val)
	if post_layer != "":
		m.set_meta("post_layer", post_layer)
	m.resource_name = shader_name
	return m


static func _lut(prefix: String, r: Array, g: Array, b: Array, a: Array, p: Dictionary) -> void:
	p[prefix + "r"] = _c(r); p[prefix + "g"] = _c(g); p[prefix + "b"] = _c(b); p[prefix + "a"] = _c(a)


# ------------------------------------------------------------------ particles
static func _flare() -> ShaderMaterial:
	return _mat("holy_flare", {
		"face_lock": 0,
		"tex_mask": "shockwave_impact_02",
		"c_remap": _c([[0, 0], [1, 1]]),
		"c_c2c": _c([[0, 0, S], [0.6704, 0.3825, S], [1, 1]]),
		"c_amul": _c([[0, 0], [0.1295, 1, S], [1, 0, S]]),
		"c_alife": _c([[0, 1], [1, 0, S]]),
	})


static func _shim() -> ShaderMaterial:
	return _mat("holy_imp_shim", {
		"face_lock": 0,
		"tex_base": "zoom_distort_2",
		"c_shape": _c([[0, 1, S], [1, 0]]),
		"c_alife": _c([[0, 1], [1, 0]]),
	}, "shim")


static func _imp_core() -> ShaderMaterial:
	var p := {
		"face_lock": 0,
		"tex_mask": "Noise_001",
		"tex_pxl": "noise_grunge_03",
		"c_ptime": _c([[0, 1], [1, 0]]),
		"c_remap": _c([[0, 0], [1, 1, S]]),
		"c_premap": _c([[0, 0.2549], [1, 1, S]]),
		"c_panim": _c([[0, 0, S], [0.4682, 0.2843, S], [1, 1]]),
		"c_fres": _c([[0, 0], [1, 1]]),
		"c_c2c": _c([[0, 0], [0.6312, 0.5041, S], [1, 1, S]]),
		"lut_mult": 5.0, "lut_limit": 100.0,
	}
	_lut("c_l",
		[[0, 0], [0.2373, 0.5133], [0.5565, 0.8867], [1, 2]],
		[[0, 0], [0.2373, 0.2749], [0.5565, 0.5604], [1, 1.977]],
		[[0, 0], [0.2373, 0.05476], [0.5565, 0.07093], [1, 1.433]],
		[[0, 0, S], [0.2373, 0.87, S], [0.5565, 1.027, S], [1, 1, S]], p)
	return _mat("holy_imp_core", p)


static func _spark_common(face: int) -> Dictionary:
	return {
		"face_lock": face,
		"tex_atlas": "powder_sparkFB_01",
		"tex_noise": "Noise_009",
		"atlas_frames": Vector2(5, 5),
		"c_aremap": _c([[0, 0, S], [1, 1]]),
		"c_nremap": _c([[0, 0.35, S], [0.325, 0.35, F], [0.55, 1.1, F], [1, 1.1, S]]),
		"amul_er": 0.75,
	}


static func _embers() -> ShaderMaterial:
	var p := _spark_common(1)
	p.merge({
		"c_alife": _c([[0, 0], [0.08709, 1, F], [1, 1, S]]),
		"c_c2c": _c([[0, 0], [0.3083, 0.8333, S], [1, 1, S]]),
		"c_amul": _c([[0, 1, S], [0.1783, 0.269, S], [1, 0, S]]),
		"lut_mult": 20.0, "lut_limit": 100.0,
	})
	_lut("c_l",
		[[0, 0], [0.163, 0.2736], [0.6887, 0.9464], [1, 1]],
		[[0, 0], [0.163, 0.1423], [0.6887, 0.6808], [1, 0.9749]],
		[[0, 0], [0.163, 0], [0.6887, 0.2825], [1, 0.6867]],
		[[0, 0], [0.215, 0.6175, S], [0.6887, 1], [1, 1]], p)
	return _mat("holy_imp_spark", p)


static func _sparks() -> ShaderMaterial:
	var p := _spark_common(2)
	p.merge({
		"c_alife": _c([[0, 0], [0.3501, 1, F], [1, 1, S]]),
		"c_c2c": _c([[0, 0], [1, 1, S]]),
		"c_amul": _c([[0, 1, S], [1, 0, S]]),
		"lut_mult": 10.0, "lut_limit": 500.0,
	})
	_lut("c_l",
		[[0, 0], [0.2148, 0.2148], [1, 1]],
		[[0, 0], [0.2148, 0.1122], [1, 0.9375]],
		[[0, 0], [0.2148, 0.0174], [1, 0.219]],
		[[0, 1], [0.2148, 1], [1, 1]], p)
	return _mat("holy_imp_spark", p)


static func _dropbolt() -> ShaderMaterial:
	return _mat("holy_dropbolt", {
		"face_lock": 3,
		"tex_bolt": "strike02_4x1",
		"tex_flow": "flow_muddle_01",
		"c_flicker": _c([[0, 0, S], [0.515, 0, F], [0.81, 1, F], [1, 1, S]]),
	})


static func _core() -> ShaderMaterial:
	return _mat("holy_core", {
		"face_lock": 4,
		"tex_base": "noise_caustic_04",
		"tex_muddle": "muddle",
		"tex_field": "muddle_double",
		"c_alife": _c([[0, 1], [1, 0]]),   # NOT IN SOURCE: graph default (mat leaves it unset)
	})


# ------------------------------------------------------------------ trails
static func _blurtrail() -> ShaderMaterial:
	return _mat("holy_blurtrail", {
		"tex_base": "noise_caustic_011",
		"tex_mask": "noise_caustic_01",
		"c_phase": _c([[0, 0, S], [0.0991, 1, S], [1, 0]]),
		"c_remap": _c([[0, 1], [0.84, 0, F], [1, 0]]),
		"c_scale": _c([[0, 13.51], [1, 13.51, S]]),
		"c_grad": _c([[0, 1], [0.5839, 1, F], [1, 0]]),
		"c_blur": _c([[0, 1, S], [1, 0, S]]),
		"c_var": _c([[0, 2.144], [1, 2.144]]),
	}, "blur")


static func _trail_01() -> ShaderMaterial:
	var p := {
		"tex_base": "noise_grunge_04",
		"c_phase": _c([[0, 0.4959, S], [0.05113, 1], [1, 0, S]]),
		"c_scale": _c([[0, 1.05], [0.2242, 18, F], [1, 0, S]]),
		"c_c2c": _c([[0, 0], [0.375, 0.7843, S], [1, 1, S]]),
		# PoE: CustomSmooth single dt -> ldt = rdt = dt
		"c_amul": _c([[0, 1, C, -2.492347240447998, -2.492347240447998], [1, 0]]),
		"c_emul": _c([[0, 1, C, -2.4923501014709474, -2.4923501014709474], [1, 0]]),
		"lut_mult": 5.0, "lut_limit": 100.0,
	}
	_lut("c_l",
		[[0, 0], [0.1012, 0.6017], [0.4198, 0.7458], [0.8088, 1], [1, 1]],
		[[0, 0], [0.1012, 0.2166], [0.4198, 0.3562], [0.8088, 0.784], [1, 0.8952]],
		[[0, 0], [0.1012, 0], [0.4198, 0.04997], [0.8088, 0.2733], [1, 0.345]],
		[[0, 0, S], [0.1012, 0.4669, S], [0.4198, 0.87, S], [0.8088, 0.992, S], [1, 1, S]], p)
	return _mat("holy_trail_01", p)


static func _trail_02() -> ShaderMaterial:
	var p := {
		"tex_base": "noise_grunge_03",
		"c_phase": _c([[0, 1], [1, 0, S]]),
		"c_scale": _c([[0, 0], [0.06947, 12.31, S], [1, 17.3, S]]),
		"c_var": _c([[0, 2.439], [1, 4.792, S]]),
		"c_c2c": _c([[0, 0], [0.8012, 1, F], [1, 1, S]]),
		"lut_mult": 5.0, "lut_limit": 100.0,
	}
	_lut("c_l",
		[[0, 0], [0.1012, 0.6017], [0.4198, 0.7458], [1, 1]],
		[[0, 0], [0.1012, 0.2407], [0.4198, 0.4118], [1, 0.88]],
		[[0, 0], [0.1012, 0], [0.4198, 0.04997], [1, 0.4]],
		[[0, 0, S], [0.1012, 0.4669, S], [0.4198, 0.87, S], [1, 1, S]], p)
	return _mat("holy_trail_02", p)


static func _projectile_main() -> ShaderMaterial:
	var p := {
		"tex_mask": "noise_caustic_05",
		"tex_disp": "noise_wave_2_10",
		"c_scale": _c([[0, 1.323], [0.08694250881671906, 13, C, 0.0, 0.0], [1, 8.976]]),
		"c_remap": _c([[0, 0], [0.245, 0.11, S], [0.935, 1, S], [1, 1]]),
		"c_phase": _c([[0, 1.25, S], [0.07002032548189163, 1.25, C, -2.4225692749023439, -2.4225692749023439], [1, 0]]),
		"c_width": _c([[0, 0, S], [0.5, 1, F], [1, 0, S]]),
		"c_c2c": _c([[0, 0, C, 0.0, 0.8610547780990601], [0.8251, 1, S], [1, 1]]),
		"c_disp": _c([[0, 0, S], [1, 0.3]]),
		"c_dremap": _c([[0, 0], [0.7489, 0.3663], [1, 1]]),
		"c_amul": _c([[0, 1], [0.748, 0.6904], [1, 0]]),
		"c_emul": _c([[0, 1], [0.2265, 0.3582], [1, 0]]),
	}
	_lut("c_l0",
		[[0, 0], [0.7382, 0.9485], [1, 1]],
		[[0, 0], [0.7382, 0.6855], [1, 0.9243]],
		[[0, 0], [0.7382, 0.2909], [1, 0.5267]],
		[[0, 0.4, S], [1, 1]], p)
	_lut("c_l1",
		[[0, 0], [0.4868, 0.9067], [1, 1]],
		[[0, 0], [0.4868, 0.4715], [1, 0.9349]],
		[[0, 0], [0.4868, 0], [1, 0.1867]],
		[[0, 1], [0.4868, 1], [1, 1]], p)
	return _mat("holy_projectile_main", p)
