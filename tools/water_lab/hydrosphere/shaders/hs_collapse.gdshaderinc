// PoE General/UVs/Collapse_UVs.fxgraph. Defaults: Alpha Range (0, 1), Collapse Field (1, 0.725),
// Masking Smoothstep (0.625, 0.935), Collapse Bias 1, Saturate Alpha Range off, Use Constant Intensity off.
// Needs pet_sprite.gdshaderinc (poe_ss, poe_fit, poe_luma via poe_nodes; pet_pow, pet_scale_uv_maya) included first.

// PoE: OneMinus(Length3(uv - 0.5)), uv = the incoming UV of the UVSetup stage. The same value feeds the
// Texturing_Init albedo mask. INFERRED: Length3 of a float2 pads z with 0, so this is the 2D length.
float collapse_field(vec2 uv_in) {
	return 1.0 - length(uv_in - 0.5);
}

// UVSetup part.
// PoE: w = sat(SS(1, 0.725)(sat(1 x (1 - r))));
//      s = FitRangeFromInput(vc.a; 0..1 -> Values Over Alpha) x Collapse Bias 1 (not saturated);
//      l = lerp(uv, ScaleUVMaya(uv, s, pivot (0.5, 0.5)), w);
//      uv' = ScaleUVMaya(l, Offset Scale, pivot (0.5, 0.5)) - the offset scale MULTIPLIES about the centre.
vec2 collapse_uvs(vec2 uv, float alpha, float v_at0, float v_at1, float offset_scale) {
	float w = clamp(poe_ss(1.0, 0.725, clamp(1.0 * collapse_field(uv), 0.0, 1.0)), 0.0, 1.0);
	float s = poe_fit(alpha, 0.0, 1.0, v_at0, v_at1) * 1.0;
	vec2 l = mix(uv, pet_scale_uv_maya(uv, vec2(s), vec2(0.5)), w);
	return pet_scale_uv_maya(l, vec2(offset_scale), vec2(0.5));
}

// Texturing_Init part (alpha untouched).
// PoE: rgb = lerp(0, Power(Luminance(rgb), clamp(FitRange(Offset Scale; 0..1 -> 1.25..1), 1, 1.25)),
//                 sat(SS(0.625, 0.935)(1 - r))).
// `field` = collapse_field() of the pre-collapse UV.
vec3 collapse_albedo(vec3 rgb, float field, float offset_scale) {
	float e = clamp(poe_fit(offset_scale, 0.0, 1.0, 1.25, 1.0), 1.0, 1.25);
	float m = clamp(poe_ss(0.625, 0.935, field), 0.0, 1.0);
	return mix(vec3(0.0), vec3(pet_pow(poe_luma(rgb), e)), m);
}
