shader_type spatial;
render_mode cull_disabled;

// A scanned rock set down in the quarry. The scans alone are dark, muddy and
// low in detail once scaled, and look dropped in from somewhere else. So:
//   - the stone's face is the quarry's own rock (the cliffs' texture), laid on
//     from three sides in world space, so it is as sharp on a pebble as on a
//     boulder; the scan gives the larger light and dark and its own relief;
//   - each copy takes its own shade, and a slow drift of colour runs across
//     the valley through all of them;
//   - on grass, moss grows in broken patches on the faces that look up and in
//     the cracks first; in the pit, dust settles there instead;
//   - the foot of the rock fades into the ground's own colour and darkens
//     where the two meet.
// The ground's colour is read from the bake's paint weights and the ground's
// own textures, so the rock follows whatever it sits on.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// G roughness; R occlusion when arm_occlusion is on.
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Below zero: read roughness from arm_tex.
uniform float flat_roughness = -1.0;
uniform bool arm_occlusion = false;

// The quarry's rock, projected from three sides. stone_mix is how much of the
// face it takes over from the scan; cliff_tint multiplies its linear colour.
// It is matched to the cliffs as rendered: cliff_rock's tint in
// tools/quarry/native_ground.gd, less what the painted colour map and macro
// variation take off. Match it again if either changes.
uniform sampler2D stone_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float stone_tile = 0.55;
uniform float stone_mix : hint_range(0.0, 1.0) = 0.75;
uniform vec3 cliff_tint = vec3(0.65, 0.86, 1.04);
uniform float stone_bump : hint_range(0.0, 2.0) = 1.0;
// The scan's mean brightness, so its light and dark can be read as a share.
uniform float scan_mean = 0.12;
uniform vec3 moss_dark : source_color = vec3(0.07, 0.11, 0.04);
uniform vec3 moss_light : source_color = vec3(0.17, 0.25, 0.07);

// The bake's ground: height in metres and paint weights (rock, soil, grass,
// dirt), one texel per mesh cell. ground_rect is x0, z0, 1/width, 1/depth.
uniform sampler2D ground_height : filter_linear, repeat_disable;
uniform sampler2D ground_paint : filter_linear, repeat_disable;
uniform vec4 ground_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform sampler2D soil_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform float soil_tile = 0.30;
uniform float grass_tile = 0.33;
uniform float dirt_tile = 0.36;
// As the ground tints them: forest_soil and packed_earth in native_ground.gd.
uniform vec3 soil_tint = vec3(1.18, 1.36, 1.62);
uniform vec3 dirt_tint = vec3(0.57, 0.82, 1.22);

// How far each copy's shade may stray, and the valley-wide drift.
uniform float copy_variation : hint_range(0.0, 1.0) = 0.16;
uniform float drift_variation : hint_range(0.0, 1.0) = 0.14;
// How much settles on upward faces, and how level a face must be.
uniform float settle_amount : hint_range(0.0, 1.0) = 0.9;
uniform float settle_slope : hint_range(0.0, 1.5) = 0.45;
// The foot: the rock's unscaled height, and the share of it that fades.
uniform float rock_height = 1.0;
uniform float foot_share : hint_range(0.0, 1.0) = 0.12;
uniform float foot_max = 0.22;
uniform float foot_amount : hint_range(0.0, 1.0) = 0.8;
// 0 dry, 1 after rain: set with the ground's (quarry_terrain3d.gd).
global uniform float ground_wetness;

varying vec3 wpos;
varying vec3 wnrm;
varying float copy_seed;
varying float foot;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	copy_seed = hash(MODEL_MATRIX[3].xyz * 7.31);
	foot = clamp(rock_height * length(MODEL_MATRIX[1].xyz) * foot_share, 0.03, foot_max);
}

vec3 unpack(vec2 rg, float depth) {
	vec2 xy = (rg * 2.0 - 1.0) * depth;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.05)));
}

