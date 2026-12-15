shader_type spatial;
// Body, tongues and hot core of the Wall of Fire: light added to the scene.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, skip_vertex_transform, shadows_disabled, fog_disabled;

#include "res://systems/surface_system/fire_wall_ribbon.gdshaderinc"
