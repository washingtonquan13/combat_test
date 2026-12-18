shader_type spatial;
// Hydrosphere construct: one flat disc per wave, drawn in world space around
// `center` with the wave's front at `front` metres. Modes:
//   0 FROST GROUND  bright icy shock line at the front; behind it hoarfrost
//                   (matte, speckled, feathery rime, thicker near the globe)
//                   that recedes in patches as it melts (`melt` 0..1)
//   1 WET GROUND    dark glossy wet film behind a foamy front line; dries
//                   in patches (`melt`)
//   2 FROST AIR     the same wave at globe height: a thin cold shock band
//                   with a pale haze trailing inside it
//   3 SPARK GROUND  faint electric blue glow band under the lightning ring
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://tools/water_lab/hydrosphere/construct/hc_common.gdshaderinc"

uniform int mode = 0;
uniform vec3 center = vec3(0.0);
uniform float front = 0.0;       // metres from center
uniform float inner = 0.0;       // nothing inside this radius
uniform float max_r = 5.0;
uniform float shock = 1.0;       // brightness of the front line, 0..1+
uniform float cover = 1.0;       // overall opacity of what is left behind
uniform float melt = 0.0;        // 0 fresh .. 1 gone
uniform float age = 0.0;
uniform float seed = 0.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grain(vec2 m, float s) {
	return wb_noise(vec3(m * s, seed)) * 0.6 + wb_noise(vec3(m * s * 2.1 + 3.7, seed)) * 0.4;
}

void fragment() {
	vec2 rel = wpos.xz - center.xz;
	float d = length(rel);
	vec2 dir = rel / max(d, 1e-4);
	// the front wanders a little around the ring
	float wan = wb_fbm(vec3(dir * 2.5, seed + age * 0.6)) - 0.5;
	float fr = front + wan * (mode == 0 ? 1.1 : 0.4) * smoothstep(0.0, 1.5, front);
	float behind = fr - d;                       // >0 inside the passed area
	float outer = 1.0 - smoothstep(max_r * 0.92, max_r * 1.05, d);
	float in_mask = smoothstep(inner, inner + 0.25, d);
	vec3 col = vec3(0.0);
	vec3 em = vec3(0.0);
	float a = 0.0;
	float rough = 0.8;
	float spec = 0.3;

	if (mode == 0) {
		// shock line: a bright cold edge, broken up, with a soft lead
		// low fog skirt just behind the front: eroded, with gaps, no line
		float fogn = wb_fbm(vec3(wpos.xz * 1.3 + dir * age * 1.5, seed + age * 0.7));
		float lineb = exp(-pow((behind - 0.35) / 0.55, 2.0)) * smoothstep(0.35, 0.72, fogn) * 0.7;
		float lead = 0.0;
		// frost creeps in radial streaks, each lagging the front by its own amount
		float streak = wb_fbm(vec3(dir * 3.2, d * 0.5 + seed * 0.3)) * 0.7 + wb_noise(vec3(wpos.xz * 1.8, seed + 2.0)) * 0.3;
		// hoarfrost behind it: patchy, speckled, densest near the globe
		float patch_n = wb_fbm(vec3(wpos.xz * 0.9, seed + 7.0));
		float gr = grain(wpos.xz, 26.0);
		float dens = mix(1.0, 0.55, smoothstep(0.5, max_r, d));
		float grown = smoothstep(0.0, 0.7, behind - (1.0 - streak) * 1.6);
		float rime_n = patch_n * 0.4 + gr * 0.4 + (streak - 0.5) * 0.6 + dens * 0.25 - 0.2;
		float thr = mix(0.44, 1.0, melt) + (1.0 - grown) * 0.4;
		float rime = smoothstep(thr, thr + 0.12, rime_n);
		// feathery: thin rime is speckle only
		float speck = smoothstep(0.45, 0.62, grain(wpos.xz, 55.0));
		float thick = smoothstep(thr + 0.1, thr + 0.35, rime_n);
		rime *= mix(speck, 1.0, thick);
		col = mix(vec3(0.6, 0.72, 0.82), vec3(0.84, 0.9, 0.95), thick);
		// crystal glints: sparse cells that catch the light at the right angle
		vec2 cell = floor(wpos.xz * 30.0);
		float hsh = wb_hash(vec3(cell, seed));
		float tw = pow(max(dot(normalize(vec3(hsh - 0.5, 1.0, fract(hsh * 17.0) - 0.5)), normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz + vec3(0.45, 0.74, 0.5))), 0.0), 40.0);
		float glints = step(0.95, hsh) * tw * rime * 1.5;
		a = max(rime * mix(0.45, 0.8, thick) * cover, clamp(lineb * shock + lead * shock, 0.0, 1.0));
		col = mix(col, vec3(0.8, 0.86, 0.92), clamp(lineb * shock, 0.0, 1.0));
		em = vec3(0.55, 0.7, 0.85) * lineb * 0.08 * shock + vec3(glints);
		rough = mix(0.85, 0.4, thick);
		spec = 0.35;
	} else if (mode == 1) {
		float blot = wb_fbm(vec3(wpos.xz * 0.8, seed + 3.0));
		float grown = smoothstep(-0.05, 0.35, behind);
		float thr = mix(0.28, 0.95, melt);
		float wet = smoothstep(thr, thr + 0.04, blot * 0.6 + 0.4 * grown + 0.15 * (1.0 - smoothstep(0.0, max_r, d)) - 0.05) * grown;
		// foam line at the front
		float lineb = exp(-pow(behind / 0.12, 2.0)) * smoothstep(0.35, 0.7, grain(rel, 7.0) + 0.25);
		float fl = clamp(lineb * shock, 0.0, 1.0);
		fl *= 0.5;
		col = mix(vec3(0.012, 0.014, 0.016), vec3(0.8, 0.86, 0.9), fl);
		a = max(wet * 0.72 * cover, fl * 0.6);
		em = vec3(0.0);
		rough = mix(0.24, 0.5, fl);
		spec = 0.28;
	} else if (mode == 2) {
		float band = exp(-pow(behind / 0.09, 2.0));
		float brk = smoothstep(0.25, 0.7, grain(rel, 2.2) + 0.15);
		float haze = step(0.0, behind) * exp(-behind / 0.9) * (0.4 + 0.6 * wb_fbm(vec3(wpos.xz * 1.4, seed + age)));
		col = vec3(0.85, 0.93, 1.0);
		a = clamp(band * brk * 0.9 + haze * 0.35, 0.0, 1.0) * shock;
		em = vec3(0.7, 0.88, 1.0) * (band * brk * 1.0 + haze * 0.18) * shock;
		rough = 1.0;
		spec = 0.0;
	} else {
		float band = exp(-pow(behind / 0.35, 2.0));
		float flick = 0.5 + 0.5 * wb_noise(vec3(rel * 3.0, age * 30.0));
		col = vec3(0.3, 0.4, 0.8);
		a = band * 0.35 * shock * flick;
		em = vec3(0.45, 0.6, 1.0) * band * 1.4 * shock * flick;
		rough = 1.0;
		spec = 0.0;
	}
	ALBEDO = col;
	EMISSION = em;
	ROUGHNESS = rough;
	SPECULAR = spec;
	ALPHA = clamp(a * outer * in_mask, 0.0, 1.0);
}
