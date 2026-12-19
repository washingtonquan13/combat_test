shader_type spatial;
// Wall of Water body (wave_wall.gd). Mesh: a dense grid, the cross-section
// ring (up the back face to the lip tip, down the front face) swept along
// the line in small steps; the vertex shader places every vertex from the
// shared profile (wave_wall_shape.gdshaderinc). Per vertex UV.x = 0..1
// along, UV.y = u up the spine, UV2.x = side.
// Colour is thickness-driven: deep teal where the light crosses a lot of
// water, bright cyan where it is thin, back-lit glow in the curl and the
// crest; refraction keeps what stands behind it readable. Foam runs as
// ropes up the face, gathers in the folds, the crest and the foot.
// mode 0 water, 1 ice (the pose the water had at frozen_at, frozen from the
// foot up), 2 electrified water.
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"
#include "res://systems/surface_system/wave_wall/wave_wall_shape.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

uniform int mode = 0;
uniform float time = 0.0;
uniform float ice = 0.0;          // 0..1 frozen front, foot to crest
uniform float frozen_at = 0.0;    // the moment the water stood still
uniform float charge = 0.0;       // electrified flicker 0..1
uniform float fade = 1.0;
uniform float refract_strength = 0.06;
uniform vec3 deep_col : source_color = vec3(0.0, 0.13, 0.17);
uniform vec3 mid_col : source_color = vec3(0.02, 0.38, 0.44);
uniform vec3 thin_col : source_color = vec3(0.3, 0.86, 0.88);
uniform vec3 glow_col : source_color = vec3(0.35, 0.95, 0.92);
uniform vec3 foam_col : source_color = vec3(0.9, 0.96, 1.0);
uniform vec3 sky_col : source_color = vec3(0.72, 0.86, 0.94);
uniform vec3 ice_col : source_color = vec3(0.72, 0.86, 0.96);
uniform vec3 charge_col : source_color = vec3(0.62, 0.48, 1.0);

varying vec3 lpos;
varying float lev;
varying float hgt;
varying float vd;
varying float vls;
varying float vth;
varying float vlip;
varying float vxw;
varying float vfold;
varying float vu;
varying float vside;

void vertex() {
	float du = 1.0 / float(max(samples - 1, 1));
	float ux = UV.x;
	float u = UV.y;
	float sgn = UV2.x;
	float x = ux * length_m;
	float xw = along0 + x;
	float t = mode == 1 ? frozen_at : time;
	vec4 L = ww_lv(ux);
	vec4 C = ww_cap(ux);
	float th;
	float d;
	float lip;
	float fold;
	float ls;
	vec2 S = ww_point(xw, L, C, u, sgn, t, th, d, lip, fold, ls);
	float a1;
	float a2;
	float a3;
	float a4;
	float a5;
	float eu = 0.008;
	vec2 su = ww_point(xw, L, C, min(u + eu, 1.0), sgn, t, a1, a2, a3, a4, a5)
			- ww_point(xw, L, C, max(u - eu, 0.0), sgn, t, a1, a2, a3, a4, a5);
	float ua = max(ux - du, 0.0);
	float ub = min(ux + du, 1.0);
	vec2 sa = ww_point(along0 + ua * length_m, ww_lv(ua), ww_cap(ua), u, sgn, t, a1, a2, a3, a4, a5);
	vec2 sb = ww_point(along0 + ub * length_m, ww_lv(ub), ww_cap(ub), u, sgn, t, a1, a2, a3, a4, a5);
	vec3 tx = vec3((ub - ua) * length_m + 1e-4, sb.y - sa.y, sb.x - sa.x);
	vec3 tu = vec3(0.0, su.y, su.x);
	vec3 n = cross(tx, tu) * sgn;
	if (dot(n, n) < 1e-10) {
		n = vec3(0.0, 1.0, 0.0);
	}
	n = normalize(n);
	vec3 p = vec3(x, S.y, S.x);
	p.z *= lean;
	n.z *= lean;
	VERTEX = vec3(p.x, L.g + p.y, p.z);
	NORMAL = n;
	lpos = vec3(x, p.y, p.z);
	lev = L.r;
	hgt = max(L.b - L.g, 0.05);
	vd = d;
	vls = ls;
	vth = th;
	vlip = lip;
	vxw = xw;
	vfold = fold;
	vu = u;
	vside = sgn;
}

