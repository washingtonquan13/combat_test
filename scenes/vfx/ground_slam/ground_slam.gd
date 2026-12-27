class_name GroundSlam
extends Node3D
## A heavy blow on the ground: the floor breaks in a ring that opens outward
## in about half a second, stands, then closes to hairlines and is gone at 4 s.
## Round it go thrown pieces of the floor, dust, sparks, a shockwave, a kick
## of the view and a short blur.
##
## Put it down on the ground and it plays by itself, then frees itself: it is
## only a picture and moves nothing in the game. SpawnParticleStep can spawn it
## (it reads ability_radius), or GroundSlam.at().
##
## Everything runs off one clock, `age`. Cracks, dust, sparks, ring and blur
## are worked out in their shaders from it; only the thrown pieces are flown
## here, because they land on the ground that is really there.

const LIFE := 4.2
## The cracks: when they come, how long the front takes to run out, when they
## start to close and when they are shut (seconds after the blow).
const CRACKS_AT := 0.05
const OPEN_SECONDS := 0.485
const CLOSE_AT := 2.2
const SHUT_AT := 4.0
## How far above and below the ground plane the cracks still land.
const REACH := 0.7
const RING_SECONDS := 0.3
const BLUR_SECONDS := 0.5
const SHAKE_SECONDS := 0.32
## Past this many metres from the camera the kick is felt less, as 1 / distance.
const SHAKE_FULL_WITHIN := 16.0

const CRACK := preload("res://scenes/vfx/ground_slam/slam_crack.gdshader")
const CHUNK := preload("res://scenes/vfx/ground_slam/slam_chunk.gdshader")
const DUST := preload("res://scenes/vfx/ground_slam/slam_dust.gdshader")
const SPARK := preload("res://scenes/vfx/ground_slam/slam_spark.gdshader")
const RING := preload("res://scenes/vfx/ground_slam/slam_ring.gdshader")
const BLUR := preload("res://scenes/vfx/ground_slam/slam_blur.gdshader")
const PLATES := preload("res://assets/vfx/ground_slam/plates.res")
const GRAVEL := preload("res://assets/vfx/ground_slam/gravel.res")
const ROCK := preload("res://assets/vfx/ground_slam/rock.res")
const PUFF := preload("res://assets/vfx/ground_slam/puff.res")

## Metres the cracks reach. SpawnParticleStep sets it from the ability.
@export var ability_radius: float = 3.9
## Kick of the view, metres at the blow; 0 turns it off.
@export_range(0.0, 0.3, 0.005) var shake: float = 0.07
## Blur at the blow; 0 turns it off.
@export_range(0.0, 2.0, 0.05) var blur: float = 1.0
## Warm light in the cracks in the first second.
@export_range(0.0, 3.0, 0.05) var glow: float = 1.0
## The middle broken through (a charged blow) rather than a ring round it.
@export var broken_centre: bool = false
@export var chunks: int = 64
@export var pebbles: int = 32
## Used where the floor's own picture cannot be found.
@export var plain_ground: Color = Color(0.36, 0.31, 0.26)

static var _slab: ArrayMesh
## Area -> its directional lights.
static var _suns: Dictionary[int, Array] = {}

var age: float = 0.0

var _playing := false
var _rng := RandomNumberGenerator.new()
var _materials: Dictionary[StringName, ShaderMaterial] = {}
var _blur_ball: MeshInstance3D
var _pieces: MultiMesh
var _flights: Array[Flight] = []
## The offset this slam has put on the camera, taken back as it changes.
var _kick := Vector2.ZERO
var _kicked: Camera3D


## One thrown piece of ground.
class Flight:
	var size: Vector3
	var place: Vector3
	var speed: Vector3
	var turn: Quaternion
	var axis: Vector3
	var spin: float
	var life: float
	var custom: Color
	var resting := false


## Plays a slam at a point of a world.
static func at(world: Node, point: Vector3, radius: float = 3.9) -> GroundSlam:
	var slam: GroundSlam = load("res://scenes/vfx/ground_slam/ground_slam.tscn").instantiate()
	slam.ability_radius = radius
	world.add_child(slam)
	slam.global_position = point
	return slam


func _ready() -> void:
	# Deferred: whoever spawns it places it only after adding it.
	_play.call_deferred()


func _play() -> void:
	_rng.randomize()
	scale = Vector3.ONE
	_lie_on_ground()
	var floor_look := _floor_look()
	_add_cracks()
	_add_air()
	_add_dust(floor_look)
	_add_sparks()
	_add_pieces(floor_look)
	Wind.blast(get_world_3d(), global_position, ability_radius * 0.7)
	_playing = true
	_show()


