class_name CliffMouth
extends Node3D
## A cave mouth in a cliff that is whole. The ground's mesh and collision
## stay as they are; CutoutEffect opens the picture of it (as for a Pit) and
## a few metres of tunnel, made here, show behind. Nobody walks in: it is
## the look of a way out (an ExitOpening's shape, or any).
##
## No lamp out there gets in, for the cliff is whole to them too. What
## daylight there is by the mouth comes from a lamp of its own, as strong as
## the sun or moon is now, that lights nothing else.
##
## Stands on the tunnel's floor in the middle of the mouth, its +Z out of
## the cliff.

## The mouth, in metres: x along the cliff, y up. The edge is broken up on
## top of this.
@export var corners: PackedVector2Array = [Vector2(-3.4, 0), Vector2(3.1, 0), Vector2(3.3, 0.9), Vector2(2.7, 1.9), Vector2(2.2, 2.9), Vector2(1.1, 3.4), Vector2(0.1, 4.0), Vector2(-1.3, 3.8), Vector2(-2.2, 3.0), Vector2(-2.6, 2.1), Vector2(-3.3, 1.4)]
## How far in the tunnel goes, and how far to the side it has bent by then.
@export var deep := 11.0
@export var bend := -4.5
@export var material: ShaderMaterial
## The way out this is the look of: it is outlined along the broken edge.
@export var opening: ExitOpening

const ROUND := 160
const CENTRE := Vector2(0, 1.5) # inside the mouth, all of its edge in sight
const RINGS := 44
## How far off the ground's own heights the drawn surface can be.
const SLACK := 0.35
const BACK := 2.6
## The tunnel's own render layer, for that lamp.
const LOOK := 1 << 8
## How much of the sun's light the ground before the mouth throws into it.
const THROWN := 1.6
const REACH := 9.0
const CELL := 0.2

var _tunnel: MeshInstance3D
var _noise := FastNoiseLite.new()
var _shape := FastNoiseLite.new() # the big bites only
var _ground: Object # Terrain3DData
var _hole := {}
var _lip := PackedFloat32Array() # how far out the tunnel starts, by point of the edge
var _faces := {} # by cell of CELL: how far out the cliff is there
var _cutout: Pit.CutoutEffect # null headless
var _day := SpotLight3D.new()
var _suns: Array[Node] = []


func _ready() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.fractal_octaves = 4
	_noise.frequency = 0.45
	_noise.seed = 7
	_shape.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_shape.fractal_type = FastNoiseLite.FRACTAL_NONE
	_shape.frequency = 0.5
	_shape.seed = 3
	_day.light_cull_mask = LOOK
	_day.light_bake_mode = Light3D.BAKE_DISABLED
	_day.light_volumetric_fog_energy = 0.0
	_day.light_specular = 0.2
	_day.spot_range = REACH
	_day.spot_attenuation = 0.6
	_day.spot_angle = 75.0
	_day.spot_angle_attenuation = 0.6
	add_child(_day, false, INTERNAL_MODE_BACK)
	build()


func _enter_tree() -> void:
	_cutout = Pit.CutoutEffect.shared(get_world_3d())
	_suns.clear()
	if _cutout and not _hole.is_empty():
		_cutout.put(get_instance_id(), _hole)


func _exit_tree() -> void:
	if _cutout:
		_cutout.put(get_instance_id())


func _process(_delta: float) -> void:
	if _cutout:
		_cutout.on(get_viewport().get_camera_3d())
	_follow_the_day()


## The sun or the moon, whichever is stronger, off the ground outside.
func _follow_the_day() -> void:
	if _suns.is_empty():
		_suns = get_tree().root.find_children("*", "DirectionalLight3D", true, false).filter(
			func(sun: Node) -> bool: return sun.get_world_3d() == get_world_3d())
	_day.light_energy = 0.0
	for sun: DirectionalLight3D in _suns:
		if not sun.is_visible_in_tree() or sun.light_negative:
			continue
		var down := maxf(sun.global_basis.z.normalized().y, 0.0)
		var strong := sun.light_energy * down * THROWN
		if strong > _day.light_energy:
			_day.light_energy = strong
			_day.light_color = sun.light_color


