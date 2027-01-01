## An area's stored light in the game: one small grid of spherical harmonics, put together anew whenever a lamp, the
## sun or the sky has changed: around a lamp in the same frame, elsewhere in a large area one part after the other. What the area looks like was worked out beforehand
## (StoredLightData, tools/light_bake); which lamps there are it is told each frame, so lamps that move or are born in
## play count like the others. Things that move neither block light in it nor give any back.
## Call everything but `lamps`, `sun_*` and `sky` on the render thread.
extends RefCounted

const DIR := "res://addons/stored_light/"
const Data := preload("res://addons/stored_light/stored_light_data.gd")
const MAX_LAMPS := 64
## How often it goes over everything after the last change, for light that bounces again.
const AFTER := 24
const AFTER_IN_PARTS := 6
## List entries gathered a frame (400 000: about 0.25 ms on an RX 5700 XT). An area with more than WHOLE of them is done in
## parts, all but what lies near a lamp that has changed.
const A_FRAME := 400000
const WHOLE := 1200000
## Past this many lamps changing at once, or a sun that jumps this far (degrees), all of it is done at once.
const MOST_CHANGED := 32
const SUN_JUMP := 2.0
## The sun's shadows are looked at anew when it has gone this far, degrees.
const SUN_STEP := 0.25

## [place, range, linear colour * energy, fading] and for a spot also [direction, spot_angle, spot_angle_attenuation].
var lamps: Array = []
var sun_dir := Vector3.UP
var sun_color := Vector3.ZERO
var sky: RID                       # a small cube map
var sky_is_new := true             # it holds another picture than at the last update
var failed := false

var rd: RenderingDevice
var data: Data
var _buffers := {}
var _pipes := {}
var _shaders := {}
var _sampler: RID
var _was := {}                     # last time's lamps, as bytes
var _sun_was := Vector3.ZERO
var _sun_lit := Vector3.ZERO       # its colour
var _parts := 1
var _part := 0
var _left := 0                     # times still to go over everything
var _again := false                # this time the sun's shadows too
var _near := PackedFloat32Array()  # [place, reach] of what changed last
var _near_left := 0
var _all_left := 0                 # frames in which all is done at once


func _init(of: Data) -> void:
	data = of
	rd = RenderingServer.get_rendering_device()
	for pass_ in ["LIGHT", "WIDEN", "GATHER"]:
		var source := RDShaderSource.new()
		source.source_compute = "#version 450\n#define %s\n" % pass_ + FileAccess.get_file_as_string(DIR + "relight.glsl.txt").replace("#include \"stored_light.glslinc\"", FileAccess.get_file_as_string(DIR + "stored_light.glslinc"))
		var spirv := rd.shader_compile_spirv_from_source(source)
		if spirv.compile_error_compute != "":
			push_error("stored light, %s: %s" % [pass_, spirv.compile_error_compute])
			failed = true
			return
		_shaders[pass_] = rd.shader_create_from_spirv(spirv)
		_pipes[pass_] = rd.compute_pipeline_create(_shaders[pass_])
	var patches := data.levels[1]
	var points := data.starts.size() - 1
	_parts = ceili(data.lists.size() / 4.0 / A_FRAME) if data.lists.size() / 4 > WHOLE else 1
	_keep("index", data.index.to_byte_array())
	_keep("sides", data.sides)
	_keep("open", data.sky)
	_keep("starts", data.starts.to_byte_array())
	_keep("lists", data.lists)
	_keep("places", data.places)
	_keep("looks", data.looks)
	_keep("weights", data.weights)
	_keep("cells", data.cells.to_byte_array())
	_keep("children", data.children.to_byte_array())
	_keep("kids", data.kids.to_byte_array())
	_keep("shares", data.shares)
	_keep("solid", data.solid)
	for empty: Array in [["sh", points * 56], ["given", data.levels[-1] * 4], ["sunlit", patches * 4], ["lamps", MAX_LAMPS * 64], ["changed", MOST_CHANGED * 16]]:
		_buffers[empty[0]] = rd.storage_buffer_create(empty[1])
		rd.buffer_clear(_buffers[empty[0]], 0, empty[1])
	var c := data.corner
	var grid := PackedFloat32Array([c.x, c.y, c.z, data.spacing]).to_byte_array()
	grid.append_array(PackedInt32Array([data.size.x, data.size.y, data.size.z, 0]).to_byte_array())
	_buffers.grid = rd.uniform_buffer_create(grid.size(), grid)
	var b := data.box
	var area := PackedFloat32Array([b.position.x, b.position.y, b.position.z, 0, b.size.x, b.size.y, b.size.z, 0, c.x, c.y, c.z, data.spacing / 8.0]).to_byte_array()
	_buffers.area = rd.uniform_buffer_create(area.size(), area)
	var state := RDSamplerState.new()
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sampler = rd.sampler_create(state)
	failed = _buffers.values().any(func(r: RID) -> bool: return not r.is_valid())