func _process(delta: float) -> void:
	if not _playing:
		return
	age += delta
	_fly(delta)
	_show()
	if age >= LIFE:
		queue_free()


func _exit_tree() -> void:
	_kick_view(Vector2.ZERO)


## Everything the clock drives but the thrown pieces.
func _show() -> void:
	var t := age - CRACKS_AT
	var open := clampf(t / OPEN_SECONDS, 0.0, 1.0)
	_tell(&"crack", &"age", t)
	_tell(&"crack", &"open", lerpf(0.42, 1.0, 1.0 - pow(1.0 - open, 2.5)))
	var hold := lerpf(0.65, 1.0, clampf(t / 0.2, 0.0, 1.0)) * (1.0 - smoothstep(CLOSE_AT, SHUT_AT - 0.1, t))
	_tell(&"crack", &"hold", hold * 0.84 if t >= 0.0 else 0.0)
	for each: StringName in [&"dust", &"dirt", &"sparks", &"spikes"]:
		_tell(each, &"age", age - 0.02)
	# The ring runs out fast, then drifts on as it dies.
	var ring := clampf((age - 0.03) / RING_SECONDS, 0.0, 1.0)
	var fast := clampf(ring / 0.115, 0.0, 1.0)
	_tell(&"ring", &"at", ability_radius * (lerpf(0.12, 0.62, fast) if fast < 1.0 else lerpf(0.62, 0.95, 1.0 - pow(1.0 - (ring - 0.115) / 0.885, 2.0))))
	_tell(&"ring", &"strength", 0.0 if age < 0.03 else 0.22 * (1.0 - ring))
	var air := clampf(age / BLUR_SECONDS, 0.0, 1.0)
	_blur_ball.scale = Vector3.ONE * ability_radius * (lerpf(0.5, 1.23, air / 0.25) if air < 0.25 else lerpf(1.23, 1.54, (air - 0.25) / 0.75))
	_tell(&"blur", &"strength", blur * 0.2 * (1.0 - air) * smoothstep(0.0, 0.05, air))
	_blur_ball.visible = blur > 0.0 and air < 1.0
	_shake_view()


func _tell(which: StringName, parameter: StringName, value: Variant) -> void:
	_materials[which].set_shader_parameter(parameter, value)


## Kicks the current camera's frame (h_offset / v_offset), which leaves where
## it stands to whatever steers it. Only this slam's own part is added and
## taken away, so two slams at once add up and none is left behind.
func _shake_view() -> void:
	var left := 1.0 - age / SHAKE_SECONDS
	if shake <= 0.0 or left <= 0.0:
		_kick_view(Vector2.ZERO)
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var far := camera.global_position.distance_to(global_position)
	var size := shake * left * minf(1.0, SHAKE_FULL_WITHIN / maxf(far, 0.1))
	_kick_view(Vector2(sin(age * 144.0), cos(age * 117.0)) * size, camera)


func _kick_view(offset: Vector2, camera: Camera3D = _kicked) -> void:
	if is_instance_valid(_kicked):
		_kicked.h_offset -= _kick.x
		_kicked.v_offset -= _kick.y
	_kicked = camera
	_kick = offset if is_instance_valid(camera) else Vector2.ZERO
	if is_instance_valid(camera):
		camera.h_offset += offset.x
		camera.v_offset += offset.y


## Turns to lie along the ground: the plane through what is under it.
func _lie_on_ground() -> void:
	var here := _ground_at(global_position)
	if here.is_empty():
		return
	global_position = here.position
	var points: Array[Vector3] = []
	for i in 8:
		var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 8.0) * ability_radius * 0.6
		var hit := _ground_at(global_position + out)
		points.append(hit.position - global_position if hit and absf(hit.position.y - global_position.y) < ability_radius * 0.5 else out)
	var up := Vector3.ZERO
	var mean := Vector3.ZERO
	for i in 8:
		up += points[(i + 1) % 8].cross(points[i])
		mean += points[i] / 8.0
	up = -up if up.y < 0.0 else up
	up = up.normalized()
	global_position.y += clampf(mean.y, -0.25, 0.25)
	var ahead := Vector3.RIGHT.cross(up).normalized()
	global_basis = Basis(up.cross(ahead), up, ahead)