func build() -> void:
	for terrain: Node in get_tree().root.find_children("*", "Terrain3D", true, false):
		if terrain.get_world_3d() == get_world_3d():
			_ground = terrain.data
	if _ground == null:
		return
	_faces.clear()
	var edge := _edge()
	_lip = _lips(edge)
	if _tunnel == null:
		_tunnel = MeshInstance3D.new()
		_tunnel.name = "Tunnel"
		_tunnel.layers = 1 | LOOK
		_tunnel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tunnel.transparency = 0.002 # draws it after the hole is open
		add_child(_tunnel)
	_tunnel.mesh = _tunnel_mesh(edge)
	if opening:
		_outline(edge)
	_day.position = Vector3(CENTRE.x, CENTRE.y + 0.5, _face(CENTRE) + 1.5)
	if _cutout:
		# The hole's own up is out of the cliff.
		var at := global_transform * Transform3D(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN), Vector3(0, 0, -6.0))
		_hole = {points = _slab(edge, at.affine_inverse() * global_transform), at = at}
		_cutout.put(get_instance_id(), _hole)


## The broken edge: ROUND points, evenly spread round the corners' outline.
func _edge() -> PackedVector2Array:
	var long := 0.0
	for i in corners.size():
		long += corners[i].distance_to(corners[(i + 1) % corners.size()])
	var plain := PackedVector2Array()
	var i := 0
	var gone := 0.0
	for n in ROUND:
		var want := long * n / ROUND
		while want - gone > corners[i].distance_to(corners[(i + 1) % corners.size()]):
			gone += corners[i].distance_to(corners[(i + 1) % corners.size()])
			i += 1
		plain.append(corners[i].move_toward(corners[(i + 1) % corners.size()], want - gone))
	var edge := PackedVector2Array()
	for n in ROUND:
		# Rounds the corners off, then breaks the rock above the floor.
		var p := Vector2.ZERO
		for k in range(-4, 5):
			p += plain[posmod(n + k, ROUND)] / 9.0
		var out := (p - CENTRE).normalized()
		var rock := smoothstep(0.1, 0.9, p.y)
		p += out * rock * (_shape.get_noise_2d(p.x, p.y + 30.0) * 0.22 + _noise.get_noise_2d(p.x * 3.0, p.y * 3.0) * 0.12)
		p.y = maxf(p.y, 0.0)
		edge.append(p)
	return edge


## How far the tunnel's floor runs out over the cliff's foot, unevenly.
func _apron(x: float) -> float:
	return 0.3 + _shape.get_noise_2d(x * 2.0, 90.0) * 0.25


## How far out (local z) the cliff is at a point of the mouth.
func _face(p: Vector2) -> float:
	var z := 4.0
	while z > -12.0:
		var w := global_transform * Vector3(p.x, p.y, z)
		if _ground.get_height(w) >= w.y + 0.02:
			break
		z -= 0.05
	return z


## The nearest and the furthest out the cliff is round a point of the mouth
## (x: furthest in): its surface is steps and spurs a hand wide.
func _round(p: Vector2) -> Vector2:
	var cell := Vector2i((p / CELL).round())
	var span := Vector2(INF, -INF)
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			var there := cell + Vector2i(dx, dy)
			if not _faces.has(there):
				_faces[there] = _face(Vector2(there.x * CELL, maxf(there.y * CELL, 0.3))) # not the ground before it
			span = Vector2(minf(span.x, _faces[there]), maxf(span.y, _faces[there]))
	return span


## On the cliff itself, but evened out along the floor: the cliff's foot is
## all steps, and neighbours that start metres apart fold the floor.
func _lips(edge: PackedVector2Array) -> PackedFloat32Array:
	const WIDE := 8
	var on := PackedFloat32Array()
	for p in edge:
		on.append(_face(p))
	var lips := PackedFloat32Array()
	for n in ROUND:
		var even := 0.0
		for k in range(-WIDE, WIDE + 1):
			var out := -INF
			for m in range(-WIDE / 2, WIDE / 2 + 1):
				out = maxf(out, on[posmod(n + k + m, ROUND)])
			even += out / (2 * WIDE + 1)
		lips.append(lerpf(on[n], even, smoothstep(1.2, 0.3, edge[n].y)))
	return lips


func _outline(edge: PackedVector2Array) -> void:
	var points := PackedVector3Array()
	var to_opening := opening.global_transform.affine_inverse() * global_transform
	for p in edge:
		points.append(to_opening * Vector3(p.x, p.y, _round(p).y + 0.1))
	opening.take_shape(points, Geometry2D.triangulate_polygon(edge))