vec2 ww_hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

// distance to the nearest cell border (0 on a line), animated cells
float ww_cells(vec2 p, float t) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int yy = -1; yy <= 1; yy++) {
		for (int xx = -1; xx <= 1; xx++) {
			vec2 o = vec2(float(xx), float(yy));
			vec2 hh = ww_hash2(i + o + seed);
			vec2 pt = o + 0.5 + 0.38 * sin(t + TAU * hh);
			float dd = length(pt - f);
			if (dd < d1) {
				d2 = d1;
				d1 = dd;
			} else if (dd < d2) {
				d2 = dd;
			}
		}
	}
	return d2 - d1;
}

float frozen_here(float x, float y, float h) {
	if (mode != 1) {
		return 0.0;
	}
	float front = ice * (h + 0.6) - 0.3 + (wb_noise(vec3(x * 2.1, 0.0, seed)) - 0.5) * 0.35;
	return 1.0 - smoothstep(front - 0.08, front + 0.02, y);
}

void fragment() {
	if (lev < 0.03) {
		discard;
	}
	float t = mode == 1 ? frozen_at : time;
	float x = lpos.x;
	float y = lpos.y;
	float fr = frozen_here(x, y, hgt);
	float hn = vd / max(vls, 0.05);

	// the lip tears into whitewater: ragged holes toward its tip
	float tear_n = wb_fbm(vec3(vxw * 3.2, vlip * 2.6 - t * 1.3, seed + 11.0));
	if (vlip > 0.55 && tear_n < smoothstep(0.62, 1.0, vlip) * 0.75 * (1.0 - fr)) {
		discard;
	}

	// flow: water climbs the face and over the crest; the ropes are warped
	// by the folds so they follow them
	float fy = vd - t * 0.9;
	vec2 q = vec2(vxw + vfold * 0.3 + vd * 0.35 + 0.8 * (wb_noise(vec3(vxw * 0.7, fy * 0.6, seed + 3.0)) - 0.5), fy);
	float r1 = 1.0 - abs(2.0 * wb_fbm(vec3(q.x * 1.6, q.y * 1.3, seed)) - 1.0);
	float r2 = 1.0 - abs(2.0 * wb_fbm(vec3(q.x * 3.6 + 5.0, q.y * 3.0, seed + 7.0)) - 1.0);
	float lace = smoothstep(0.3, 0.7, wb_noise(vec3(q.x * 6.0, q.y * 3.0, seed + 1.0)));
	float rope = (smoothstep(0.8, 0.95, r1) * 0.9 + smoothstep(0.84, 0.97, r2) * 0.5) * mix(0.35, 1.0, lace);
	// where foam gathers: the crest and curl, the fold ridges, the foot
	float crest_cov = smoothstep(0.66, 0.9, hn);
	float fold_cov = smoothstep(0.5, 1.15, vfold) * smoothstep(0.3, 0.9, vd);
	float foot_cov = 1.0 - smoothstep(0.3, 0.9, vd);
	float sparse = 0.0;
	float ropes = rope * clamp(sparse + crest_cov + fold_cov * 0.6 + foot_cov, 0.0, 1.0);
	// whitewater: bubbly cells, dense at the foot and along the lip
	float wn = wb_fbm(vec3(vxw * 2.2, vd * 1.6 - t * 1.4, seed + 4.0));
	float bub = smoothstep(0.45, 0.75, wb_fbm(vec3(vxw * 7.0 + wn, vd * 6.0 - t * 2.2, seed + 8.0)));
	float foot_ww = 1.0 - smoothstep(0.1, 0.35 + wn * 0.55, vd);
	float lip_ww = smoothstep(0.25, 0.75, vlip + (wn - 0.5) * 0.9);
	float ww = max(foot_ww, lip_ww) * mix(0.55, 1.0, max(bub, wn));
	float foam = clamp(max(ww, ropes), 0.0, 1.0);

	vec3 N = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 bend = vec3((r1 - 0.5) * 0.4, (wn - 0.5) * 0.4, 0.0);
	N = normalize(N + (VIEW_MATRIX * vec4(bend * mix(1.0, 0.3, fr), 0.0)).xyz);
	float ndv = clamp(abs(dot(N, VIEW)), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// thickness: the light's path through the body here
	float path = 2.0 * vth / max(ndv, 0.3);
	float thin = 1.0 - smoothstep(0.06, 0.4, vth);
	vec3 trans = max(exp(-vec3(2.4, 0.9, 0.75) * path), vec3(0.01, 0.05, 0.06));
	vec3 body = mix(thin_col, mid_col, smoothstep(0.0, 0.3, path));
	body = mix(body, deep_col, smoothstep(0.3, 0.95, path));
	vec2 off = vec2(N.x, -N.y) * refract_strength * (1.0 + path);
	float lod = mix(1.0 + path * 0.9, 3.5, fr);
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, lod);
	vec3 seen = mix(refr, vec3(dot(refr, vec3(0.3, 0.5, 0.2))) * vec3(0.4, 1.0, 1.0), 0.5);
	vec3 water = seen * trans * 0.75 + body * (0.35 + 0.65 * (1.0 - trans.g));
	// back-light: the sun through the thin crest and the curl
	float up = smoothstep(0.35, 0.95, hn);
	water += glow_col * (thin * 0.35 + up * thin * 0.2) * (0.6 + 0.4 * N.y);
	// caustic light caught inside
	float caus = exp(-pow(ww_cells(vec2(vxw * 1.3, vd * 0.6 - t * 0.4) * 1.6, t * 0.9) / 0.12, 2.0));
	water += thin_col * caus * (0.05 + 0.08 * thin);
	// the hollow under the curl sits in the curl's shadow; the lip catches light
	float under = vside > 0.0 ? smoothstep(0.45, 0.72, hn) * (1.0 - smoothstep(0.86, 0.95, hn)) : 0.0;
	water *= 1.0 - 0.45 * under;
	water += glow_col * 0.25 * smoothstep(0.82, 1.0, hn) * (1.0 - under);
	vec3 col = mix(water, sky_col, fres * 0.3);
	float foam_amt = foam * (1.0 - fr);
	float shade = 0.7 + 0.3 * clamp(N.y * 0.5 + 0.5, 0.0, 1.0);
	col = mix(col, foam_col * shade, foam_amt * 0.94);

	// ice: clouded, cracked, frosted; the ropes as rime
	vec2 kp = vec2(vxw, y) * 1.3;
	float crack = exp(-pow(ww_cells(kp + 7.0, 1.0) / 0.035, 2.0));
	float crack2 = exp(-pow(ww_cells(kp * 2.3 + 3.0, 2.0) / 0.03, 2.0));
	float frost = wb_fbm(vec3(x * 5.0, y * 5.0, seed + 9.0));
	vec3 icy = refr * ice_col * mix(0.5, 0.15, 1.0 - exp(-path)) + ice_col * (0.2 + 0.28 * frost + 0.25 * fres)
			+ vec3(0.92, 0.97, 1.0) * (crack * 0.5 + crack2 * 0.3 + foam * 0.5);
	col = mix(col, icy, fr);

	// electrified: violet light running in the ropes and the whitewater
	if (mode == 2) {
		float buzz = charge * (0.2 + ropes * 1.2 + ww * 0.4 + caus * 0.25);
		col += charge_col * buzz * 0.6;
	}

	EMISSION = col;
	ALBEDO = vec3(0.0);
	ROUGHNESS = mix(0.06, 0.45, max(foam_amt, fr * 0.6));
	SPECULAR = 0.55;
	NORMAL = N;
	float scene = wb_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
	float soft = clamp((scene + VERTEX.z) / 0.08, 0.0, 1.0);
	ALPHA = fade * mix(0.3, 1.0, soft) * smoothstep(0.03, 0.15, lev);
}
