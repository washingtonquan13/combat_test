## Procedural rebuilds of the meshes the holy fire beam .pet files use.
## Only derived parameters (radius, segment counts, extents, ring profile)
## come from the PoE .fmt files; no PoE vertex data is copied.
## Built in PoE cm with -Z up, converted to Godot metres via
## (x, y, z) -> (x, -z, y) * 0.01, and made double-sided (both windings).
class_name SorcererBeamMesh
extends RefCounted

const CM := 0.01


static func _g(p: Vector3) -> Vector3:
	return Vector3(p.x, -p.z, p.y) * CM


## grid[r][c] = [pos_poe_cm, uv]; emits quads between rows, both windings.
static func _grid_mesh(grid: Array, wrap_cols: bool = false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in range(grid.size() - 1):
		var a: Array = grid[r]
		var b: Array = grid[r + 1]
		var n: int = a.size() if wrap_cols else a.size() - 1
		for c in range(n):
			var c1: int = (c + 1) % a.size()
			var quad := [a[c], a[c1], b[c1], b[c]]
			for tri in [[0, 1, 2], [0, 2, 3], [0, 2, 1], [0, 3, 2]]:
				for i in tri:
					st.set_uv(quad[i][1])
					st.add_vertex(_g(quad[i][0]))
	st.generate_normals()
	return st.commit()


## lightbeamcenter: open cylinder r 46.66 cm, 16 segments, from z 0 to
## z -254.15 (PoE up); u = angle / 2pi, v 0.005 .. 0.995.
## INFERRED: v 0.005 at z 0.
static func lightbeamcenter() -> ArrayMesh:
	var grid := []
	for ring in 2:
		var row := []
		var z := -254.15 * ring
		var v := lerpf(0.005, 0.995, ring)
		for s in 17:
			var a := TAU * s / 16.0
			row.append([Vector3(cos(a) * 46.66, sin(a) * 46.66, z), Vector2(s / 16.0, v)])
		grid.append(row)
	return _grid_mesh(grid)


## slicehelix: half turn on the y <= 0 side, 10 steps of 18 deg from
## -180 to 0 deg, r 100 cm, rising z -75 .. 75, band width +-7.2 cm along
## z with 3 verts across; v 1 -> 0 along the turn.
static func slicehelix() -> ArrayMesh:
	var grid := []
	for i in 11:
		var t := i / 10.0
		var a := deg_to_rad(-180.0 + 18.0 * i)
		var z := lerpf(-75.0, 75.0, t)
		var row := []
		for j in 3:
			var w := lerpf(-7.2, 7.2, j / 2.0)
			row.append([Vector3(cos(a) * 100.0, sin(a) * 100.0, z + w), Vector2(j / 2.0, 1.0 - t)])
		grid.append(row)
	return _grid_mesh(grid)


## cone_lod1: 20 segments, ring radii at the listed heights, apex up
## (z -100), base ring r 99.18 at z 0; u = angle / 360, v = 0.1 * ring.
static func cone() -> ArrayMesh:
	var radii := [3.18, 7.32, 13.22, 21.39, 31.93, 44.08, 57.26, 71.12, 85.01, 99.18]
	var zs := [-98.77, -95.11, -89.1, -80.9, -70.71, -58.78, -45.4, -30.9, -15.64, 0.0]
	var grid := []
	var apex := []
	for s in 21:
		apex.append([Vector3(0, 0, -100.0), Vector2(s / 20.0, 0.0)])
	grid.append(apex)
	for r in radii.size():
		var row := []
		for s in 21:
			var a := TAU * s / 20.0
			row.append([Vector3(cos(a) * radii[r], sin(a) * radii[r], zs[r]), Vector2(s / 20.0, 0.1 * (r + 1))])
		grid.append(row)
	return _grid_mesh(grid)


## halfsphereTD: r 100 dome, z -100 .. 0 (up), 20 x 5, planar uv.
static func halfsphere() -> ArrayMesh:
	var grid := []
	for ring in 6:
		var el := PI * 0.5 * (1.0 - ring / 5.0)   # 90 deg at the top
		var row := []
		for s in 21:
			var a := TAU * s / 20.0
			var p := Vector3(cos(a) * cos(el), sin(a) * cos(el), -sin(el)) * 100.0
			row.append([p, Vector2(p.x / 200.0 + 0.5, p.y / 200.0 + 0.5)])
		grid.append(row)
	return _grid_mesh(grid)


## ring_lod00_ff: flat ring at z 0, r 92.65 .. 100, 4 rows x 40, planar uv.
static func ring() -> ArrayMesh:
	var grid := []
	for r in 5:
		var rad := lerpf(92.65, 100.0, r / 4.0)
		var row := []
		for s in 41:
			var a := TAU * s / 40.0
			var p := Vector3(cos(a) * rad, sin(a) * rad, 0.0)
			row.append([p, Vector2(p.x / 200.0 + 0.5, p.y / 200.0 + 0.5)])
		grid.append(row)
	return _grid_mesh(grid)


## UV sphere: mp_sphere_lod1 (r 100, 40 x 20), mid_sphere_nds / _td (r 99.051, 32 x 16).
static func sphere(radius: float, segs: int, rings: int) -> ArrayMesh:
	var grid := []
	for ring_i in rings + 1:
		var el := PI * (0.5 - float(ring_i) / rings)
		var row := []
		for s in segs + 1:
			var a := TAU * s / segs
			var p := Vector3(cos(a) * cos(el), sin(a) * cos(el), -sin(el)) * radius
			row.append([p, Vector2(float(s) / segs, float(ring_i) / rings)])
		grid.append(row)
	return _grid_mesh(grid)


static func make(mesh_name: String) -> Mesh:
	match mesh_name:
		"lightbeamcenter":
			return lightbeamcenter()
		"slicehelix":
			return slicehelix()
		"cone":
			return cone()
		"halfsphere":
			return halfsphere()
		"ring":
			return ring()
		"mp_sphere":
			return sphere(100.0, 40, 20)
		"mid_sphere":
			return sphere(99.051, 32, 16)
	# Sprite: 1 m quad in the PoE XZ plane (Godot XY), facing Godot +Z.
	# INFERRED: sprite base size 1 m.
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	return q