func _keep(name: String, bytes: PackedByteArray) -> void:
	while bytes.size() % 4 or bytes.is_empty():
		bytes.append(0)
	_buffers[name] = rd.storage_buffer_create(bytes.size(), bytes)


func free_all() -> void:
	for r: RID in _buffers.values() + _shaders.values() + [_sampler]: # the pipelines go with their shaders
		if r.is_valid():
			rd.free_rid(r)
	_buffers.clear()
	_shaders.clear()


## Text and uniforms for a compute shader that looks the light up, as descriptor set `at`.
static func code(at: int) -> String:
	return "#define STORED\n#define STORED_SET %d\n#define STORED_ACCESS readonly\n" % at + FileAccess.get_file_as_string(DIR + "stored_light.glslinc") + "\n"


func uniforms() -> Array[RDUniform]:
	var all: Array[RDUniform] = [_u(0, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, [_buffers.grid])]
	for name in ["index", "sides", "open", "sh", "cells"]:
		all.append(_u(all.size(), RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [_buffers[name]]))
	return all


## Once a frame, before anything looks light up. Costs nothing while all stays as it was.
func update() -> void:
	if failed or not sky.is_valid():
		return
	var now := PackedFloat32Array()
	var box := data.box
	for lamp: Array in lamps:
		var p: Vector3 = lamp[0]
		if now.size() >= MAX_LAMPS * 16 or box.grow(lamp[1]).has_point(p) == false:
			continue
		var c: Vector3 = lamp[2]
		now.append_array([p.x, p.y, p.z, 1.0 / lamp[1], c.x, c.y, c.z, lamp[3]])
		if lamp.size() > 4:
			var aim: Vector3 = lamp[4]
			now.append_array([aim.x, aim.y, aim.z, cos(deg_to_rad(lamp[5])), 1.0 / lamp[6], 0, 0, 0])
		else:
			now.append_array([0, 0, 0, -2, 0, 0, 0, 0])
	var count := now.size() / 16
	var bytes := now.to_byte_array()
	var those := {}
	for i in count:
		those[bytes.slice(i * 64, i * 64 + 64)] = true
	var changed := PackedFloat32Array()
	var places := {}
	for pair: Array in [[those, _was], [_was, those]]:
		for lamp: PackedByteArray in pair[0]:
			if not pair[1].has(lamp):
				var l := lamp.slice(0, 16).to_float32_array()
				var place := Vector4(l[0], l[1], l[2], 1.0 / l[3])
				if not places.has(place): # a flicker: the same place before and after
					places[place] = true
					changed.append_array([place.x, place.y, place.z, place.w])
	_was = those
	var turned := 0.0
	if sun_color != Vector3.ZERO:
		turned = 180.0 if _sun_was == Vector3.ZERO else rad_to_deg(sun_dir.angle_to(_sun_was))
	if changed or turned > SUN_STEP or sun_color != _sun_lit or sky_is_new:
		_left = AFTER if _parts == 1 else AFTER_IN_PARTS
		if _parts > 1 and (turned > SUN_JUMP or changed.size() > MOST_CHANGED * 4):
			_all_left = AFTER_IN_PARTS
	if changed and changed.size() <= MOST_CHANGED * 4:
		_near = changed
		_near_left = AFTER
	sky_is_new = false
	if _left <= 0:
		return
	_sun_lit = sun_color
	if count > 0:
		rd.buffer_update(_buffers.lamps, 0, count * 64, bytes)
	var all := _parts == 1 or _all_left > 0
	if all:
		_part = 0
		_all_left -= 1
	if _part == 0:
		_again = turned > SUN_STEP
		if _again:
			_sun_was = sun_dir
	var patches := data.levels[1]
	var points := data.starts.size() - 1
	var light := _storage(["given", "places", "solid", "sunlit", "lamps"])
	light.append(_u(5, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, [_buffers.area]))
	light.append(_u(6, RenderingDevice.UNIFORM_TYPE_TEXTURE, [sky]))
	light.append(_u(7, RenderingDevice.UNIFORM_TYPE_SAMPLER, [_sampler]))
	light.append(_u(8, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [_buffers.looks]))
	light.append(_u(9, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [_buffers.changed]))
	var gather := _storage(["given", "starts", "lists", "weights"])
	var near := not all and _near_left > 0
	_near_left -= 1
	rd.capture_timestamp("sl_light")
	_run("LIGHT", light, _from(patches, all), patches if all else _from(patches, false, 1) - _from(patches, false), count, int(_again))
	if near:
		rd.buffer_update(_buffers.changed, 0, _near.size() * 4, _near.to_byte_array())
		_run("LIGHT", light, 0, patches, count, 0, Vector4(_sun_was.x, _sun_was.y, _sun_was.z, _near.size() / 4))
	rd.capture_timestamp("sl_widen")
	for level in range(1, data.levels.size() - 1):
		_run("WIDEN", _storage(["given", "children", "shares", "kids"]), data.levels[level], data.levels[level + 1] - data.levels[level], 0, patches)
	rd.capture_timestamp("sl_gather")
	_run("GATHER", gather, _from(points, all), points if all else _from(points, false, 1) - _from(points, false), 0, 0)
	if near:
		for i in range(0, _near.size(), 4):
			var reach := ceili(_near[i + 3] / data.spacing) + 1
			var lo := ((Vector3(_near[i], _near[i + 1], _near[i + 2]) - data.corner) / data.spacing).round() - Vector3.ONE * reach
			var wide := reach * 2 + 1
			_run("GATHER", gather, 0, wide * wide * wide, 0, 0, Vector4(lo.x, lo.y, lo.z, 1.0), Vector3.ONE * wide)
	rd.capture_timestamp("sl_end")
	_part = (_part + 1) % _parts
	if all or _part == 0:
		_part = 0
		_left -= 1


