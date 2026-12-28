shader_type spatial;
render_mode unshaded, shadows_disabled;
// The tops of a shelter's walls, and the thickness behind its outer ones
// (buried_edge.gd), in the walls' own paint. UV.x is how far out from the
// room a point is, in metres: whole for `thick`, black by `reach`. The light
// is what would spill over from the rooms' lamps if they hung `over` metres
// above the walls (BuriedEdge._light_tops).

uniform vec3 paint : source_color = vec3(0.5, 0.5, 0.5);
uniform float thick = 1.0;
uniform float reach = 2.2;
uniform float brightness = 0.05;
// Of the light, how much is there without a lamp near.
uniform float dimmest = 0.25;
uniform float over = 1.2;
// The wall is cast in blocks this long, parted by a dark joint.
uniform float block = 4.0;
uniform float joint = 0.03;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;

// A wall's own top: where along its z the edge towards the room is, which
// catches the light. 0 = none.
instance uniform float room_side = 0.0;
uniform float lip = 0.05;

uniform int lamps = 0;
uniform vec4 lamp_places[48];
uniform vec4 lamp_colours[48];

varying vec3 place;
varying float deep;

void vertex() {
	deep = VERTEX.z;
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 light = vec3(dimmest);
	for (int i = 0; i < lamps; i++) {
		vec4 lamp = lamp_places[i];
		// Only a lamp under a ceiling as high as this wall.
		if (abs(place.y - lamp.y) > 1.5) {
			continue;
		}
		vec2 off = place.xz - lamp.xz;
		float far = dot(off, off);
		float window = max(1.0 - far / (lamp.w * lamp.w), 0.0);
		light += lamp_colours[i].rgb * window * window * over * 4.0 / (far + over * over);
	}
	vec2 wide = fwidth(place.xz);
	vec2 to_joint = abs(fract(place.xz / block + 0.5) - 0.5) * block;
	vec2 gap = 1.0 - smoothstep(vec2(joint) * 0.5, vec2(joint) * 0.5 + wide, to_joint);
	// Thinner than a pixel, a joint fades instead of flickering.
	gap *= min(vec2(joint) / wide, vec2(1.0));
	float joints = 1.0 - 0.75 * max(gap.x, gap.y);
	float edge = room_side > 0.0 ? smoothstep(room_side - lip - fwidth(deep), room_side - lip, deep) : 0.0;
	float worn = mix(0.8, 1.15, texture(grain, place.xz / 6.0).r);
	ALBEDO = paint * light * brightness * joints * worn * (1.0 + edge) * (1.0 - smoothstep(thick, reach, UV.x));
}
