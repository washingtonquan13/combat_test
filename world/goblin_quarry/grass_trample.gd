extends Node3D
## Tells the grass blades where bodies are and lately were, so they part.
##
## Sits on the quarry's Grass node (the bake puts it there). It keeps a map of
## the ground, SIZE metres across and wrapped (a texel's place is its world
## position modulo SIZE, so nothing scrolls or is copied as the camera moves),
## and every frame presses each living unit on the ground into it at the place
## the unit stands that frame. The blades (quarry_blades.gdshader, `trample_map`)
## read it at their roots, at every level of detail: there is no count of
## bodies, and no wait for a body to move on before the grass shows it.
##
## A texel holds which way its grass is pushed times how hard (rg), when it
## was pressed (b, on this script's clock) and the height of the ground there
## (a, so a bridge doesn't press the grass under it). A press only replaces a
## weaker one, so the push a spot keeps is the one from the body's nearest
## pass: on the body's path, forward; beside it, aside. Grass parts along a
## walker's line. The shader lets a press spring back by its age; nothing
## here fades a texel.
##
## The map wraps, so only what stands within REACH of the camera's focus is
## pressed, and the shader shows nothing farther than that: two places SIZE
## apart never both show.

const RES := 256
const SIZE := 48.0
const REACH := 21.0
## A body presses fully within INNER of its centre and not at all past OUTER
## (m), for a unit of radius 0.4; wider bodies scale both.
const INNER := 0.28
const OUTER := 0.8
## The shader's spring-back, here to tell whether a new press beats what a
## texel still holds: full for HOLD seconds, then falling by half each HALF.
const HOLD := 0.6
const HALF := 0.9
## A standing body is pressed again this often (s), inside HOLD.
const REFRESH := 0.45
## A moving one, each time it has gone this far (m).
const STEP := 0.08

var _materials: Array[ShaderMaterial] = []
var _data := PackedFloat32Array()
var _image: Image
var _texture: ImageTexture
var _clock := 100.0
## Unit instance id -> [where it was last pressed, when].
var _last := {}


func _ready() -> void:
	var seen := {}
	for c in get_children():
		if c is MultiMeshInstance3D and String(c.name).begins_with("Blades_"):
			var m := (c as MultiMeshInstance3D).multimesh.mesh.surface_get_material(0) as ShaderMaterial
			if m and not seen.has(m):
				seen[m] = true
				_materials.append(m)
	if _materials.is_empty():
		set_process(false)
		return
	_data.resize(RES * RES * 4)
	_data.fill(0.0)
	_image = Image.create_from_data(RES, RES, false, Image.FORMAT_RGBAF, _data.to_byte_array())
	_texture = ImageTexture.create_from_image(_image)
	for m in _materials:
		m.set_shader_parameter("trample_map", _texture)
		m.set_shader_parameter("trample_size", SIZE)
		m.set_shader_parameter("trample_reach", REACH)
		m.set_shader_parameter("trample_hold", HOLD)
		m.set_shader_parameter("trample_half", HALF)


## How much of a press of strength `s` made at `when` is left now.
func _left(s: float, when: float) -> float:
	var age := _clock - when - HOLD
	return s if age <= 0.0 else s * pow(0.5, age / HALF)


## Presses a body of `radius` at `at`, moving along `heading` (flat; zero when
## it stands), into the map. `weight` scales how hard (1 a person).
func press(at: Vector3, heading: Vector2, radius := 0.4, weight := 1.0) -> void:
	var scale_ := maxf(radius, 0.2) / 0.4
	var inner := INNER * scale_
	var outer := OUTER * scale_
	var texel := SIZE / RES
	# One texel past the edge is given the time and no press, so the blend
	# between a pressed texel and a bare one has an age that means something.
	var rim := outer + texel * 1.5
	var x0 := floori((at.x - rim) / texel)
	var x1 := floori((at.x + rim) / texel)
	var z0 := floori((at.z - rim) / texel)
	var z1 := floori((at.z + rim) / texel)
	for tz in range(z0, z1 + 1):
		for tx in range(x0, x1 + 1):
			var off := Vector2((tx + 0.5) * texel - at.x, (tz + 0.5) * texel - at.z)
			var d := off.length()
			if d > rim:
				continue
			var s := clampf(1.0 - smoothstep(inner, outer, d), 0.0, 1.0) * weight
			var i := (posmod(tz, RES) * RES + posmod(tx, RES)) * 4
			var held := Vector2(_data[i], _data[i + 1])
			var left := _left(held.length(), _data[i + 2])
			if s < left and s < 0.999 * weight:
				continue
			if s <= 0.0:
				if left > 0.01:
					continue
				_data[i] = 0.0
				_data[i + 1] = 0.0
			else:
				# Aside from the body; right under it, the way it is going.
				var dir := off / maxf(d, 1e-4)
				if heading != Vector2.ZERO:
					dir = dir.lerp(heading, 1.0 - smoothstep(0.0, inner, d)).normalized()
				_data[i] = dir.x * s
				_data[i + 1] = dir.y * s
			_data[i + 2] = _clock
			_data[i + 3] = at.y


## Sends the map to the blades. _process does after it presses; a caller of
## press() from outside does it itself.
func _upload() -> void:
	_image.set_data(RES, RES, false, Image.FORMAT_RGBAF, _data.to_byte_array())
	_texture.update(_image)


func _process(delta: float) -> void:
	_clock += delta
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	# The middle of what the camera sees of the ground, near enough: a point
	# ahead of it at its own height above the grass.
	var eye := cam.global_position
	var fwd := -cam.global_basis.z
	var focus := eye + fwd * (maxf(eye.y - global_position.y, 2.0) / maxf(-fwd.y, 0.35))
	var centre := Vector2(focus.x, focus.z)
	var wrote := false
	for u in get_tree().get_nodes_in_group("units"):
		var unit := u as Node3D
		if unit == null or not unit.is_visible_in_tree() or not unit.is_alive() or unit.is_flying():
			continue
		var at := unit.global_position
		if Vector2(at.x, at.z).distance_to(centre) > REACH:
			continue
		var id := unit.get_instance_id()
		var last: Array = _last.get(id, [])
		var heading := Vector2.ZERO
		if not last.is_empty():
			var gone := Vector2(at.x - last[0].x, at.z - last[0].z)
			if gone.length() < STEP:
				if _clock - last[1] < REFRESH:
					continue
			elif gone.length() < 2.0:
				heading = gone.normalized()
		_last[id] = [at, _clock]
		press(at, heading)
		wrote = true
	if wrote:
		_upload()
	for m in _materials:
		m.set_shader_parameter("trample_clock", _clock)
		m.set_shader_parameter("trample_centre", centre)
	if _last.size() > 256:
		_last.clear()