## Where this frame's part of `count` things starts, or the one after it.
func _from(count: int, all: bool, next := 0) -> int:
	return 0 if all else count * (_part + next) / _parts


func _storage(names: Array) -> Array[RDUniform]:
	var all: Array[RDUniform] = []
	for name: String in names:
		all.append(_u(all.size(), RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [_buffers[name]]))
	return all


func _u(binding: int, type: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.binding = binding
	u.uniform_type = type
	for id: RID in ids:
		u.add_id(id)
	return u


func _run(pass_: String, set_: Array[RDUniform], from: int, count: int, lamp_count: int, again: int, to := Vector4(_sun_was.x, _sun_was.y, _sun_was.z, 0.0), c := sun_color) -> void:
	var pc := PackedInt32Array([from, count, lamp_count, again]).to_byte_array()
	pc.append_array(PackedFloat32Array([to.x, to.y, to.z, to.w, c.x, c.y, c.z, 0.0]).to_byte_array())
	var l := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(l, _pipes[pass_])
	rd.compute_list_bind_uniform_set(l, UniformSetCacheRD.get_cache(_shaders[pass_], 0, set_), 0)
	if pass_ != "WIDEN":
		rd.compute_list_bind_uniform_set(l, UniformSetCacheRD.get_cache(_shaders[pass_], 1, uniforms()), 1)
	rd.compute_list_set_push_constant(l, pc, pc.size())
	rd.compute_list_dispatch(l, ceili(count / 64.0), 1, 1)
	rd.compute_list_end()
