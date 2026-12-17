## --poe-ref (lab A/B only): PoE2's own texture files, read at RUNTIME from the
## local study extraction. Nothing from them is copied into the project.
extends RefCounted

const POE_ROOT := "D:/poe2_study/extracted/"

## stand-in name -> PoE2 path
const PATHS := {
	"Noise_001": "art/particles/fxlib/tileables/noise_001_bc7.dds",
	"Noise_009": "art/particles/fxlib/tileables/noise_009_bc7.dds",
	"Noise_025": "art/particles/fxlib/tileables/noise_025.dds",
	"Noise_028": "art/particles/fxlib/tileables/noise_028_bc7.dds",
	"Noise_075": "art/particles/fxlib/tileables/noise_075_bc7.dds",
	"Noise_076": "art/particles/fxlib/tileables/noise_076_bc7.dds",
	"Noise_077": "art/particles/fxlib/tileables/noise_077_bc7.dds",
	"caustics": "art/particles/distortion/caustics.dds",
	"descry_circle": "art/particles/monster_particles/act4_four/twilightordersorceror/textures/holy_firebeam/descry_circle_dxt5.dds",
	"fire_flameFB_05": "art/particles/fxlib/fire/fire_flamefb_05_bc7.dds",
	"flow_muddle_01": "art/particles/fxlib/flowmaps/flow_muddle_01_dxt5.dds",
	"glow_caustic_1_1": "art/particles/lib/jav/textures/glow/glow_caustic_1_1_bc7.dds",
	"glow_flare_01": "art/particles/fxlib/glow/glow_flare_01_bc7.dds",
	"gradient_fill_03": "art/particles/fxlib/gradients/gradient_fill_03_dxt5.dds",
	"gradient_radial_01": "art/particles/fxlib/gradients/gradient_radial_01_r16.dds",
	"gradient_radial_02": "art/particles/fxlib/gradients/gradient_radial_02_bc7.dds",
	"gradient_radial_08": "art/particles/fxlib/gradients/gradient_radial_08_dxt1.dds",
	"gradient_radial_inverted_border": "art/particles/fxlib/gradients/gradient_radial_inverted_border_bc7.dds",
	"muddle": "art/particles/distortion/muddle_bc7.dds",
	"muddle_double": "art/particles/distortion/muddle_double_uncompressed.dds",
	"noise_caustic_01": "art/particles/fxlib/tileables/noise_caustic_01_bc7.dds",
	"noise_caustic_010": "art/particles/fxlib/tileables/noise_caustic_010_bc7.dds",
	"noise_caustic_011": "art/particles/fxlib/tileables/noise_caustic_011_uncompressed.dds",
	"noise_caustic_013": "art/particles/fxlib/tileables/noise_caustic_013_bc7.dds",
	"noise_caustic_014": "art/particles/fxlib/tileables/noise_caustic_014_bc7.dds",
	"noise_caustic_04": "art/particles/fxlib/tileables/noise_caustic_04_bc7premult.dds",
	"noise_caustic_05": "art/particles/fxlib/tileables/noise_caustic_05_uncompressed.dds",
	"noise_caustic_06": "art/particles/fxlib/tileables/noise_caustic_06_bc7.dds",
	"noise_cell_01": "art/particles/fxlib/tileables/noise_cell_01.dds",
	"noise_cell_2": "art/particles/lib/jav/textures/noise/noise_cell_2_bc7.dds",
	"noise_cell_painted_01": "art/particles/fxlib/tileables/noise_cell_painted_01_uncompressed.dds",
	"noise_grain_03": "art/particles/fxlib/tileables/noise_grain_03_bc7.dds",
	"noise_grunge_03": "art/particles/fxlib/tileables/noise_grunge_03_bc1.dds",
	"noise_grunge_04": "art/particles/fxlib/tileables/noise_grunge_04_bc7.dds",
	"noise_smoke_01": "art/particles/fxlib/tileables/noise_smoke_01_bc7.dds",
	"noise_wave_2_10": "art/particles/lib/jav/textures/noise/noise_wave_2_10_uncompressed.dds",
	"noise_wave_2_5": "art/particles/lib/jav/textures/noise/noise_wave_2_5.dds",
	"poison_shimmer": "art/particles/distortion/poison_shimmer.dds",
	"powder_sparkFB_01": "art/particles/fxlib/powdery/powder_sparkfb_01_bc7.dds",
	"ring_3_7": "art/particles/lib/jav/textures/ring/ring_3_7.dds",
	"shockwave_impact_02": "art/particles/fxlib/shockwave/shockwave_impact_02_bc7.dds",
	"smoke_puff_02": "art/particles/fxlib/smoke/smoke_puff_02_bc7.dds",
	"strike02_4x1": "art/particles/fxlib/lightning/strike02_4x1_1024_dxt5.dds",
	"supercaustics": "art/particles/distortion/supercaustics_gradient_black.dds",
	"tile_wind_01": "art/particles/fxlib/tileables/tile_wind_01_bc7.dds",
	"turbulent_flow": "art/particles/distortion/turbulent_flow_bc7.dds",
	"zoom_distort_2": "art/particles/distortion/zoom_distort_2.dds",
}

static var on := _flag()


static func _flag() -> bool:
	var v := OS.get_cmdline_user_args().has("--poe-ref")
	if v:
		print("holy_lab: textures from PoE2 files at runtime (--poe-ref)")
	return v


## PoE2 texture for a stand-in name, or null (caller falls back to its own bake).
static func load_tex(name_: String) -> Texture2D:
	if not on or not PATHS.has(name_):
		return null
	var path: String = POE_ROOT + String(PATHS[name_])
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("poe_ref: missing " + path)
		return null
	var hd := f.get_buffer(148)
	f.close()
	if hd.decode_u32(84) == 0x30315844 and hd.decode_u32(128) == 56:   # DX10 R16_UNORM
		return _r16(path, 148, hd.decode_u32(16), hd.decode_u32(12))
	var t := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
	if t == null:
		push_warning("poe_ref: could not load " + path)
	return t


static func _r16(path: String, offset: int, w: int, h: int) -> Texture2D:
	var f := FileAccess.open(path, FileAccess.READ)
	f.seek(offset)
	var d := f.get_buffer(w * h * 2)
	var out := PackedFloat32Array()
	out.resize(w * h)
	for i in w * h:
		out[i] = d.decode_u16(i * 2) / 65535.0
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RF, out.to_byte_array())
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
