shader_type spatial;
// The Wall of Fire's dark backing: the same ribbons mixed over the scene,
// so the world seen through the fire is dimmed and the flames stand out.
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, skip_vertex_transform, shadows_disabled, fog_disabled;

#include "res://systems/surface_system/fire_wall_ribbon.gdshaderinc"
