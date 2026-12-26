shader_type spatial;
render_mode unshaded, cull_front, depth_draw_always, shadows_disabled;
// Seen by nobody; whatever is drawn after it does not show behind it. Faces outward only: through the mouth it is not there.
void fragment() { ALBEDO = vec3(0.0); ALPHA = 0.0; }