## The ground under a point; people, props and walls are not ground.
func _ground_at(point: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 1.5, point + Vector3.DOWN * 2.5, 1)
	var skip: Array[RID] = []
	for i in 6:
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit.collider is StaticBody3D and WallCutaway.kind_of(hit.collider) != WallCutaway.Kind.THING:
			return hit
		skip.append(hit.rid)
		query.exclude = skip
	return {}


## What the floor is made of here, for what is thrown up from it:
## texture, scale (copies a metre) and tint.
func _floor_look() -> Dictionary:
	var look := {texture = null, scale = 0.3, tint = plain_ground}
	var hit := _ground_at(global_position)
	if hit.is_empty():
		return look
	var body: Node = hit.collider
	var ground: Node = body if body.is_class("Terrain3D") else body.get_parent()
	if ground and ground.is_class("Terrain3D"):
		var ids: Vector3 = ground.get("data").get_texture_id(global_position)
		if is_nan(ids.x):
			return look
		var asset: Object = ground.get("assets").get_texture_asset(int(ids.y if ids.z > 0.5 else ids.x))
		if asset and asset.get("albedo_texture"):
			# The painted colour laid over the texture, as the terrain draws it.
			var painted: Color = ground.get("data").get_color(global_position)
			return {texture = asset.get("albedo_texture"), scale = asset.get("uv_scale"), tint = (asset.get("albedo_color") as Color) * painted}
		return look
	var meshes := body.find_children("*", "MeshInstance3D", true, false)
	if ground is MeshInstance3D:
		meshes.push_front(ground)
	for mesh: MeshInstance3D in meshes:
		var material := mesh.get_active_material(0) as BaseMaterial3D if mesh.mesh and mesh.mesh.get_surface_count() else null
		if material:
			return {texture = material.albedo_texture, scale = material.uv1_scale.x if material.uv1_triplanar else 0.3, tint = material.albedo_color}
	return look


func _sun() -> DirectionalLight3D:
	var world: Node = WorldManager.world_of(self)
	if world == null:
		world = get_tree().root
	# Looking through a whole area takes 5 ms, so once per area is enough.
	var id := world.get_instance_id()
	if not _suns.has(id):
		_suns[id] = world.find_children("*", "DirectionalLight3D", true, false)
	for light: Variant in _suns[id]:
		if is_instance_valid(light) and light.is_visible_in_tree() and light.light_energy > 0.05 and not light.light_negative and light.sky_mode != DirectionalLight3D.SKY_MODE_SKY_ONLY:
			return light
	return null


func _add_cracks() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(ability_radius * 2.0, REACH * 2.0, ability_radius * 2.0)
	var part := _add_part(&"crack", box, CRACK, -5)
	part.name = "Cracks"
	var curve := Curve.new()
	# From the front (0) to the middle (1): a broken ring, or a broken middle.
	for point: Vector2 in ([Vector2(0, 0), Vector2(0.125, 0.18), Vector2(0.6, 1.0), Vector2(1, 1)] if broken_centre
			else [Vector2(0, 0), Vector2(0.325, 0.7), Vector2(0.61, 0.31), Vector2(0.87, 0.02), Vector2(1, 0)]):
		curve.add_point(point)
	var shape := CurveTexture.new()
	shape.curve = curve
	shape.texture_mode = CurveTexture.TEXTURE_MODE_RED
	var sun := _sun()
	for each: Array in [[&"plates", PLATES], [&"gravel", GRAVEL], [&"rock", ROCK], [&"shape", shape], [&"radius", ability_radius],
			[&"reach", REACH], [&"glow", glow], [&"shift", Vector2(_rng.randf(), _rng.randf()) * 40.0],
			[&"sun_dir", sun.global_basis.z.normalized() if sun else Vector3(0.45, 0.8, 0.3).normalized()], [&"sun_share", 0.65 if sun else 0.5]]:
		_tell(&"crack", each[0], each[1])


func _add_air() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(ability_radius * 3.0, 3.0, ability_radius * 3.0)
	_add_part(&"ring", box, RING, -10).name = "Shockwave"
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	_blur_ball = _add_part(&"blur", ball, BLUR, -20)
	_blur_ball.name = "Blur"


