shader_type spatial;
// Water bolt splash crown. Mesh: ring grid, UV.x = angle 0..1, UV.y = 0 base
// .. 1 tip. Local +Y is the struck surface's normal. The crown is a curved
// wall that flares out of the surface (so mass is thrown back off it), with
// a rounded rim that breaks into tapered fingers (capsule-shaped, round
// tips; the fingers' beads are separate particles). Late, the wall drains
// from the base up and slumps under gravity. No noise-torn panes.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"
#include "res://systems/surface_system/ground_outline.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

uniform vec3 tint : source_color = vec3(0.66, 0.84, 0.94);
uniform vec3 foam_col : source_color = vec3(0.92, 0.96, 1.0);
uniform float prog = 0.0;        // 0..1 over the crown's life
uniform float age = 0.0;         // seconds since it started
uniform float radius0 = 0.12;    // base radius at full growth (fraction of radius1 added below)
uniform float radius1 = 1.0;     // spread of the base along the surface
uniform float height = 0.5;      // crown wall height off the surface
uniform float flare = 0.35;      // outward lean of the wall
uniform float lip = 0.12;        // outward curl of the fingers
uniform vec3 down_local = vec3(0.0, -1.0, 0.0);
uniform float droop = 0.3;
uniform float fingers = 13.0;
uniform float rim_v = 0.62;      // where the solid wall ends and fingers start
uniform float refract_strength = 0.09;
uniform float fade = 1.0;
uniform float seed = 0.0;
uniform float grow_time = 0.04;  // how fast the base spreads (slow = a rushing ring wave)
uniform float tear = 0.0;
uniform float lobe_amp = 0.6;     // height/reach variation around the ring (0.6 = bolt)        // 0 = clean sheet; 1 = torn frothy rim, beaded fingers, holes

varying vec2 uvv;
varying vec2 ang;
varying vec3 gwp;

float lobe_at(vec2 cs) {
	return wb_noise(vec3(cs * 1.6, seed * 3.7));
}

void vertex() {
	float a = UV.x * TAU;
	vec2 cs = vec2(cos(a), sin(a));
	float v = UV.y;
	float g = 1.0 - exp(-age / grow_time);
	float lb = 1.0 - 0.5 * lobe_amp + lobe_amp * lobe_at(cs);
	float slump = 1.0 - 0.55 * smoothstep(0.3, 1.0, prog);
	float rb = radius0 + radius1 * 0.45 * g * lb;
	// curved wall: rises, leans out, the finger part curls further out
	float vf = max(v - rim_v, 0.0);
	float r = rb + v * flare * g * lb + vf * vf * lip * 8.0 * g;
	float y = height * g * slump * lb * (sin(min(v, 1.0) * 1.35) / sin(1.35));
	vec3 p = vec3(cs.x * r, y, cs.y * r);
	p += normalize(down_local) * droop * prog * prog * v;
	VERTEX = p;
	// approximate wall normal: outward-leaning surface
	float dy = height * g * slump * lb;
	float dr = flare * g * lb + vf * lip * 16.0 * g;
	NORMAL = normalize(vec3(cs.x * dy, -dr, cs.y * dy));
	uvv = UV;
	ang = cs;
	gwp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// fingers: angular distance to the nearest finger centre (jittered)
	float fa = uvv.x * fingers + (wb_noise(vec3(ang * 2.0, seed)) - 0.5) * 0.6;
	float fid = floor(fa);
	float d = abs(fract(fa) - 0.5);              // 0 = finger centre .. 0.5 = gap
	float rnd = fract(sin(fid * 12.989 + seed * 78.233) * 43758.545);
	float tip = rim_v + (0.12 + 0.26 * rnd) * (1.0 - 0.4 * prog);
	float w0 = 0.16 + 0.08 * rnd;
	// solid wall below the rim, smooth valley into capsule fingers with round tips
	float k = clamp((uvv.y - rim_v) / max(tip - rim_v, 1e-3), 0.0, 1.0);
	float wf = w0 * sqrt(max(1.0 - k * k, 0.0));
	// torn: fingers pinch into beads that break away toward the tip
	float bead = abs(sin(uvv.y * 46.0 + rnd * 6.0 - age * 6.0));
	wf *= mix(1.0, smoothstep(0.15, 0.6, bead) * 1.25, tear * smoothstep(0.1, 0.6, k));
	float w = mix(0.5, wf, smoothstep(rim_v - 0.1, rim_v + 0.02, uvv.y));
	float m_f = (w - d) * 0.5;
	// draining from the base upward (a smooth, slightly lobed front)
	float hole = smoothstep(0.12, 0.8, prog) * (rim_v + 0.2) + (lobe_at(ang * 1.7) - 0.5) * 0.1 * prog;
	float m = min(m_f, uvv.y - hole);
	// torn: noise-eroded rim and holes opening in the upper sheet as it thins
	float nt = wb_noise(vec3(uvv.x * fingers * 2.3, uvv.y * 9.0 - age * 1.5, seed * 1.7));
	float upper = smoothstep(rim_v - 0.5, rim_v - 0.05, uvv.y);
	m -= tear * ((nt - 0.5) * 0.4 * upper + smoothstep(0.5, 0.8, nt) * (0.14 + 0.3 * prog) * upper);
	if (m < 0.0) {
		discard;
	}
	vec3 N = FRONT_FACING ? NORMAL : -NORMAL;
	float rip = sin(uvv.y * 26.0 - age * 22.0 + fid);
	N = normalize(N + (VIEW_MATRIX * vec4(ang.x, 0.0, ang.y, 0.0)).xyz * rip * 0.15);
	float ndv = clamp(abs(dot(N, VIEW)), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	// thickness: thin film low on the wall, thick rolled rim + fingers
	float rim = smoothstep(rim_v - 0.22, rim_v + 0.05, uvv.y);
	float edge = 1.0 - smoothstep(0.0, mix(0.05, 0.1, tear), m);
	float foam = clamp(rim * 0.8 + edge * 0.35, 0.0, 1.0) * (1.0 - 0.6 * prog);
	// torn: white aeration along the ragged rim and broken edges
	foam = clamp(foam + tear * (edge * 0.9 + upper * smoothstep(0.35, 0.6, nt) * 0.7), 0.0, 1.0);
	vec2 off = vec2(N.x, -N.y) * refract_strength * (0.6 + rim);
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, 1.0);
	// clear water: absorption deepens in the thick rolled rim, thin bright edge
	vec3 trans = exp(-vec3(0.62, 0.34, 0.2) * (0.3 + 1.2 * rim));
	foam *= 0.45;
	vec3 body = refr * trans + vec3(0.16, 0.3, 0.38) * (1.0 - trans.g) * 0.3;
	EMISSION = body * (1.0 - fres) * (1.0 - foam * 0.6) + vec3(0.76, 0.86, 0.95) * fres * 0.8
			+ vec3(0.85, 0.95, 1.0) * (pow(1.0 - ndv, 6.0) * 0.5 + edge * 0.18);
	ALBEDO = foam_col * foam * mix(0.25, 0.5, tear);
	ROUGHNESS = mix(0.05, 0.5, foam);
	SPECULAR = 0.6;
	NORMAL = N;
	float scene = wb_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
	float soft = clamp((scene + VERTEX.z) / 0.03, 0.0, 1.0);
	ALPHA = fade * mix(0.35, 1.0, soft) * smoothstep(0.0, 0.015, m) * mix(0.7, 0.95, max(foam, max(fres, edge * 0.8))) * ground_outline(gwp.xz);
}
