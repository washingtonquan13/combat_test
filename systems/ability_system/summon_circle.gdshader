shader_type spatial;
// A summoning seal projected onto whatever ground is under it. See
// summon_circle.gd. The mesh is a box; each pixel reads the depth buffer to
// find the surface behind it and places the seal by that point's XZ, so the
// seal follows slopes and steps (it fades out `reach` above and below).
// `rune` (baked by tools/vfx/bake_seal_rune.py): red = reveal order,
// green = crisp line shape, blue = wide blur of the shape (dark halo).
// A threshold (`draw`) sweeps the order map so the lines appear centre-out,
// with a hotter lead colour just behind the front. The seal leaves by
// eroding against scrolling caustic noise (`fade`), never by plain opacity.
// Under the glow the same lines are cut into the ground (`carve`): that
// dark groove outlasts the light and then closes the way it opened.
// Every glow has a dark partner: ALPHA darkens the ground under the lines
// (premultiplied blend: ALBEDO adds light, ALPHA removes what is behind).
render_mode unshaded, blend_premul_alpha, depth_draw_never, depth_test_disabled, cull_front, shadows_disabled;

uniform sampler2D rune : filter_linear, repeat_disable;
uniform sampler2D caustic : filter_linear_mipmap, repeat_enable;
// HDR tints: the settled line, and the hot edge of the reveal.
uniform vec3 base_colour = vec3(3.2, 1.4, 0.4);
uniform vec3 lead_colour = vec3(12.0, 8.5, 5.0);
// Reveal 0..1, erosion 0..1.
uniform float draw = 1.0;
uniform float fade = 0.0;
// Bright rings and dark shock rings, each (radius in seal radii, strength).
// [0] runs out at cast, [1] is thrown out when the seal flares.
uniform vec2 rings[2];
uniform vec2 shocks[2];
// Flickering ground glow while the seal charges, 0..1.
uniform float charge = 0.0;
// The groove left cut into the ground: reveal 0..1 (runs back to 0 to close).
uniform float carve = 0.0;
// Brightness of the lines: 1 while charging, spikes at the flare, then 0.
uniform float heat = 1.0;
// Quad size over seal size (room for the ring and the dark halo).
uniform float pad = 1.8;
// Box half-size on XZ (metres) and how far up/down the seal reaches.
uniform float half_size = 2.88;
uniform float reach = 0.6;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

varying flat vec3 origin;

void vertex() {
	origin = MODEL_MATRIX[3].xyz;
}

void fragment() {
	// Hand-drawn: a still, world-anchored wobble and grit.
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
	vec3 local = world - origin;
	vec2 quv = local.xz / (half_size * 2.0) + 0.5;
	float on = step(abs(quv.x - 0.5), 0.5) * step(abs(quv.y - 0.5), 0.5) * (1.0 - smoothstep(reach * 0.6, reach, abs(local.y)));
	// Not on walls: a flat projection smears into streaks down a steep face.
	on *= smoothstep(0.35, 0.6, abs(normalize(cross(dFdx(world), dFdy(world))).y));
	vec2 w = world.xz;
	vec2 wob = vec2(texture(caustic, w * 0.31).r, texture(caustic, w * 0.31 + 0.37).r) - 0.5;
	float grit = texture(caustic, w * 1.7).r;
	vec2 uv = (quv - 0.5) * pad + 0.5 + wob * 0.006;
	vec3 s = texture(rune, uv).rgb * step(abs(uv.x - 0.5), 0.5) * step(abs(uv.y - 0.5), 0.5);
	float r = length(quv - 0.5) * 2.0;

	float since = draw * 1.2 - s.r;
	float shown = smoothstep(0.0, 0.03, since);
	float lead = shown * (1.0 - smoothstep(0.03, 0.2, since));

	// Erosion: two scrolling caustic samples multiplied.
	float n = sqrt(texture(caustic, w * 0.55 + vec2(TIME * 0.03, 0.0)).r * texture(caustic, w * 0.83 - vec2(0.0, TIME * 0.04)).r);
	float cut = fade * 1.15;
	float keep = smoothstep(cut - 0.12, cut, n);
	float burn = keep * (1.0 - smoothstep(cut, cut + 0.1, n)) * step(0.001, fade);

	float line = s.g * shown * keep;
	vec3 glow = base_colour * line * (0.55 + 0.9 * grit) * heat;
	glow += lead_colour * s.g * keep * max(lead, burn * 0.6);
	// Rings that sell the radius: thin and broken into sparkles at cast,
	// wider and boiling at the flare.
	float rs = r * pad;
	float spark = pow(texture(caustic, w * 2.3).r, 3.0) * 3.0;
	float boil = texture(caustic, w * 0.9 + vec2(TIME * 0.5, -TIME * 0.35)).r * 2.2;
	glow += lead_colour * exp(-pow((rs - rings[0].x) / 0.02, 2.0)) * spark * rings[0].y;
	glow += mix(base_colour * 3.0, lead_colour, 0.35) * exp(-pow((rs - rings[1].x) / 0.022, 2.0)) * boil * boil * rings[1].y * 0.6;
	glow += base_colour * exp(-rs * rs * 1.6) * charge * 0.45;

	// Dark partners: halo under the lines, a backdrop disc, shock rings.
	float disc = (1.0 - smoothstep(0.6, 1.0, rs)) * smoothstep(0.0, 0.3, draw) * (1.0 - fade);
	float shock = exp(-pow((rs - shocks[0].x) / 0.16, 2.0)) * shocks[0].y + exp(-pow((rs - shocks[1].x) / 0.2, 2.0)) * shocks[1].y;
	float dark = s.b * shown * keep * 0.95 + disc * 0.5 + shock * 0.6 * (0.6 + 0.8 * texture(caustic, w * 0.5).r);

	// The carve: the ground itself darkened to about half inside the line,
	// with a lit and a shaded lip so it reads as a cut, not a stain.
	float cs = smoothstep(0.0, 0.03, carve * 1.2 - s.r);
	vec2 e = vec2(0.003, 0.0);
	vec2 slope = vec2(texture(rune, uv + e.xy).g - texture(rune, uv - e.xy).g, texture(rune, uv + e.yx).g - texture(rune, uv - e.yx).g);
	float lip = dot(slope, vec2(0.6, 0.8)) * cs * (0.6 + 0.6 * grit);
	float lit = shown * keep;  // the lips only show once the light is off them
	dark += s.g * cs * 0.5 + max(-lip, 0.0) * 0.5 * (1.0 - lit);
	glow += vec3(0.05) * max(lip, 0.0) * (1.0 - lit);

	ALBEDO = glow * on;
	ALPHA = clamp(dark, 0.0, 0.92) * on;
}
