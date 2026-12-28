// What woven cloth and leather share: the garment's own colour and folds, and a small repeating picture of the material
// itself laid over them (weaves/make_weaves.py). Meshes carry no tangents: directions are worked out from the screen.

uniform sampler2D colour : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D folds : filter_linear_mipmap_anisotropic; // red along the sheet's u, green along its v
uniform sampler2D weave : hint_default_white, filter_linear_mipmap_anisotropic; // red, green: lean; blue: height; alpha: how light the thread is
uniform float weave_repeats = 0.0; // tiles across the sheet; 0 draws none
uniform float weave_depth : hint_range(0.0, 2.0) = 1.0;
uniform float fold_depth : hint_range(0.0, 1.0) = 0.0; // how much folds darken; the mesh's colour says where they are
uniform float thread_contrast : hint_range(0.0, 2.0) = 1.0;

vec3 leaned(vec3 normal, vec3 lean, vec3 point, vec2 uv) {
	vec3 px = dFdx(point); vec3 py = dFdy(point);
	vec2 ux = dFdx(uv); vec2 uy = dFdy(uv);
	float area = ux.x * uy.y - uy.x * ux.y;
	vec3 along_u = (px * uy.y - py * ux.y) * sign(area);
	vec3 along_v = (py * ux.x - px * uy.x) * sign(area);
	if (dot(along_u, along_u) > 0.0 && dot(along_v, along_v) > 0.0) {
		return normalize(normal * lean.z + normalize(along_u) * lean.x + normalize(along_v) * lean.y);
	}
	return normal;
}

// Under 1 in a hollow, a little over 1 on a ridge.
// With MSAA a pixel on the edge of a thin triangle is shaded at a point beyond it, where the mesh's colour is guessed onward
// and can come out far outside 0 to 1. Unclamped, that one pixel shone hundreds of times too bright, and glow spread it.
float fold_shade(float place) {
	float hollow = clamp(place, 0.0, 1.0) * 2.0 - 1.0;
	return 1.0 - fold_depth * (hollow > 0.0 ? hollow : 0.25 * hollow);
}

// Folds with the weave on top of them, both as leans.
vec3 surface_lean(vec2 uv, vec4 near) {
	vec3 lean = texture(folds, uv).xyz * 2.0 - 1.0;
	if (weave_repeats > 0.0) {
		lean.xy += (near.rg * 2.0 - 1.0) * weave_depth;
	}
	return normalize(lean);
}