func _add_dust(floor_look: Dictionary) -> void:
	_add_cards(&"dust", 40, DUST)
	_add_cards(&"dirt", 40, DUST)
	for which: StringName in [&"dust", &"dirt"]:
		_tell(which, &"puff", PUFF)
		_tell(which, &"rock", ROCK)
		_tell(which, &"radius", ability_radius)
		_set_floor(which, floor_look)
	# Earth kicked up: small, dark, thrown and fallen.
	_tell(&"dirt", &"life", Vector2(0.5, 0.95))
	_tell(&"dirt", &"size", Vector2(0.12, 0.6))
	_tell(&"dirt", &"out_from", Vector2(0.1, 0.55))
	_tell(&"dirt", &"rise", Vector2(2.0, 4.6))
	_tell(&"dirt", &"gravity", 9.0)
	_tell(&"dirt", &"dust_tint", Vector3(0.75, 0.66, 0.55))
	_tell(&"dirt", &"softness", 0.15)


func _add_sparks() -> void:
	_add_cards(&"sparks", 40, SPARK)
	_add_cards(&"spikes", 10, SPARK)
	_tell(&"spikes", &"life", Vector2(0.08, 0.18))
	_tell(&"spikes", &"out_from", Vector2(0.3, 0.5) * ability_radius)
	_tell(&"spikes", &"speed", Vector2(2.0, 5.0))
	_tell(&"spikes", &"lean", Vector2(0.35, 0.8))
	_tell(&"spikes", &"size", Vector2(0.16, 1.3))
	_tell(&"spikes", &"energy", 0.7)


func _set_floor(which: StringName, floor_look: Dictionary) -> void:
	if floor_look.texture:
		_tell(which, &"ground", floor_look.texture)
	_tell(which, &"ground_tint", floor_look.tint)


func _add_part(which: StringName, mesh: Mesh, shader: Shader, priority: int) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = _material(which, shader, priority)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part


func _material(which: StringName, shader: Shader, priority: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.render_priority = priority
	_materials[which] = material
	return material


## Cards that find their own way in the shader from four random numbers each.
## Angles go round evenly, so the ring has no gaps.
func _add_cards(which: StringName, count: int, shader: Shader) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var cards := MultiMesh.new()
	cards.transform_format = MultiMesh.TRANSFORM_3D
	cards.use_custom_data = true
	cards.mesh = quad
	cards.instance_count = count
	for i in count:
		cards.set_instance_transform(i, Transform3D.IDENTITY)
		cards.set_instance_custom_data(i, Color((i + _rng.randf_range(-0.4, 0.4)) / count, _rng.randf(), _rng.randf(), _rng.randf()))
	var part := MultiMeshInstance3D.new()
	part.name = String(which).capitalize()
	part.multimesh = cards
	part.material_override = _material(which, shader, 0)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.custom_aabb = AABB(Vector3(-1.3, -0.3, -1.3) * ability_radius, Vector3(2.6, 1.3, 2.6) * ability_radius)
	add_child(part)


func _add_pieces(floor_look: Dictionary) -> void:
	_pieces = MultiMesh.new()
	_pieces.transform_format = MultiMesh.TRANSFORM_3D
	_pieces.use_custom_data = true
	_pieces.mesh = _slab_mesh()
	var count := roundi(chunks * clampf(ability_radius / 3.9, 0.4, 1.5))
	_pieces.instance_count = count + pebbles
	for i in _pieces.instance_count:
		var flight := Flight.new()
		var pebble := i >= count
		var way := Vector3.RIGHT.rotated(Vector3.UP, _rng.randf() * TAU)
		var far := ability_radius * (_rng.randf_range(0.05, 0.36) if pebble else sqrt(_rng.randf_range(0.07, 0.72)))
		var wide := _rng.randf_range(0.04, 0.09) if pebble else _rng.randf_range(0.2, 0.5) * lerpf(1.1, 0.75, far / ability_radius)
		flight.size = Vector3(wide, wide * _rng.randf_range(0.35, 0.6) * (1.6 if pebble else 1.0), wide * _rng.randf_range(0.6, 1.2))
		flight.place = global_transform * (way * far + Vector3.DOWN * flight.size.y * 0.3)
		# Pushed from deep under the middle: the nearer, the higher.
		var push := 1.0 - 0.55 * far / ability_radius
		flight.speed = way * _rng.randf_range(0.5, 2.0) * (1.8 if pebble else 1.0) + Vector3.UP * _rng.randf_range(1.6, 4.2) * push * (1.2 if pebble else 1.0)
		flight.turn = Quaternion(Vector3.UP, _rng.randf() * TAU)
		flight.axis = (Vector3.UP.cross(way) + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * 0.5).normalized()
		flight.spin = _rng.randf_range(1.5, 6.0) * (2.0 if pebble else 1.0)
		flight.life = _rng.randf_range(2.4, 4.0)
		flight.custom = Color(flight.place.x, flight.place.z, _rng.randf(), 0.0)
		_flights.append(flight)
		_pieces.set_instance_custom_data(i, flight.custom)
		_pieces.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), flight.place))
	var material := _material(&"pieces", CHUNK, -4)
	material.set_shader_parameter(&"rock", ROCK)
	material.set_shader_parameter(&"ground_scale", floor_look.scale)
	_set_floor(&"pieces", floor_look)
	for shadow: bool in [false, true]:
		var part := MultiMeshInstance3D.new()
		part.name = "PiecesShadow" if shadow else "Pieces"
		part.multimesh = _pieces
		part.material_override = null if shadow else material
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Flown in world space.
		part.top_level = true
		add_child(part)
		part.global_transform = Transform3D.IDENTITY
		part.custom_aabb = AABB(global_position - Vector3.ONE * ability_radius * 1.5, Vector3.ONE * ability_radius * 3.0)


