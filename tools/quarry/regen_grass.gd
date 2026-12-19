extends "res://tools/quarry/bake_goblin_quarry.gd"

# Remakes only the quarry's grass, without a rebake: world/goblin_quarry/grass.scn
# and the two grass atlases in world/goblin_quarry/meshes/ (grass_tufts.res,
# meadow_plants.res). It runs the bake's own grass code (_save_grass) on the
# bake's own ground shape, tree plan and walk-in house, so placement is the
# bake's, clump for clump; heights are the Terrain3D ground's own, so grass
# stands on reshaped ground too. terrain.scn instances grass.scn and picks the new
# one up. Terrain, collision, navigation, props and plants stay as baked.
#
#   godot --path . -s tools/quarry/regen_grass.gd
#
# Run it windowed: headless Godot saves every MultiMesh transform as zero.


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Run regen_grass.gd windowed: headless Godot saves every MultiMesh transform as zero.")
		quit(1)
		return
	var t0 := Time.get_ticks_msec()
	_shape()
	_plan_trees()
	_walk_in_house(load("res://tools/quarry/prop_gen.gd").new())
	_load_heights()
	_save_grass()
	print("regen_grass in %d ms" % (Time.get_ticks_msec() - t0))
	quit()


## Region location -> its heights. Empty while the bake plans trees and the
## house, which it does on its own shape.
var _heights := {}


func _load_heights() -> void:
	var dir := OUT + "terrain3d/"
	for f in ResourceLoader.list_directory(dir):
		if f.begins_with("terrain3d") and f.ends_with(".res"):
			var r: Resource = load(dir + f)
			_heights[r.get("location")] = (r.get("height_map") as Image).get_data().to_float32_array()


func _gy(x: float, z: float) -> float:
	if _heights.is_empty():
		return super(x, z)
	var fx := x / TURF_VERTEX
	var fz := z / TURF_VERTEX
	var ix := floori(fx)
	var iz := floori(fz)
	var top := lerpf(_vertex_y(ix, iz), _vertex_y(ix + 1, iz), fx - ix)
	var low := lerpf(_vertex_y(ix, iz + 1), _vertex_y(ix + 1, iz + 1), fx - ix)
	return lerpf(top, low, fz - iz)


func _vertex_y(ix: int, iz: int) -> float:
	var loc := Vector2i(floori(float(ix) / TURF_REGION), floori(float(iz) / TURF_REGION))
	if not _heights.has(loc):
		return 0.0
	return _heights[loc][(iz - loc.y * TURF_REGION) * TURF_REGION + ix - loc.x * TURF_REGION]
