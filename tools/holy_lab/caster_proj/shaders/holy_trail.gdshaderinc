// LAB ONLY. Trail inputs (varyings + glue macros) for the holy projectile's
// .trl materials. Needs poe_nodes first and render_mode world_vertex_coords
// (the Trail MeshInstance3D is top_level at identity; VERTEX is world m).
// The trail graph maths lives in tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc (poeg_*).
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

#endif
