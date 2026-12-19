shader_type spatial;
// Water bolt droplet (GPU particle draw mesh; Y follows velocity and is
// stretched by speed). Refracts like the ball; COLOR.a is the particle fade.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://scenes/vfx/water_orb/water_common.gdshaderinc"
#include "res://systems/surface_system/ground_outline.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 tint : source_color = vec3(0.88, 0.95, 1.0);
uniform float refract_strength = 0.12;
uniform vec3 sun_dir = vec3(0.45, 0.74, 0.5);
// fixed sky tint for the fresnel edge, so drops never mirror the dark env ground
uniform vec3 sky_col : source_color = vec3(0.62, 0.70, 0.78);
uniform float edge_fres = 0.22;
uniform float spec_wide = 0.0;    // extra camera-relative sheen (0 = bolt)   // sky rim strength (low for overlapping stream segments)

varying vec3 gwp;

void vertex() {
	gwp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// tiny/degenerate particle transforms can yield NaN normals (black pixels)
	vec3 N = NORMAL;
	if (!(dot(N, N) > 1e-6)) {
		N = VIEW;
	}
	N = normalize(N);
	float ndv = clamp(abs(dot(N, VIEW)), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	vec2 off = vec2(N.x, -N.y) * refract_strength;
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, 0.0);
	vec3 L = normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
	float gl = pow(max(dot(reflect(-VIEW, N), L), 0.0), 300.0) * 2.0;
	gl += pow(max(dot(N, normalize(vec3(0.35, 0.45, 0.82))), 0.0), 24.0) * spec_wide;
	// lens look: darker toward the silhouette, so a resting drop reads as a bead not a flat dot
	EMISSION = refr * tint * mix(0.68, 1.06, ndv * ndv) * (1.0 - fres) + sky_col * fres * edge_fres + vec3(gl);
	// aerated (foamy) water: COLOR.g carries 1 - foam from the emitter
	float foam = clamp(1.0 - COLOR.g, 0.0, 1.0) * mix(0.6, 1.0, fres + 0.4 * (1.0 - ndv));
	EMISSION *= 1.0 - foam * 0.75;
	ALBEDO = vec3(0.93, 0.97, 1.0) * foam;
	// tight, weak lit specular: the glint term above is the highlight; a broad
	// lit lobe on tiny spheres is what made drops read as white pearls
	ROUGHNESS = mix(0.06, 0.45, foam);
	SPECULAR = mix(0.04, 0.5, foam);
	vec3 e = EMISSION;
	if (any(isnan(e)) || any(isinf(e))) {
		e = tint * 0.6;
	}
	EMISSION = clamp(e, vec3(0.0), vec3(4.0));
	if (any(isnan(ALBEDO))) {
		ALBEDO = vec3(0.0);
	}
	NORMAL = N;
	ALPHA = COLOR.a * ground_outline(gwp.xz);
}
