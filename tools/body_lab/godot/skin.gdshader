/*
MIT License
Copyright (c) 2025 MatMADNESS

Permission is hereby granted, free of charge, to use, copy, modify, and
distribute this software as permitted under the MIT License.

This Shader is part of the Human Shaders collection by MatMADNESS
and is built upon https://github.com/RustyRoboticsBV/GodotStandardLightShader

Ours: a copy of addons/human_shaders/skin_shader.gdshader, so the addon stays
as its author made it. Five changes, marked "Ours" below: a light's own shine
setting (light_specular) counts, which the original ignores; a skin can take
another colour; thin skin (ears)
glows with the light behind the head; a face creases with its expression; and
stubble grows on it.
*/

shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, sss_mode_skin;

group_uniforms albedo;
uniform vec4 albedo : source_color = vec4(1.);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap, repeat_enable;

group_uniforms roughness;
uniform float roughness : hint_range(0.0, 1.0) = 0.4;
uniform float specular : hint_range(0.0, 1.0, 0.01) = 0.5;
uniform bool double_specularity = true;

uniform sampler2D texture_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;

group_uniforms metallic;
uniform float metallic : hint_range(0.0, 1.0, 0.01);
uniform sampler2D texture_metallic : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 metallic_texture_channel;

group_uniforms normal;
uniform sampler2D texture_normal : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_strength : hint_range(-16.0, 16.0) = 1.0;

group_uniforms micro_detail;
uniform bool use_micro_detail = false;
uniform float micro_detail_scale : hint_range(0.0, 200.0) = 25.0;
uniform float micro_normal_strength : hint_range(-1.0, 1.0) = 0.3;
uniform float micro_ao_strength : hint_range(-1.0, 1.0) = 0.4;
uniform sampler2D texture_micro_detail : hint_roughness_normal, filter_linear_mipmap_anisotropic, repeat_enable;
//uniform float soften_normal : hint_range(0.0, 1.0);

group_uniforms ambient_occlusion;
uniform bool use_ambient_occlusion = false;
uniform sampler2D ambient_occlusion_texture : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform float ao_strength : hint_range(0.0, 2.0) = 0.5;
uniform float ao_block_light : hint_range(0.0, 2.0) = 0.5;

group_uniforms subsurface_scattering;
uniform bool use_subsurface_scattering = true;
uniform bool use_noise = true;
uniform float subsurface_scattering_strength : hint_range(0.0, 1.0, 0.01) = 0.4;
uniform float skin_smoothness : hint_range(0.0, 10.0) = 5.0;
uniform float skin_fallof_smoothness : hint_range(0.7, 2.0, 0.01) = 1.0;
uniform bool tinted_shadow_penumbra = false;
uniform bool old_lightwarp_fallof = false;
uniform sampler2D lightwarp : source_color, filter_linear, repeat_disable;
uniform sampler2D texture_sss_noise : filter_linear, repeat_enable, source_color;


group_uniforms translucency;
uniform bool translucency = false;
uniform float translucency_strength : hint_range(0.0, 2.0, 0.01) = 0.75;
uniform sampler2D texture_translucency : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D texture_translucency_color : source_color, filter_linear, repeat_disable;

// Ours: light through thin skin. An ear shades itself from the very light that
// shines through it, so light() cannot do this; the character's own rig tells
// the skin where its back light stands (CharacterLightRig._shade).
group_uniforms thin_skin;
uniform sampler2D texture_thin : hint_default_black, filter_linear_mipmap;
uniform vec3 thin_colour : source_color = vec3(1.0, 0.32, 0.18);
uniform float thin_strength : hint_range(0.0, 2.0, 0.01) = 0.8;
// Toward the back light, in world space, and its colour times its energy.
instance uniform vec3 back_light_way = vec3(0.0);
instance uniform vec3 back_light = vec3(0.0);

// Ours: the creases an expression makes. Each channel is the height of one
// group (forehead, between the brows, round the eye, smile fold; 0.5 is flat),
// and FaceDriver says how far each is drawn, for either side of the face.
group_uniforms wrinkles;
uniform sampler2D texture_wrinkles : filter_linear_mipmap, repeat_disable;
uniform vec4 wrinkle_strength = vec4(3.0); // of each group
instance uniform vec4 wrinkles_left = vec4(0.0);
instance uniform vec4 wrinkles_right = vec4(0.0);