func _tunnel_mesh(edge: PackedVector2Array) -> ArrayMesh:
	var points := PackedVector3Array()
	var colours := PackedColorArray()
	var inner := 0.0 # where the rings stand up, all alike
	for z in _lip:
		inner = minf(inner, z)
	for r in RINGS:
		var t := float(r) / (RINGS - 1)
		var into := pow(t, 1.5) * deep
		# Worn back at the lip, then a passage, closing at the end.
		var tight := 1.0 - 0.16 * smoothstep(0.0, 1.0, into) - 0.15 * t
		for n in ROUND:
			var p := edge[n]
			var face := _lip[n]
			var on_floor := smoothstep(0.35, 0.0, p.y)
			var q := Vector2(p.x * tight, p.y * tight)
			# The mouth leans with the cliff; a little way in the rings stand up.
			var z := lerpf(face, inner, smoothstep(0.0, 1.0, t)) - into
			if r == 0:
				z += on_floor * _apron(p.x)
			var at := Vector3(q.x + bend * t * t, q.y - 0.02 * on_floor, z)
			var off := Vector3(p.x, p.y - CENTRE.y, 0).normalized()
			var w := at * 1.0
			var rough := _noise.get_noise_3dv(w * 1.2) * 0.85 + _noise.get_noise_3dv(w * 4.0) * 0.15
			var push := off * rough * smoothstep(0.0, 1.2, into) * smoothstep(-0.1, 1.2, p.y)
			push.y *= smoothstep(0.0, 0.7, p.y) # the floor stays level
			at += push
			points.append(at)
			var open := lerpf(1.0, 0.0, smoothstep(-0.2, 6.5, into))
			colours.append(Color(open, 0.5 - rough * 0.5, 0.0, open))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in points.size():
		st.set_color(colours[k])
		st.add_vertex(points[k])
	for r in RINGS - 1:
		for n in ROUND:
			var a := r * ROUND + n
			var b := r * ROUND + (n + 1) % ROUND
			for k: int in [a, a + ROUND, b, b, a + ROUND, b + ROUND]:
				st.add_index(k)
	# Its end shows round the bend from some sides.
	var end := (RINGS - 1) * ROUND
	for n in range(1, ROUND - 1):
		for k: int in [end, end + n + 1, end + n]:
			st.add_index(k)
	st.generate_normals()
	st.set_material(_late())
	return st.commit()


## The material, on a copy of its shader that writes depth in the late pass.
func _late() -> Material:
	if material == null:
		return null
	var late: ShaderMaterial = material.duplicate()
	var shader := Pit._late_shader(material.shader)
	if shader:
		late.shader = shader
	return late


## The closed slab round the piece of cliff to open: its front SLACK before
## the ground's own surface, its back BACK behind it.
func _slab(edge: PackedVector2Array, to_hole: Transform3D) -> PackedVector3Array:
	const IN := 16
	var middle := CENTRE
	var front: Array[PackedVector3Array] = []
	var back: Array[PackedVector3Array] = []
	for r in IN + 1:
		var f := PackedVector3Array()
		var b := PackedVector3Array()
		for n in ROUND:
			var p := middle.lerp(edge[n], float(r) / IN)
			var span := _round(p)
			# Along the floor it takes the cliff's foot with it.
			var foot := smoothstep(0.35, 0.0, p.y)
			var y := p.y - 0.3 * foot
			f.append(to_hole * Vector3(p.x, y, lerpf(span.y + SLACK, _lip[n] + _apron(p.x), foot if r == IN else 0.0)))
			b.append(to_hole * Vector3(p.x, y, span.x - BACK))
		front.append(f)
		back.append(b)
	var faces := PackedVector3Array()
	for n in ROUND:
		var m := (n + 1) % ROUND
		for r in IN:
			faces.append_array([front[r][n], front[r + 1][n], front[r + 1][m], front[r][n], front[r + 1][m], front[r][m]])
			faces.append_array([back[r][n], back[r + 1][m], back[r + 1][n], back[r][n], back[r][m], back[r + 1][m]])
		faces.append_array([front[IN][n], back[IN][n], back[IN][m], front[IN][n], back[IN][m], front[IN][m]])
	return faces
