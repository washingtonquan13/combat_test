shader_type spatial;

// The overworld map's ground (docs/systems/overworld_kit.md): the goblin
// quarry's ground, painted by the generator for the whole map
// (write_dressing in tools/overworld_kit/build_tile_world.py), with every
// road and the scorch round the blasts over it. Built into land.scn by
// tools/overworld_kit/make_tile_dressing.gd.

#define ROAD_MAP
#include "res://world/goblin_quarry/quarry_ground.gdshaderinc"