// Ours: stubble, drawn hair by hair by tools/body_lab/beard/groom.py. r how much a hair covers, g one number for each hair.
// Every head shares its picture coordinates, so one picture fits any face.
group_uniforms stubble;
uniform sampler2D texture_stubble : hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 stubble_window = vec4(0.14, 0.28, 0.72, 0.68); // left, top, width, height of the picture on the face
uniform float stubble_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 stubble_colour : source_color = vec3(0.07, 0.055, 0.05);
uniform vec3 stubble_other : source_color = vec3(0.07, 0.055, 0.05); // what some of the hairs lean to
uniform float stubble_bed : hint_range(0.0, 1.0) = 0.8; // how dark the skin gets under a full beard
uniform float stubble_shade : hint_range(0.0, 1.0) = 0.3; // the hair seen through the skin round it

// Ours: another skin colour (SkinColours). In -log colour, where pigment adds up: how much darker the whole gets, and how far
// that is on the way from light skin to dark, times what each spot does of its own on that way.
group_uniforms skin_colour;
uniform vec3 tone_shift = vec3(0.0);
uniform float tone_lean : hint_range(-1.0, 1.0) = 0.0;
uniform sampler2D texture_tone : hint_default_black, filter_linear_mipmap, repeat_disable; // 0.5 +- 1.5; black is none
const float TONE_RANGE = 3.0;

group_uniforms u_v;
uniform vec3 uv1_scale = vec3(1.);
uniform vec3 uv1_offset = vec3(0.);
uniform vec3 uv2_scale = vec3(1.);
uniform vec3 uv2_offset = vec3(0.);

varying mat3 TBN;
varying vec4 micro_detail;
varying vec3 final_albedo;
varying float final_metallic;
varying float ao;
varying float linear_depth;
varying float smooth_depth;
varying float sss_tex;
varying vec2 crease; // the slope the creases add to the normal map

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
	// Detail UV Layer: UV2
	UV2 = UV2 * uv2_scale.xy + uv2_offset.xy;
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

vec3 normal_blending(vec3 b, vec3 d) {
	return vec3(b.xy + d.xy - 0.5, b.z);
}

vec3 overlay(vec3 base, vec3 blend){
	vec3 limit = step(0.5, base);
	return mix(2.0 * base * blend, 1.0 - 2.0 * (1.0 - base) * (1.0 - blend), limit);
}

vec3 custom_normal(vec3 normal_map){
	normal_map = mix(vec3(0.5,0.5,1.0), normal_map, normal_strength);
	vec3 normal_tangent = vec3(
		normal_map.r * 2.0 - 1.0,  // X-axis (unchanged)
		(1.0 - normal_map.g) * 2.0 - 1.0,  // Y-axis (inverted)
		1   // Z-axis (solid blue)
		);
	return normalize(TBN * normal_tangent);
}