void fragment() {
	vec3 scan = texture(albedo_tex, UV).rgb;
	vec3 arm = texture(arm_tex, UV).rgb;
	float rough = flat_roughness < 0.0 ? arm.g : flat_roughness;
	float occ = arm_occlusion ? arm.r : 1.0;
	vec3 n = normalize(wnrm) * (FRONT_FACING ? 1.0 : -1.0);
	// A capped hole borrows its rim's normals and texture, and both lie about
	// which way the cap looks: where they disagree with the face itself, the
	// face wins and the scan is left out.
	vec3 gn = normalize(cross(dFdx(wpos), dFdy(wpos)));
	gn *= sign(dot(gn, CAMERA_POSITION_WORLD - wpos));
	float capped = 1.0 - smoothstep(0.0, 0.5, dot(gn, n));
	n = normalize(mix(n, gn, capped));

	// The quarry's rock from three sides, weighted to the side each face looks.
	vec3 bw = pow(abs(n), vec3(4.0));
	bw /= bw.x + bw.y + bw.z;
	// Each copy starts somewhere else in the texture.
	vec3 sp = wpos * stone_tile + copy_seed * 17.0;
	vec3 stone = texture(stone_albedo, sp.zy).rgb * bw.x
		+ texture(stone_albedo, sp.xz).rgb * bw.y
		+ texture(stone_albedo, sp.xy).rgb * bw.z;
	vec3 tx = unpack(texture(stone_normal, sp.zy).rg, stone_bump);
	vec3 ty = unpack(texture(stone_normal, sp.xz).rg, stone_bump);
	vec3 tz = unpack(texture(stone_normal, sp.xy).rg, stone_bump);
	tx = vec3(tx.xy + n.zy, tx.z * abs(n.x));
	ty = vec3(ty.xy + n.xz, ty.z * abs(n.y));
	tz = vec3(tz.xy + n.xy, tz.z * abs(n.z));
	vec3 bumped = normalize(vec3(tx.z * sign(n.x), tx.y, tx.x) * bw.x
		+ vec3(ty.x, ty.z * sign(n.y), ty.y) * bw.y
		+ vec3(tz.x, tz.y, tz.z * sign(n.z)) * bw.z);

	// The scan's light and dark, as a share of its mean: its cracks stay dark,
	// its worn faces pale, whatever the stone is coloured.
	float scan_lum = dot(scan, vec3(0.3, 0.55, 0.15));
	float relief = mix(clamp(scan_lum / scan_mean, 0.45, 1.5), 1.0, capped);
	float stone_lum = dot(stone, vec3(0.3, 0.55, 0.15));
	vec3 face = stone * cliff_tint * mix(1.0, relief, 0.7);
	vec3 albedo = mix(scan, face, max(stone_mix, capped));

	// Each copy its own shade, a little warmer or cooler; the drift on top.
	float shade = 1.0 + (copy_seed - 0.5) * 2.0 * copy_variation;
	float warm = (fract(copy_seed * 7.13) - 0.5) * copy_variation;
	float drift = noise(wpos * 0.11) - 0.5;
	float drift2 = noise(wpos * 0.045 + 31.7) - 0.5;
	shade *= 1.0 + drift * 2.0 * drift_variation;
	warm += drift2 * drift_variation;
	albedo *= shade * vec3(1.0 + warm, 1.0, 1.0 - warm);

	// The ground under this point.
	vec2 guv = (wpos.xz - ground_rect.xy) * ground_rect.zw;
	float above = wpos.y - texture(ground_height, guv).r;
	vec4 paint = texture(ground_paint, guv);
	// Bare rock ground reads as dirt: the stone keeps its own face there.
	vec3 w = vec3(paint.g, paint.b, paint.a + paint.r) + 0.001;
	w /= w.x + w.y + w.z;
	vec3 ground = texture(soil_albedo, wpos.xz * soil_tile).rgb * soil_tint * w.x
		+ texture(grass_albedo, wpos.xz * grass_tile).rgb * w.y
		+ texture(dirt_albedo, wpos.xz * dirt_tile).rgb * dirt_tint * w.z;

	// What settles on top. On grass and soil, moss: cushions with a pale
	// crown and a dark edge. In the pit, the floor's dust, finer and paler.
	float grain = noise(wpos * 5.0) * 0.6 + noise(wpos * 17.0) * 0.4;
	float fine = noise(wpos * 43.0) * 0.6 + noise(wpos * 97.0) * 0.4;
	float patches = noise(wpos * 1.1 + 9.0) * 0.6 + noise(wpos * 2.9 + 3.0) * 0.4;
	float green = w.x * 0.7 + w.y;
	// Cracks and pits first: where the stone is darker.
	float pits = 1.0 - clamp(stone_lum * relief * 2.4, 0.0, 1.0);
	// The patches decide; facing up only lets them in.
	float grow = min(bumped.y * 0.6 + n.y * 0.4, 1.0) - 1.0 + smoothstep(0.38, 0.66, patches) + (grain - 0.5) * 0.3 + pits * 0.2;
	// Moss ends at a hard edge; dust thins out.
	float moss = smoothstep(settle_slope, settle_slope + 0.3, grow - (1.0 - green) * 0.5) * settle_amount * green;
	float dusted = smoothstep(0.35, 0.85, n.y + (grain - 0.5) * 0.5 + pits * 0.2) * 0.45 * w.z;
	float crown = smoothstep(settle_slope, settle_slope + 0.6, grow);
	vec3 moss_col = mix(moss_dark, moss_light, clamp(crown * 0.7 + fine * 0.55 - 0.1, 0.0, 1.0));
	vec3 dust = texture(dirt_albedo, wpos.xz * dirt_tile * 2.0).rgb * dirt_tint * 1.1;

	float lift = above + (grain - 0.5) * foot * 0.9;
	float base = (1.0 - smoothstep(0.0, foot, lift)) * foot_amount;

	albedo = mix(albedo, dust, dusted);
	albedo = mix(albedo, moss_col, moss);
	albedo = mix(albedo, ground, base);
	// Where rock meets ground little light gets in.
	float contact = mix(0.78, 1.0, smoothstep(-0.02, foot * 1.6, above));

	float cover = max(max(moss, dusted), base);
	// Wet: what has settled soaks and darkens; bare stone darkens less and shines.
	ALBEDO = albedo * contact * mix(1.0, mix(0.46, 0.36, cover), ground_wetness);
	ROUGHNESS = mix(max(rough, 0.8), 0.97, cover) - mix(0.26, 0.2, cover) * ground_wetness;
	AO = occ * contact;
	NORMAL = normalize(mat3(VIEW_MATRIX) * mix(bumped, n, cover * 0.6));
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = (1.0 - 0.5 * cover) * (1.0 - capped);
}
