shader_type spatial;
render_mode cull_disabled;

// The scanned small plants (nettles, celandine, the medium grass tufts) with
// the grass's wind. It draws what their imported StandardMaterial3D drew:
// albedo cut out at alpha 0.5, roughness from the ARM map's green, no metal,
// the normal map, both faces. tools/quarry/scanned_plant_wind.gd puts it on
// their meshes, keeping their textures.
//
// Wind is the grass's (wind_lean() in wind.gdshaderinc): the same lean, sway
// and gusts per metre of height, so a nettle bed moves with the grass round
// it. A vertex moves by its height times its share of the plant's height
// (`plant_height`, the mesh's own top), so the root stays put and the top
// leans most. `suppleness` is the grass shader's: 1 green, lower stiffer.

#include "res://world/goblin_quarry/wind.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap;
uniform sampler2D arm_texture : hint_default_white, filter_linear_mipmap;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap;
uniform float plant_height = 0.2;
uniform float suppleness = 1.0;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float rise = max(VERTEX.y, 0.0);
	float t = clamp(rise / plant_height, 0.0, 1.0);
	float lean = wind_lean(o.xz, TIME, 1.0) * suppleness;
	VERTEX += wind_dir_local(MODEL_MATRIX) * lean * rise * t;
}

void fragment() {
	vec4 a = texture(albedo_texture, UV);
	ALBEDO = a.rgb;
	ALPHA = a.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = texture(arm_texture, UV).g;
	METALLIC = 0.0;
	NORMAL_MAP = texture(normal_texture, UV).rgb;
}