float ScreenSpaceDither12(vec2 vScreenPos, float time){
	float vDither = dot( vec2( 171.0, 231.0 ), vScreenPos.xy + time); 
	return fract(vDither / 53.2);
}
void fragment() {
	vec2 base_uv = UV;
	TBN = mat3(TANGENT, -BINORMAL, NORMAL);

	//Raw depth value:
	float depth_raw = FRAGCOORD.z;

	//Convert to linear:
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;

	// reverse
	linear_depth = clamp(1. + (view.z / 8.0), 0., 1.); // combat_test: was 1.0, which faded scattering out one metre from the camera
	smooth_depth = smoothstep(0.0, 0.6, linear_depth);

	sss_tex = texture(texture_translucency, base_uv).b;

	//float fresnel = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0 );

	micro_detail = texture(texture_micro_detail, base_uv * micro_detail_scale);
	ao = texture(texture_normal, base_uv).b;
	ao *= texture(ambient_occlusion_texture, base_uv).r;

	float micro_overlay = mix(0.5, micro_detail.b, micro_ao_strength * 2.);
	vec4 albedo_tex = texture(texture_albedo, base_uv);
	if (tone_shift != vec3(0.0)){
		vec4 way = texture(texture_tone, base_uv);
		vec3 own_way = dot(way.rgb, vec3(1.0)) > 0.01 ? (way.rgb - 0.5) * TONE_RANGE : vec3(0.0);
		albedo_tex.rgb = min(albedo_tex.rgb * exp(-tone_shift - own_way * tone_lean), vec3(0.95));
	}
	if (use_micro_detail){
		albedo_tex = vec4(overlay(albedo_tex.rgb, vec3(micro_overlay)), albedo_tex.w);
	}

	final_albedo = albedo.rgb * albedo_tex.rgb;

	// Ours: creases, drawn as far as the expression goes.
	crease = vec2(0.0);
	vec4 drawn = mix(wrinkles_right, wrinkles_left, smoothstep(0.48, 0.52, base_uv.x)) * wrinkle_strength;
	if (dot(drawn, vec4(1.0)) > 0.001){
		vec2 texel = 1.0 / vec2(textureSize(texture_wrinkles, 0));
		float here = dot(texture(texture_wrinkles, base_uv) - 0.5, drawn);
		crease = vec2(here - dot(texture(texture_wrinkles, base_uv + vec2(texel.x, 0.0)) - 0.5, drawn),
				dot(texture(texture_wrinkles, base_uv + vec2(0.0, texel.y)) - 0.5, drawn) - here);
		final_albedo *= 1.0 + vec3(0.35, 0.5, 0.55) * clamp(here, -0.6, 0.0);
	}

	// Ours: stubble. Finer than a pixel from afar, it comes out as the shade its hairs add up to.
	float bristle = 0.0;
	vec2 bristle_slope = vec2(0.0);
	if (stubble_amount > 0.0){
		vec2 at = (base_uv - stubble_window.xy) / stubble_window.zw;
		vec3 hair = texture(texture_stubble, at).rgb; // b: how closed the beard over this skin is
		vec2 texel = 1.0 / vec2(textureSize(texture_stubble, 0));
		float under = textureLod(texture_stubble, at, 4.5).r;
		bristle_slope = vec2(texture(texture_stubble, at + vec2(texel.x, 0.0)).r - hair.r, hair.r - texture(texture_stubble, at + vec2(0.0, texel.y)).r);
		bristle = hair.r * stubble_amount;
		vec3 colour = mix(stubble_colour, stubble_other, smoothstep(0.45, 0.95, hair.g)) * mix(0.7, 1.3, fract(hair.g * 7.0));
		final_albedo *= mix(vec3(1.0), vec3(0.50, 0.55, 0.60), clamp(under * 5.0, 0.0, 1.0) * stubble_shade * stubble_amount);
		final_albedo = mix(final_albedo, final_albedo * 0.05 + stubble_colour * 0.45, hair.b * stubble_bed * stubble_amount);
		final_albedo = mix(final_albedo, colour, bristle);
	}

	float metallic_tex = dot(texture(texture_metallic, base_uv), metallic_texture_channel);
	final_metallic = metallic_tex * metallic;
	ALBEDO = final_albedo * (1.0 - final_metallic);


	//METALLIC = metallic_tex * metallic;

	//float spec = max(dot(NORMAL, LIGHT_VERTEX * LIGHT_VERTEX), 0.0);

	//ALBEDO = vec3(1.);
	SPECULAR = clamp(specular, 0.,1.);
	if (use_ambient_occlusion){
		SPECULAR *= ao;
	}

	vec4 roughness_texture_channel = vec4(0.0, 1.0, 0.0, 0.0);
	float roughness_tex = dot(texture(texture_roughness, base_uv), roughness_texture_channel);
	ROUGHNESS = clamp(mix(roughness_tex * roughness, 0.75, bristle), 0.,1.);

	// Normal Map: Enabled
	vec3 micro_normal = mix(vec3(.5,.5,1.), vec3(micro_detail.xy, 1.), micro_normal_strength);

	//Normal Map (For Specular):
	vec3 normal_final = texture(texture_normal, base_uv).rgb;
	normal_final = normal_blending(normal_final, micro_normal);
	normal_final.xy += crease + bristle_slope * 0.35 * stubble_amount;
	NORMAL_MAP = normal_final;
	NORMAL_MAP_DEPTH = normal_strength;

	// Ambient Occlusion
	if (use_ambient_occlusion){
		AO = ao * ao_strength + (1.-ao_strength);// * smoothstep(0.,1., micro_detail.z * 1.6);
		AO_LIGHT_AFFECT = 0.0;
	}

	// Ours: the light behind an ear, reddened on its way through.
	float thin = texture(texture_thin, base_uv).r * thin_strength;
	if (thin > 0.0){
		vec3 way = (VIEW_MATRIX * vec4(back_light_way, 0.0)).xyz;
		EMISSION = final_albedo * thin_colour * back_light * thin * clamp(0.3 - 0.7 * dot(NORMAL, way), 0.0, 1.0);
	}

	// Subsurface Scattering: Enabled
	if (use_subsurface_scattering){
		if (smooth_depth > 0.){
			float sss_strength_value = subsurface_scattering_strength * 2.0;
			if (translucency){
				sss_strength_value += (sss_tex * 2.);
			}
			if (use_noise){
				vec2 ts = vec2(textureSize(texture_sss_noise, 0)) * 0.85;
				vec2 dither_uv = mod(FRAGCOORD.xy, ts) / ts + (TIME * 2.5);
				vec2 tiling_screen_uv = FRAGCOORD.xy / (0.64 * -1.);
				float noise = 3.* texture(texture_sss_noise, dither_uv).r;// + vec2(1000. * TIME)).r;
				//noise = 2.0 * ScreenSpaceDither12(FRAGCOORD.xy, TIME * .50);
				sss_strength_value *= noise;
				//ALBEDO = vec3(noise);
			}
			SSS_STRENGTH = sss_strength_value * texture(ambient_occlusion_texture, base_uv).r * smooth_depth * (1.0 - bristle);
		}
		//ALBEDO = vec3(smooth_depth);
		//float sss_depth = 1. - pow(clamp(world_camera.z,0.,1.), 0.5);
	}

}
float DistributionGGX(float cos_theta_m, float alpha){
	float alpha2 = alpha * alpha;
	float d = 1.0 + (alpha2 - 1.0) * cos_theta_m * cos_theta_m;
	return alpha2 / (PI * d * d);
}

