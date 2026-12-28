// Ground on a surface of any slope: walls, roofs, the sides of a hole. It
// blends scanned textures the way Terrain3D's own shader does (a height in
// the texture's alpha decides which one shows, so stones stick out of the
// dirt), but lays them on from three sides, as there is no height map here
// to lay them on from above.
//
// The textures are packed as Terrain3D packs them: albedo with the height in
// alpha, and the normal with the roughness in alpha. The normal's length
// holds the occlusion. So any Terrain3D texture can be used as it is.
//
//	GroundMix mix = ground_mix(world_position, world_normal);
//	if (weight > 0.0) ground_add(mix, albedo_height, normal_rough, tile, tint, weight);
//	ground_done(mix, world_normal);   // albedo, bend, rough, ao

const float GROUND_SHARP = 20.8; // Terrain3D's blend_sharpness at 0.28, as the quarry's

struct GroundMix {
	vec3 at;
	vec3 dx;
	vec3 dy;
	vec3 sides;  // how much each of the three projections counts
	vec3 albedo;
	vec3 bend;   // what the normal maps add to the normal, in world space
	float rough;
	float ao;
	float total;
};

GroundMix ground_mix(vec3 at, vec3 normal) {
	GroundMix mix_;
	mix_.at = at;
	mix_.dx = dFdx(at);
	mix_.dy = dFdy(at);
	vec3 sides = pow(abs(normal), vec3(6.0));
	mix_.sides = sides / (sides.x + sides.y + sides.z);
	mix_.albedo = vec3(0.0);
	mix_.bend = vec3(0.0);
	mix_.rough = 0.0;
	mix_.ao = 0.0;
	mix_.total = 0.0;
	return mix_;
}

void ground_side(sampler2D albedo_height, sampler2D normal_rough, vec2 uv, vec2 dx, vec2 dy, vec3 u, vec3 v,
		float share, inout vec4 ah, inout vec3 bend, inout float rough, inout float ao) {
	if (share < 0.01) {
		return;
	}
	ah += textureGrad(albedo_height, uv, dx, dy) * share;
	vec4 nr = textureGrad(normal_rough, uv, dx, dy);
	vec3 n = nr.xyz * 2.0 - 1.0;
	ao += clamp(length(n) * 2.0 - 1.0, 0.0, 1.0) * share;
	n = normalize(n);
	bend += (u * n.x - v * n.y) * share; // green leans up the picture, which is against V
	rough += nr.a * share;
}

// One texture. `tile`: repeats a metre. `weight`: 0 to 1, before the heights
// have their say.
void ground_add(inout GroundMix mix_, sampler2D albedo_height, sampler2D normal_rough, float tile, vec3 tint, float weight) {
	vec3 p = mix_.at * tile, dx = mix_.dx * tile, dy = mix_.dy * tile;
	vec4 ah = vec4(0.0);
	vec3 bend = vec3(0.0);
	float rough = 0.0, ao = 0.0;
	// On walls V runs down, so what lies on top in the picture is on top here.
	ground_side(albedo_height, normal_rough, vec2(p.z, -p.y), vec2(dx.z, -dx.y), vec2(dy.z, -dy.y), vec3(0, 0, 1), vec3(0, -1, 0), mix_.sides.x, ah, bend, rough, ao);
	ground_side(albedo_height, normal_rough, p.xz, dx.xz, dy.xz, vec3(1, 0, 0), vec3(0, 0, 1), mix_.sides.y, ah, bend, rough, ao);
	ground_side(albedo_height, normal_rough, vec2(p.x, -p.y), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y), vec3(1, 0, 0), vec3(0, -1, 0), mix_.sides.z, ah, bend, rough, ao);
	float counts = exp2(GROUND_SHARP * log2(weight + ah.a)) * weight;
	mix_.albedo += ah.rgb * tint * counts;
	mix_.bend += bend * counts;
	mix_.rough += rough * counts;
	mix_.ao += mix(ao * ao, 1.0, ah.a * ah.a) * counts;
	mix_.total += counts;
}

void ground_done(inout GroundMix mix_) {
	float share = 1.0 / max(mix_.total, 1e-6);
	mix_.albedo *= share;
	mix_.bend *= share;
	mix_.rough *= share;
	mix_.ao *= share;
}

// Slow light and dark over several metres, so a texture's repeats don't
// show: about -1 to 1. Any texture with a height in its alpha will do.
float ground_drift(GroundMix mix_, sampler2D albedo_height, float tile) {
	vec3 p = mix_.at * tile;
	float a = textureLod(albedo_height, vec2(p.z, -p.y), 4.0).a * mix_.sides.x
		+ textureLod(albedo_height, p.xz, 4.0).a * mix_.sides.y
		+ textureLod(albedo_height, vec2(p.x, -p.y), 4.0).a * mix_.sides.z;
	return clamp((a - 0.5) * 3.0, -1.0, 1.0);
}
