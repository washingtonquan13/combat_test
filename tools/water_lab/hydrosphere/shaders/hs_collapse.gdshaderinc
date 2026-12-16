// Collapse_UVs: the centre of the sprite is scaled by a factor driven by vertex alpha.
// w = SmoothStep(1, 0.725, 1 - r) is strong only near the centre; uv is then scaled by OffsetScale.
vec2 collapse_uvs(vec2 uv, float alpha, float v_at0, float v_at1, float offset_scale) {
	float s = mix(v_at0, v_at1, clamp(alpha, 0.0, 1.0));
	vec2 c = uv - 0.5;
	float w = clamp(poe_ss(1.0, 0.725, clamp(1.0 - length(c * 2.0), 0.0, 1.0)), 0.0, 1.0);
	vec2 scaled = c * s;
	vec2 o = mix(c, scaled, w);
	return o / offset_scale + 0.5;
}
