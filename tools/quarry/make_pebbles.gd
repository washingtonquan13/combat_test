extends SceneTree

# Makes the quarry's loose stones: a small set of low meshes from code, drawn by
# the ten thousand. A pebble is a 20-triangle icosahedron, a stone a 24-triangle
# ball; noise pushes the corners about, the underside is pressed flat, and the
# normals are smooth. The look is the material's: the cliffs' scanned rock, laid
# on from three sides.
#
#   godot --path . --headless -s tools/quarry/make_pebbles.gd
#
# Every shape of a kind fills the same box, so a piece can swap shapes where it
# lies. native_ground.gd's LITTER turns them into Terrain3D's mesh assets.
#
# The bake's own loose stones (PIT_STONES: round the pit, on the spoil heaps)
# take a shape each too. They are saved over the bake's meshes, which is where
# terrain.scn looks for them; the bake calls pit_stone() itself.

const OUT := "res://world/goblin_quarry/terrain3d/litter/"
const SHAPES := 4
# low, size: the box each kind fills, in metres, with its origin on the ground.
# scatter_native.py's MESHES reads the heights.
const KINDS := {
	"pebble": {"low": Vector3(-0.0365, 0.0, -0.0608), "size": Vector3(0.0731, 0.0317, 0.1443), "ball": false, "seed": 40},
	"stone": {"low": Vector3(-0.0853, -0.0018, -0.1779), "size": Vector3(0.1665, 0.1424, 0.3185), "ball": true, "seed": 70},
}
# The bake lays its larger stones up to a metre across, where a round one looks
# like dough: flat sides knocked off, and the corners left in the outline.
const BLOCK := {"low": Vector3(-0.0853, -0.0018, -0.1779), "size": Vector3(0.1665, 0.1424, 0.3185), "ball": true, "seed": 90, "chips": 7}
const PIT_STONES := {"rock_09": "pebble", "rock_07": "block"}
const PIT_TILE := 0.9  # repeats of the cliff rock a metre
const ROUGH := 0.34  # how far the noise moves a corner, as a share of the radius
const FLAT := -0.5   # everything under this is pressed level


func _init() -> void:
	for kind: String in KINDS:
		for i in SHAPES:
			var mesh := _shape(KINDS[kind], i)
			var path := OUT + "%s_%d.res" % [kind, i]
			if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
				push_error("can't save %s" % path)
				quit(1)
				return
			print("%s: %d triangles, %s" % [path, mesh.surface_get_array_index_len(0) / 3, mesh.get_aabb()])
	for file: String in PIT_STONES:
		var path := "res://world/goblin_quarry/meshes/%s_0.res" % file
		var mesh := pit_stone(file, (load(path) as Mesh).surface_get_material(0))
		if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("can't save %s" % path)
			quit(1)
			return
		print("%s: %d triangles" % [path, mesh.surface_get_array_index_len(0) / 3])
	quit()


## The low stone that stands in for a scan, in its material.
static func pit_stone(file: String, scan: ShaderMaterial) -> ArrayMesh:
	var mesh := _shape(KINDS.get(PIT_STONES[file], BLOCK), 0)
	var rock: ShaderMaterial = scan.duplicate()
	wear_cliff(rock, PIT_TILE, mesh.get_aabb().size.y)
	mesh.surface_set_material(0, rock)
	return mesh


## Takes the scan out of a stone's material: the quarry's own rock all over.
static func wear_cliff(rock: ShaderMaterial, tile: float, height: float) -> void:
	for p: String in ["albedo_tex", "normal_tex", "arm_tex"]:
		rock.set_shader_parameter(p, null)
	rock.set_shader_parameter("arm_occlusion", false)
	rock.set_shader_parameter("flat_roughness", 0.92)
	rock.set_shader_parameter("scan_mean", 1.0)
	rock.set_shader_parameter("stone_mix", 1.0)
	rock.set_shader_parameter("stone_tile", tile)
	rock.set_shader_parameter("rock_height", height)
	rock.set_shader_parameter("stone_bump", 1.8)


static func _shape(k: Dictionary, which: int) -> ArrayMesh:
	var corners := _ball() if k.ball else _icosahedron()
	var faces := _hull(corners)
	var noise := FastNoiseLite.new()
	noise.seed = k.seed + which
	noise.frequency = 0.9
	var turn := Basis(Vector3(0.3, 1.0, 0.2).normalized(), which * 1.7) * Basis(Vector3.RIGHT, which * 0.9)
	var rng := RandomNumberGenerator.new()
	rng.seed = k.seed + which
	var sides: Array[Plane] = []
	for i in int(k.get("chips", 0)):
		var out := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		sides.append(Plane(out, rng.randf_range(0.55, 0.8)))
	for i in corners.size():
		var p := turn * corners[i]
		p *= 1.0 + noise.get_noise_3dv(p * 1.3) * 2.0 * ROUGH
		for side in sides:
			p -= side.normal * maxf(side.distance_to(p), 0.0)
		p.y = maxf(p.y, FLAT)
		corners[i] = p
	var box := AABB(corners[0], Vector3.ZERO)
	for p in corners:
		box = box.expand(p)
	for i in corners.size():
		corners[i] = k.low + (corners[i] - box.position) / box.size * k.size

	var mid: Vector3 = k.low + k.size * 0.5
	var normals := PackedVector3Array()
	normals.resize(corners.size())
	for f in range(0, faces.size(), 3):
		var n := (corners[faces[f + 2]] - corners[faces[f]]).cross(corners[faces[f + 1]] - corners[faces[f]])
		for j in 3:
			normals[faces[f + j]] += n
	var uvs := PackedVector2Array()
	for i in corners.size():
		normals[i] = normals[i].normalized()
		var d := (corners[i] - mid).normalized()
		uvs.append(Vector2(atan2(d.x, d.z) / TAU + 0.5, d.y * 0.5 + 0.5))
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = corners
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_TEX_UV] = uvs
	a[Mesh.ARRAY_INDEX] = faces
	var st := SurfaceTool.new()
	st.create_from_arrays(a)
	st.generate_tangents()
	return st.commit()


## The triangles round a ball of corners: every three with all the others on one
## side, wound the way Godot draws.
static func _hull(p: PackedVector3Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for a in p.size():
		for b in range(a + 1, p.size()):
			for c in range(b + 1, p.size()):
				var n := (p[b] - p[a]).cross(p[c] - p[a])
				var outward := n if n.dot(p[a]) > 0.0 else -n
				var hull := true
				for q in p.size():
					if q != a and q != b and q != c and outward.dot(p[q] - p[a]) > -1e-5:
						hull = false
						break
				if hull:
					out.append_array([a, c, b] if outward == n else [a, b, c])
	return out


static func _icosahedron() -> PackedVector3Array:
	var g := (1.0 + sqrt(5.0)) / 2.0
	var out := PackedVector3Array()
	for s: float in [-1.0, 1.0]:
		for t: float in [-g, g]:
			for v: Vector3 in [Vector3(0, s, t), Vector3(s, t, 0), Vector3(t, 0, s)]:
				out.append(v.normalized())
	return out


## A cube's corners and the middles of its faces, all on the ball.
static func _ball() -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in 8:
		out.append(Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1).normalized())
	for v: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		out.append(v)
		out.append(-v)
	return out
