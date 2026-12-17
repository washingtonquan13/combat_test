// LAB ONLY. Trail inputs and trail vertex nodes for the holy projectile's
// .trl materials. Needs holy_common first and render_mode world_vertex_coords
// (the Trail MeshInstance3D is top_level at identity; VERTEX is world m).
//
// Contract with caster_proj.gd (other agent; read-only for us):
//   VERTEX  = pivot - binormal * 1 cm * (2v - 1)          (gputrails.ffx base half width 1 cm)
//   UV      = (distance from tip / trail length, v)        -> TrailUVStandingNormalized
//   UV2     = (segment phase 0..1, trail variance 0..1)    -> TrailPhase, RandomSeed
//   CUSTOM0 = (pivot xyz world m, distance from tip cm)    -> TrailPivot, TrailStartDistance
//   COLOR   = 1
#ifndef HOLY_TRAIL_INC
#define HOLY_TRAIL_INC

varying vec4 t_vc;       // PoE VertexColor
varying vec2 t_uvn;      // TrailUVStandingNormalized
varying vec2 t_uvsq;     // TrailUVStandingSquare
varying float t_phase;   // TrailPhase
varying float t_seed;    // RandomSeed
varying float t_dist;    // TrailStartDistance (cm)
varying vec3 t_wp;       // world position after the vertex nodes (m)
varying vec3 t_tan;      // trail tangent, world (TBN x)

// INFERRED: TrailUVStandingSquare = (distance from tip cm / 2 cm, v): the
// "square" UV counts trail widths along the trail (base width 2 cm). The trail
// script does not supply it.
// INFERRED: trail RandomSeed = the per-trail variance (UV2.y).
// INFERRED: tangent = binormal x to-camera; binormal recovered from the vertex
// offset (v = 0.5 centre vertices have none: tangent 0 there, only the
// v_tess 1 blurtrail uses it).
#define HOLY_TRAIL_BEGIN \
	t_vc = COLOR; t_uvn = UV; t_phase = UV2.x; t_seed = UV2.y; t_dist = CUSTOM0.w; \
	t_uvsq = vec2(CUSTOM0.w / 2.0, UV.y); \
	vec3 piv = CUSTOM0.xyz; vec3 pos = VERTEX; \
	{ vec3 off = piv - pos; float sg = 2.0 * UV.y - 1.0; \
	  vec3 tc = normalize(CAMERA_POSITION_WORLD - piv); \
	  t_tan = (length(off) > 1e-7 && abs(sg) > 1e-3) ? normalize(cross(normalize(off) * sign(sg), tc)) : vec3(0.0); }

#define HOLY_TRAIL_END t_wp = pos; VERTEX = pos;

// PoE vtx_trailphase_scale (LocalTransform): pos = max(curve(phase) + n * 0, 0) * (pos - pivot) + pivot.
// (Pivot Control and Variance Curve are [0:0 1:0] in every mat here, so pivot and n drop out.)
vec3 holy_trail_scale(vec3 pos, vec3 piv, float s) { return max(s, 0.0) * (pos - piv) + piv; }

// PoE vtx_trailphase_variancescale (LocalTransform):
//   n = Noise31(((uvsq.x * freq, 0) + seed * 10), seed); f = 1 + n * curve(phase)
//   pos = f * (pos - pivot) + pivot
vec3 holy_trail_varscale(vec3 pos, vec3 piv, float uvsq_x, float freq, float seed, float cv) {
	float n = holy_vn(vec3(uvsq_x * freq + seed * 10.0, seed * 10.0, seed));
	return (1.0 + n * cv) * (pos - piv) + piv;
}

// PoE vtx_curlnoise (LocalTransform), Amplitude (.25, .75), Frequency (.5, 3.5),
// Scrolling (0, 0, 1), Damp [0:0 1:1] (= phase), axis biases 1. PoE frame, cm.
vec3 holy_trail_curl(vec3 pos, float phase, float seed, float t) {
	vec3 h0 = holy_hs(vec3(seed, holy_nid(6.0), holy_nid(5.0)));
	float amp = mix(0.25, 0.75, h0.y);
	float freq = mix(0.5, 3.5, h0.x);
	vec3 pp = holy_g2p(pos);
	vec3 p = freq * (pp * 0.01) + vec3(0.0, 0.0, 1.0) * t;
	vec3 h5 = holy_hs(vec3(holy_nid(3.0), holy_nid(4.0), seed));
	p += (h5 - 0.5) * 200.0;
	vec3 h7 = holy_hs(vec3(seed, holy_nid(7.0), synced_seed));
	vec3 n = vec3(holy_vn(p + vec3(h7.x * 95.0, 0.0, 0.0)),
			holy_vn(p + vec3(0.0, h7.y * 115.0, 0.0)),
			holy_vn(p + vec3(0.0, 0.0, h7.z * 100.0)));
	vec3 d = amp * 100.0 * ((n - 0.5) * 2.0) * phase;
	return holy_p2g(pp + d);
}

// PoE TrailPhase mask (alpha_trailphase_mask): lerp(a * c, sat(a - (1 - c)), er), no outer saturate.
float holy_trail_phase_mask(float a, float c, float er) { return mix(a * c, holy_sat(a - (1.0 - c)), er); }
// PoE alpha_trailwidth_mask: m = 4 (1 - y) y; s = sat(SS(c, st)(m)); a = sat(lerp(a s, a - (1 - s), er)).
float holy_trail_width_mask(float a, float y, float c, float st, float er) {
	float m = 4.0 * (1.0 - y) * y;
	float s = holy_sat(holy_ss(c, st, m));
	return holy_sat(holy_erode(a, s, er));
}
// PoE alpha_traildistance_mask: s = sat(SS(0, 0)(dist / max)); same erosion, saturated.
float holy_trail_dist_mask(float a, float dist, float dmax, float er) {
	float s = holy_sat(holy_ss(0.0, 0.0, dist / dmax));
	return holy_sat(holy_erode(a, s, er));
}
// PoE trail_uvselect, selection 3 (UVStandingNormalized):
//   uv = Rot(r pi, Scroll) * T + Rot(r pi, ((uvn + (0, -.5)) + (skew * y, 0)) * Tile + O + UVOffset)
vec2 holy_trail_uvselect(vec2 uvn, float r, vec2 tile, vec2 scroll, float o, float t) {
	vec2 a = uvn + vec2(0.0, -0.5);
	return holy_rot2(r * HOLY_PI, scroll) * t + holy_rot2(r * HOLY_PI, a * tile + o);
}
// PoE LuminanceAlpha: a = sat(SS(c, s)(a * lum(rgb))).
float holy_lum_alpha(vec4 albedo, float c, float s) { return holy_sat(holy_ss(c, s, albedo.a * holy_luma(albedo.rgb))); }

#endif
