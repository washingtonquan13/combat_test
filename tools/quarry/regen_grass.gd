extends "res://tools/quarry/bake_goblin_quarry.gd"

# Remakes only the quarry's grass, without a rebake: world/goblin_quarry/grass.scn
# and the two grass atlases in world/goblin_quarry/meshes/ (grass_tufts.res,
# meadow_plants.res). It runs the bake's own grass code (_save_grass) on the
# bake's own ground shape, tree plan and walk-in house, so placement is the
# bake's, clump for clump; heights are the Terrain3D ground's own, so grass
# stands on reshaped ground too. terrain.scn instances grass.scn and picks the new
# one up. Terrain, collision, navigation, props and plants stay as baked.
#
# It also writes down the ground as the loose rocks read it, heights and what
# is painted where (meshes/ground_height.res, ground_paint.res), so their feet
# take the colour of the ground they stand on.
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
	_save_rock_ground()
	print("regen_grass in %d ms" % (Time.get_ticks_msec() - t0))
	quit()


## Region location -> its heights. Empty while the bake plans trees and the
## house, which it does on its own shape.
var _heights := {}
## Region location -> its control map.
var _painted := {}

## quarry_rock.gdshader's four grounds (rock, soil, grass, dirt) by texture id,
## the SLOTS of native_ground.gd.
const ROCK_GROUND: Array[int] = [0, 0, 0, 0, 3, 3, 3, 3, 3, 1, 3, 2, 1, 1, 1]


func _load_heights() -> void:
	var dir := OUT + "terrain3d/"
	for f in ResourceLoader.list_directory(dir):
		if f.begins_with("terrain3d") and f.ends_with(".res"):
			var r: Resource = load(dir + f)
			_heights[r.get("location")] = (r.get("height_map") as Image).get_data().to_float32_array()
			_painted[r.get("location")] = (r.get("control_map") as Image).get_data().to_int32_array()


# The same two textures _set_rock_ground makes, one texel per bake cell, from
# the Terrain3D ground. Every rock already points at these files.
func _save_rock_ground() -> void:
	var heights := Image.create(_nx, _nz, false, Image.FORMAT_RF)
	var paint := Image.create(_nx, _nz, false, Image.FORMAT_RGBA8)
	for iz in _nz:
		for ix in _nx:
			var x := X0 + ix * CELL
			var z := Z0 + iz * CELL
			heights.set_pixel(ix, iz, Color(_gy(x, z), 0, 0))
			paint.set_pixel(ix, iz, _rock_paint(roundi(x / TURF_VERTEX), roundi(z / TURF_VERTEX)))
	for pair: Array in [["ground_height", heights], ["ground_paint", paint]]:
		ResourceSaver.save(ImageTexture.create_from_image(pair[1]), OUT + "meshes/%s.res" % pair[0], ResourceSaver.FLAG_COMPRESS)


func _rock_paint(ix: int, iz: int) -> Color:
	var loc := Vector2i(floori(float(ix) / TURF_REGION), floori(float(iz) / TURF_REGION))
	var c := Color(0, 1, 0, 0)
	if _painted.has(loc):
		var bits: int = _painted[loc][(iz - loc.y * TURF_REGION) * TURF_REGION + ix - loc.x * TURF_REGION]
		var over := ((bits >> 14) & 255) / 255.0
		c = Color(0, 0, 0, 0)
		c[ROCK_GROUND[(bits >> 27) & 31]] += 1.0 - over
		c[ROCK_GROUND[(bits >> 22) & 31]] += over
	return c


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