## Flies the pieces: up, down, one or two bounces off the ground that is
## there, a rest, then each sinks away over the last fifth of its life.
func _fly(delta: float) -> void:
	for i in _flights.size():
		var one := _flights[i]
		var t := (age - 0.025) / one.life
		if t < 0.0 or one.size == Vector3.ZERO:
			continue
		if not one.resting:
			one.speed.y -= 9.8 * delta
			one.place += one.speed * delta
			one.turn = Quaternion(one.axis, one.spin * delta) * one.turn
			if one.speed.y < 0.0:
				_land(one)
		var show := one.place
		if t > 0.8:
			show.y -= smoothstep(0.8, 0.97, t) * (one.size.y + one.size.x * 0.5)
		if t >= 1.0:
			one.size = Vector3.ZERO
		_pieces.set_instance_transform(i, Transform3D(Basis(one.turn.normalized()) * Basis.from_scale(one.size), show))


func _land(one: Flight) -> void:
	var hit := _ground_at(one.place)
	var ground: float = hit.position.y if hit else global_position.y
	var low := ground + one.size.y * 0.3
	if one.place.y > low:
		return
	one.place.y = low
	if one.speed.y > -1.2:
		one.resting = true
		# Comes to lie near flat.
		var up: Vector3 = hit.normal if hit else Vector3.UP
		var lean := one.turn * Vector3.UP
		one.turn = Quaternion(lean, (up if lean.dot(up) >= 0.0 else -up).slerp(lean, 0.25)) * one.turn if absf(lean.dot(up)) < 0.999 else one.turn
		return
	one.speed = Vector3(one.speed.x * 0.45, -one.speed.y * 0.35, one.speed.z * 0.45)
	one.spin *= 0.5


## A slab one metre across and high, seven-cornered, flat faces. UV.x: the
## corner's number, UV.y: its ring; red is 1 on the top.
static func _slab_mesh() -> ArrayMesh:
	if _slab:
		return _slab
	const CORNERS := 7
	const RINGS: Array[Vector2] = [Vector2(0.47, 0.5), Vector2(0.52, 0.2), Vector2(0.42, -0.25), Vector2(0.2, -0.5)]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var put := func(corner: int, ring: int, top: float) -> void:
		tool.set_color(Color(top, 0, 0))
		if ring < 0 or ring >= RINGS.size():
			tool.set_uv(Vector2(50.0, ring))
			tool.add_vertex(Vector3(0, 0.5 if ring < 0 else -0.55, 0))
			return
		var a := TAU * corner / CORNERS
		tool.set_uv(Vector2(corner % CORNERS, ring))
		tool.add_vertex(Vector3(cos(a) * RINGS[ring].x, RINGS[ring].y, sin(a) * RINGS[ring].x))
	for i in CORNERS:
		put.call(i, -1, 1.0); put.call(i, 0, 1.0); put.call(i + 1, 0, 1.0)
		for ring in RINGS.size() - 1:
			put.call(i, ring, 0.0); put.call(i, ring + 1, 0.0); put.call(i + 1, ring + 1, 0.0)
			put.call(i, ring, 0.0); put.call(i + 1, ring + 1, 0.0); put.call(i + 1, ring, 0.0)
		put.call(i, RINGS.size(), 0.0); put.call(i + 1, 3, 0.0); put.call(i, 3, 0.0)
	tool.generate_normals()
	_slab = tool.commit()
	return _slab
