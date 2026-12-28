shader_type spatial;
render_mode unshaded, shadows_disabled;
// The thickness of an underground floor's outer walls (buried_edge.gd), in
// the walls' own paint. UV.x is how far out from the room a point is, in
// metres: solid for `thick`, black by `reach`. No lamp reaches it, so its light is set here.

uniform vec3 paint : source_color = vec3(0.5, 0.5, 0.5);
uniform float thick = 1.0;
uniform float reach = 2.2;
uniform float brightness = 0.3;

void fragment() {
	ALBEDO = paint * brightness * (1.0 - smoothstep(thick, reach, UV.x));
}