float GeometryGGX(float NdotL, float NdotV, float alpha){
	return 0.5 / mix(2.0 * NdotL * NdotV, NdotL + NdotV, alpha);
}

vec3 SchlickBaseReflectivity(){
	float dielectric = 0.04 * specular * specular;
	return mix(vec3(dielectric), final_albedo, vec3(final_metallic));
}

float SchlickFresnel(float u){
	float m = 1.0 - u;
	float m2 = m * m;
	return m2 * m2 * m;
}

void light()
{
	// Calculate some vectors.
	vec3 lightColor = LIGHT_COLOR / PI;

	vec3 half = normalize(VIEW + LIGHT);

	float NdotL = max(dot(NORMAL, LIGHT), 0.0);
	float NdotV = max(dot(NORMAL, VIEW), 0.0);
	float NdotH = max(dot(NORMAL, half), 0.0);
	float LdotH = max(dot(LIGHT, half), 0.0);

	// Diffuse light (Lambert):
	//DIFFUSE_LIGHT += clamp(dot(mix(DIFFUSE_NORMAL, NORMAL, 0.3), LIGHT),0.,1.) * ATTENUATION * lightColor;

	//Custom wrapped diffuse:
	float wrap = 0.5;
	vec3 diff_light;
	float normal_depth = max((1.5-linear_depth), 1.);
	//normal_depth = 1.;

	if (!old_lightwarp_fallof){ //Better SSS aproximation:

		//Calculate custom normal:
		float s = skin_smoothness;
		vec3 dn_r = custom_normal(textureLod(texture_normal, UV, (1.*s) * normal_depth).rgb);
		vec3 dn_g = custom_normal(textureLod(texture_normal, UV, (0.8*s) * normal_depth).rgb);
		vec3 dn_b = custom_normal(textureLod(texture_normal, UV, (0.7*s) * normal_depth).rgb);
		
		// Ours: red light spreads furthest under the skin, so it softens a crease most.
		dn_r = normalize(dn_r + TBN * vec3(crease.x, -crease.y, 0.0) * 0.6);
		dn_g = normalize(dn_g + TBN * vec3(crease.x, -crease.y, 0.0) * 1.2);
		dn_b = normalize(dn_b + TBN * vec3(crease.x, -crease.y, 0.0) * 1.4);

		//Include micro normals in the mix:
		vec3 m_normal = texture(texture_micro_detail, UV * micro_detail_scale).rgb;
		m_normal = mix(vec3(.5,.5,1.), vec3(m_normal.xy, 1.), micro_normal_strength);
		
		dn_g = normal_blending(dn_g, m_normal);
		dn_b = normal_blending(dn_b, m_normal);
		////
		
		float sf = skin_fallof_smoothness;
		
		float wrapped_r = smoothstep(0.4 /sf, 1.2 *sf, dot(dn_r, LIGHT) * wrap + (1.0-wrap));
		float wrapped_g = smoothstep(0.425 /sf, 1.2 *sf, dot(dn_g, LIGHT) * wrap + (1.0-wrap));
		float wrapped_b = smoothstep(0.44 /sf, 1.2 *sf, dot(dn_b, LIGHT) * wrap + (1.0-wrap));
		vec3 wrapped_rgb = vec3(wrapped_r, wrapped_g, wrapped_b);
		if (use_ambient_occlusion){
			wrapped_rgb *= (ao * ao_block_light + (1.-ao_block_light));
		}

		diff_light = wrapped_rgb;
	}
	else{ //Lightwarp technique:
		vec3 diff_normal_map = mix(
			textureLod(texture_normal, UV, 6. * normal_depth).rgb,
			textureLod(texture_normal, UV, 3. * normal_depth).rgb,
			.2);
		vec3 diff_normal = custom_normal(diff_normal_map);

		float wrapped = pow(dot(diff_normal, LIGHT) * wrap + (1.0-wrap), 2.0);
		vec3 lw = texture(lightwarp, vec2(wrapped, 0.0)).rgb;
		if (use_ambient_occlusion){
			lw = texture(lightwarp, vec2(wrapped * (ao * ao_block_light + (1.-ao_block_light)), 0.0)).rgb;
		}
		diff_light = lw;
	}

	//Tint shadow penumbra:
	vec3 att = overlay(min(vec3(ATTENUATION), 1.), vec3(1.2,.8,.6)) * max(ATTENUATION, 0.5);
	if (tinted_shadow_penumbra){att = att;} else{att = vec3(ATTENUATION);}

	DIFFUSE_LIGHT += diff_light * att * lightColor;

	if (translucency){
		float translucency_dot = dot(VIEW,-(LIGHT + NORMAL * .4));
		vec2 t_col_coord = vec2(sss_tex * translucency_dot * translucency_strength, 0.0);
		vec3 t_color = texture(texture_translucency_color, t_col_coord).rgb;
		vec3 translucent = max(translucency_dot * t_color, 0.0) * lightColor;
		//translucency *= max(translucency_strength, 1.);

		DIFFUSE_LIGHT += translucent;
	}

	vec3 f0 = SchlickBaseReflectivity();
	float LdotH5 = SchlickFresnel(LdotH);
	float f90 = clamp(50.0 * f0.g, 0.0, 1.0);
	vec3 F = f0 + (f90 - f0) * LdotH5;

	// Specular light (Schlick-GGX).
	float ggxAlpha = ROUGHNESS * ROUGHNESS;
	float D = DistributionGGX(NdotH, ggxAlpha);
	float G = GeometryGGX(NdotL, NdotV, ggxAlpha);

	vec3 specularBRDF = max(NdotL * D * G * F, 0.0);
	if (double_specularity){
		float D2 = DistributionGGX(NdotH, ggxAlpha + .3);
		float G2 = GeometryGGX(NdotL, NdotV, ggxAlpha + .3);

		vec3 specularBRDF2 = max(NdotL * D2 * G2 * F, 0.0);
		specularBRDF = mix(specularBRDF2, specularBRDF, .6) * 2.;
	}
	// Ours: a light's own shine setting counts (light_specular). Never above 1,
	// so the eye light, whose setting is for the eyes, does not grease the skin.
	SPECULAR_LIGHT += specularBRDF * LIGHT_COLOR * ATTENUATION * min(SPECULAR_AMOUNT, 1.0);
	if (use_ambient_occlusion){
		SPECULAR_LIGHT *= ao * ao_block_light + (1.-ao_block_light);
	}
}
