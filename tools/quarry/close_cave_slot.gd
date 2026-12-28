extends SceneTree

# Closes the slot the first bake cut through the north cliff for the spider
# cave's entrance, so the cliff is whole and CliffMouth
# (systems/pit_system/cliff_mouth.gd) can open the picture of it.
#
#   godot --path . --headless -s tools/quarry/close_cave_slot.gd -- --close
#
# At every height the new face runs from the cliff on one side of the slot to
# the cliff on the other, set back in between: the mouth lies in a hollow, not
# on a bulge. Its paint is the cliff's beside it, moved in or out with the
# face; the hollow's floor is painted as the ground in front.
#
# Writes region (-1, -2) alone. Run it ONCE after reshape_native.py,
# repaint_native.gd or sculpt_terrain3d.gd, which put the slot back; on a closed slot it only
# roughens the face a little more.

const DIR := "res://world/goblin_quarry/terrain3d/"
const REGION := Vector2i(-1, -2)
const STEP := 0.25
## The slot's middle, and the sound cliff on either side of it (world x).
const MID := -14.0
const LEFT := -20.0
const RIGHT := -8.0
const FLOOR := 3.5
## The furthest back that is looked at (world z), and how many steps out.
const BACK := -92.0
const DEEP := 85
## The face is worked out in slices this high.
const SLICE := 0.1
const SLICES := 135
## How far the hollow goes in, at its foot and at the cliff's top.
const SET_BACK := 2.2
const SET_BACK_TOP := 1.0

var _data: Object


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not "--close" in OS.get_cmdline_user_args():
		push_error("usage: -- --close")
		quit(1)
		return
	var ground: Node3D = (load(DIR + "quarry_terrain3d.tscn") as PackedScene).instantiate()
	var camera := Camera3D.new()
	root.add_child(camera)
	root.add_child(ground)
	var terrain: Node = ground if ground.is_class("Terrain3D") else ground.find_children("*", "Terrain3D", true, false)[0]
	terrain.call(&"set_camera", camera)
	await process_frame
	await process_frame
	_data = terrain.get(&"data")
	var changes := _changes()
	for one: Dictionary in changes:
		_data.set_height(one.at, one.high)
		_data.set_control(one.at, one.control)
		_data.set_color(one.at, one.colour)
	_data.get_region(REGION).set_modified(true)
	_data.save_region(REGION, DIR.trim_suffix("/"), false)
	print("cave slot: %d points, foot of the hollow at %.2f m" % [changes.size(), _data.get_height(Vector3(MID, 0, -76))])
	ground.queue_free()
	quit()


## Where the cliff's face is (z) at each height, averaged over a metre.
func _face(x: float) -> PackedFloat32Array:
	var face := PackedFloat32Array()
	for i in SLICES:
		var sum := 0.0
		for aside: float in [-0.5, 0.0, 0.5]:
			var z := -72.0
			while z > BACK and _data.get_height(Vector3(x + aside, 0, z)) < FLOOR + 0.05 + i * SLICE:
				z -= 0.1
			sum += z
		face.append(sum / 3.0)
	return face


func _changes() -> Array[Dictionary]:
	var rough := FastNoiseLite.new()
	rough.noise_type = FastNoiseLite.TYPE_SIMPLEX
	rough.frequency = 0.16
	rough.fractal_octaves = 2
	rough.seed = 11
	var left := _face(LEFT)
	var right := _face(RIGHT)
	var changes: Array[Dictionary] = []
	for i in range(1, int((RIGHT - LEFT) / STEP)):
		var x := LEFT + i * STEP
		var aside := absf(x - MID)
		var across := smoothstep(LEFT, RIGHT, x)
		var own := smoothstep(6.0, 4.6, aside) # none of it new at the sides
		var hollow := smoothstep(5.8, 1.5, aside)
		var face := PackedFloat32Array()
		var furthest := INF
		for k in SLICES:
			var line := minf(lerpf(left[k], right[k], across), lerpf(-73.4, -74.8, hollow))
			line -= hollow * lerpf(SET_BACK, SET_BACK_TOP, k * SLICE / 13.0)
			line += rough.get_noise_2d(x * 1.6, k * SLICE * 0.7) * 1.1 * own
			furthest = minf(furthest, line) # it never overhangs
			face.append(furthest)
		for j in DEEP:
			var z := BACK + j * STEP
			var at := Vector3(x, 0, z)
			var was: float = _data.get_height(at)
			var high := _height(face, z, lerpf(_data.get_height(Vector3(LEFT, 0, z)), _data.get_height(Vector3(RIGHT, 0, z)), across))
			high = lerpf(was, high, 1.0 if aside < 4.3 else own)
			high = lerpf(was, high, smoothstep(-72.4, -74.2, z))
			var from := at # whose paint it takes
			if high <= FLOOR + 0.6 and z > -80.0 and z < -73.0 and aside < 5.0:
				from.z = clampf(-143.0 - z, -73.0, -70.0)
			elif absf(high - was) <= 0.05:
				continue
			elif high > FLOOR + 0.6:
				from.x = LEFT - (x - LEFT) * 0.5 if x < MID else RIGHT + (RIGHT - x) * 0.5
				from.z = z + hollow * (1.8 if x < MID else 2.2)
				for more in 24: # the cliff's, never its foot's
					if _data.get_height(from + Vector3(0, 0, 0.75)) >= FLOOR + 2.5:
						break
					from.z -= STEP
			changes.append({at = at, high = high, control = _data.get_control(from), colour = _data.get_color(from)})
	return _rounded(changes)


## The ground's height at `z` behind a face; `rim`: the cliff's top beside it.
func _height(face: PackedFloat32Array, z: float, rim: float) -> float:
	var high := FLOOR
	for k in SLICES:
		if face[k] < z:
			break
		high = FLOOR + 0.05 + k * SLICE
		if k + 1 < SLICES:
			high += SLICE * clampf((face[k] - z) / maxf(face[k] - face[k + 1], 0.001), 0.0, 1.0)
	if high > FLOOR + 0.05 + (SLICES - 3) * SLICE:
		high = maxf(high, rim)
	if z > -86.0 and face[SLICES - 1] < z:
		high = minf(high, maxf(rim + 1.0, FLOOR))
	return high


## Each height evened out with those round it, but for the hollow's floor.
func _rounded(changes: Array[Dictionary]) -> Array[Dictionary]:
	var new := {}
	for one in changes:
		new[_cell(one.at)] = one.high
	for one in changes:
		if one.high <= FLOOR + 0.6:
			continue
		var sum := 0.0
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var cell := _cell(one.at) + Vector2i(dx, dz)
				var there: float = new[cell] if new.has(cell) else _data.get_height(Vector3(cell.x * STEP, 0, cell.y * STEP))
				sum += there * (2 - absi(dx)) * (2 - absi(dz)) / 16.0
		one.high = lerpf(one.high, sum, 0.8)
	return changes


func _cell(at: Vector3) -> Vector2i:
	return Vector2i(roundi(at.x / STEP), roundi(at.z / STEP))
