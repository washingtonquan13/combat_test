// Shared layers for noise-driven effects (fire first; lightning and curses
// later). Each function is one small step; an effect's shader calls the
// ones it needs, in order. Technique notes: reports/ PoE2 VFX study.

// Pushes uv about by a noise sample, so straight scrolling noise swirls.
vec2 vfx_wobble(sampler2D noise, vec2 uv, vec2 scroll, float strength) {
	vec2 n = vec2(texture(noise, uv + scroll).r, texture(noise, uv * 1.31 + scroll.yx + 0.37).r);
	return uv + (n - 0.5) * strength;
}

// Eats a mask away from its weakest parts first. erosion 0 leaves it
// whole, 1 leaves nothing; softness is the width of the eaten edge.
float vfx_erode(float mask, float erosion, float softness) {
	return clamp((mask - erosion) / max(softness, 0.0001), 0.0, 1.0);
}

// Cuts noise by a shape gradient: where the shape is weak only the
// strongest noise survives, so edges come out ragged, never airbrushed.
float vfx_erode_by(float noise, float shape, float amount) {
	return clamp(noise - (1.0 - shape) * amount, 0.0, 1.0);
}

// Brightness to colour: the brightest parts go white-hot, the weakest
// fall off through tint's strong channels. gain is the HDR lift.
vec3 vfx_heat_colour(float mask, vec3 tint, vec3 gain) {
	return pow(vec3(mask), 1.0 / tint) * gain;
}

// Fire ramp, heat 0..1: deep red, saturated orange, amber, then a
// yellow-white only at the very top. Linear HDR, before exposure.
vec3 vfx_fire_ramp(float heat) {
	float h = clamp(heat, 0.0, 1.0);
	vec3 deep = vec3(0.25, 0.02, 0.003);
	vec3 orange = vec3(1.0, 0.16, 0.012);
	vec3 amber = vec3(1.4, 0.42, 0.05);
	vec3 white = vec3(2.0, 1.3, 0.55);
	vec3 c = mix(deep, orange, smoothstep(0.0, 0.4, h));
	c = mix(c, amber, smoothstep(0.4, 0.78, h));
	return mix(c, white, smoothstep(0.78, 1.0, h));
}

// 0 where the surface meets solid geometry behind it, 1 a distance clear.
float vfx_soft_depth(sampler2D depth, vec2 screen_uv, mat4 inv_projection, float view_z, float distance) {
	float d = texture(depth, screen_uv).r;
	vec4 p = inv_projection * vec4(screen_uv * 2.0 - 1.0, d, 1.0);
	return clamp((-p.z / p.w + view_z) / distance, 0.0, 1.0);
}

float vfx_hash(float n) {
	return fract(sin(n * 127.1 + 31.7) * 43758.5453);
}
