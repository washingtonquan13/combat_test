shader_type spatial;
// Wall of Water base (wave_wall.gd): sheets of whitewater bursting outward
// from the foot on both faces. Mesh: strips along the line, UV.x = 0..1
// along, UV.y = v 0 at the foot .. 1 at the sheet's torn rim, UV2.x =
// side, UV2.y = layer (two layers, offset half a burst, on their own clocks).
// Bursts are 3 per tile (tileable, wave_wall_shape.gdshaderinc), each a
// fan of water that grows out and up, slumps and drains, on a hashed clock.
// `surge` (0..1) throws them higher and further: the rise and the collapse.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"
#include "res://systems/surface_system/wave_wall/wave_wall_shape.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

uniform int mode = 0;
uniform float time = 0.0;
uniform float frozen_at = 0.0;
uniform float ice = 0.0;
uniform float surge = 0.0;
uniform float charge = 0.0;
uniform float fade = 1.0;
uniform vec3 foam_col : source_color = vec3(0.9, 0.96, 1.0);
uniform vec3 water_col : source_color = vec3(0.2, 0.72, 0.76);
uniform vec3 ice_col : source_color = vec3(0.78, 0.9, 0.98);
uniform vec3 charge_col : source_color = vec3(0.62, 0.48, 1.0);

varying float vv;
varying float vp;
varying float vlobe;
varying float vxw;
varying float vlev;
varying float vid;

void vertex() {
	float ux = UV.x;
	float v = UV.y;
	float sgn = UV2.x;
	float layer = UV2.y;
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
	vec2 foot = ww_point(xw, L, C, 0.0, sgn, t, th, d, lip, fold, ls);
	float s;
	float k;
	float win;
	ww_tile(xw + layer * tile_len / 6.0, s, k, win);
	float cf = s * 3.0;
	float ci = floor(cf);
	float cx = cf - ci;
	float id = k * 3.0 + ci + layer * 101.0;
	float hh = fract(sin(id * 78.233 + seed * 12.9) * 43758.5453);
	float period = 1.5 + 0.9 * hh;
	float p = fract(t / period + hh * 3.1 + layer * 0.5);
	float lobe = pow(sin(PI * cx), 0.6);
	float g = 1.0 - pow(1.0 - p, 2.2);
	float slump = 1.0 - 0.6 * smoothstep(0.5, 1.0, p);
	float big = 1.0 + surge * 1.6;
	float present = smoothstep(0.1, 0.5, L.r) * C.g * (1.0 - L.a * (1.0 - L.r) * 0.3);
	float h = (0.55 + 0.7 * hh) * lobe * mix(0.3, 1.0, g) * slump * big * present * (1.0 - 0.3 * layer);
	float reach = (0.1 + 0.55 * g) * mix(0.6, 1.0, lobe) * big * present;
	// out from the foot, up, and over at the rim
	float a = foot.x * 0.85 + sgn * (v * reach * 0.5 + v * v * reach);
	float yy = h * (sin(v * 1.6) / sin(1.6)) - v * v * h * 0.2 * p;
	vec3 pos = vec3(x, L.g + yy + 0.02, a * lean);
	VERTEX = pos;
	NORMAL = normalize(vec3(0.0, reach, -sgn * lean * h * cos(v * 1.9) * 1.9 / sin(1.9) - sgn * lean * 0.001));
	vv = v;
	vp = p;
	vlobe = lobe;
	vxw = xw;
	vlev = L.r * present;
	vid = id;
}

void fragment() {
	if (vlev < 0.03 || vlobe < 0.05) {
		discard;
	}
	float t = mode == 1 ? frozen_at : time;
	float age = vp;
	// torn rim: fingers along the line, pinched into beads at their tips
	float fa = vxw * 4.0 + (wb_noise(vec3(vxw * 2.0, vid, seed)) - 0.5) * 1.4;
	float fid = floor(fa);
	float dd = abs(fract(fa) - 0.5);
	float rnd = fract(sin(fid * 12.989 + seed * 78.233) * 43758.545);
	float rim = 0.45 + 0.4 * rnd;
	float kk = clamp((vv - rim) / (1.0 - rim), 0.0, 1.0);
	float wf = (0.22 + 0.14 * rnd) * sqrt(max(1.0 - kk * kk, 0.0));
	float w = mix(0.5, wf, smoothstep(rim - 0.1, rim + 0.02, vv));
	float m = w - dd;
	// drains from the foot up as the burst ages, and tears with holes
	float nt = wb_fbm(vec3(vxw * 4.0, vv * 5.0 - t * 1.2, vid * 0.37 + seed));
	m = min(m, vv - smoothstep(0.55, 1.0, age) * 0.9 + 0.05);
	m -= smoothstep(0.55, 0.85, nt) * (0.2 + 0.4 * age);
	if (m < 0.0) {
		discard;
	}
	float fr = mode == 1 ? smoothstep(0.0, 0.6, ice) : 0.0;
	vec3 N = FRONT_FACING ? NORMAL : -NORMAL;
	float ndv = clamp(abs(dot(N, VIEW)), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 4.0);
	float foam = clamp(0.55 + 0.5 * smoothstep(0.3, 0.7, nt) + 0.3 * vv, 0.0, 1.0);
	vec3 col = mix(water_col * 0.8, foam_col, foam);
	col += foam_col * fres * 0.15;
	col = mix(col, ice_col * (0.75 + 0.25 * nt), fr);
	if (mode == 2) {
		col += charge_col * charge * (0.3 + foam * 0.6) * 0.5;
	}
	ALBEDO = col * 0.55;
	EMISSION = col * 0.45;
	ROUGHNESS = 0.45;
	SPECULAR = 0.4;
	NORMAL = N;
	float scene = wb_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
	float soft = clamp((scene + VERTEX.z) / 0.06, 0.0, 1.0);
	ALPHA = fade * soft * smoothstep(0.0, 0.03, m) * mix(0.55, 0.92, foam) * (1.0 - smoothstep(0.75, 1.0, age) * 0.6);
}
