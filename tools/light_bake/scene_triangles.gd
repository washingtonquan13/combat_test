## Everything in an area that stands still, as triangles for the light bake (bake.glsl.txt): meshes, scattered
## things (MultiMesh) and Terrain3D ground. Left out: units, what is in a pit, movable props, see-through and
## unshaded things, pebbles and grass. Doors count as they stand when the area opens.
extends RefCounted

const LOW := 0.8        # metres across: pebbles neither block nor colour anything a grid of a metre could tell
const LOW_LEAVES := 2.0 # the same for plants: grass and nettles are left out, bushes and trees are in
const TILE := 8  # ground: this many terrain steps share one colour

var points := PackedVector3Array()       # world space
var index := PackedInt32Array()          # into `points` minus the record's first point
var cover := PackedFloat32Array()        # one a triangle of `index`: how much of it is not holes
var colours := PackedColorArray()        # linear
var records := PackedInt32Array()        # [first index, triangles, first point, colour, two-sided, turned inside out] each
var triangles := 0
var box := AABB()
var seen := {}                           # what was taken, for the log: name -> triangles

var _means := {}
var _shapes := {}                        # [mesh, surface, cut-out picture] -> [points, first index, triangles]
var _colour_ids := {}


func read(world: Node3D) -> void:
	for node: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
		if node.mesh and _counts(node, world):
			for s in node.mesh.get_surface_count():
				_add(node, node.mesh, s, node.get_active_material(s), [node.global_transform])
	for node: MultiMeshInstance3D in world.find_children("*", "MultiMeshInstance3D", true, false):
		var many := node.multimesh
		if many == null or many.mesh == null or many.transform_format != MultiMesh.TRANSFORM_3D or not _counts(node, world):
			continue
		var size := many.mesh.get_aabb().size
		var places: Array[Transform3D] = []
		for i in many.instance_count if many.visible_instance_count < 0 else many.visible_instance_count:
			var at := node.global_transform * many.get_instance_transform(i)
			if (at.basis.get_scale().abs() * size).length() > LOW:
				places.append(at)
		for s in many.mesh.get_surface_count():
			_add(node, many.mesh, s, node.material_override if node.material_override else many.mesh.surface_get_material(s), places)
	for terrain in world.find_children("*", "Terrain3D", true, false):
		_ground(terrain)


func _counts(node: GeometryInstance3D, world: Node) -> bool:
	if not node.is_visible_in_tree() or node.visibility_range_begin > 0.0 \
			or node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
		return false
	var up: Node = node
	while up and up != world:
		if up is Unit or up is MovableProp or up is Pit:
			return false
		up = up.get_parent()
	return Space.of(node) == Space.WORLD


func _add(node: Node, mesh: Mesh, s: int, material: Material, places: Array) -> void:
	var look := _look(material)
	if look.is_empty():
		return
	var size := mesh.get_aabb().size
	places = places.filter(func(at: Transform3D) -> bool: return (at.basis.get_scale().abs() * size).length() > (LOW_LEAVES if look.picture else 0.0))
	if places.is_empty():
		return
	var key := [mesh.get_rid(), s, look.picture]
	if not _shapes.has(key):
		_shapes[key] = _shape(mesh, s, look.picture)
	var shape: Array = _shapes[key]
	if shape.is_empty():
		return
	for at: Transform3D in places:
		var moved: PackedVector3Array = at * (shape[0] as PackedVector3Array)
		records.append_array([shape[1], shape[2], points.size(), look.colour, int(look.two_sided), int(at.basis.determinant() < 0.0)])
		points.append_array(moved)
		var around: AABB = at * (shape[3] as AABB)
		box = around if triangles == 0 else box.merge(around)
		triangles += shape[2]
	var name := "%s %s" % [node.name, mesh.resource_path.get_file()]
	seen[name] = seen.get(name, 0) + shape[2] * places.size()


## [points, first index, triangles, box] of a surface, its index put away once however often it stands there.
func _shape(mesh: Mesh, s: int, picture: Image) -> Array:
	if not (mesh is PrimitiveMesh or (mesh is ArrayMesh and mesh.surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES)):
		return []
	var arrays := mesh.surface_get_arrays(s)
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if at.size() < 3:
		return []
	var order := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		order = arrays[Mesh.ARRAY_INDEX]
	if order.is_empty():
		order = PackedInt32Array(range(at.size()))
	var first := index.size()
	var count := order.size() / 3
	index.append_array(order)
	var full := PackedFloat32Array()
	full.resize(count)
	full.fill(1.0)
	if picture and arrays[Mesh.ARRAY_TEX_UV] != null:
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var size := Vector2(picture.get_size())
		for t in count:
			var a := uv[order[t * 3]]
			var b := uv[order[t * 3 + 1]] - a
			var c := uv[order[t * 3 + 2]] - a
			var there := 0
			for k in 12: # spread evenly over the triangle
				var x := fposmod(k * 0.7548776662 + 0.5, 1.0)
				var y := fposmod(k * 0.5698402910 + 0.5, 1.0)
				if x + y > 1.0:
					x = 1.0 - x
					y = 1.0 - y
				var p := a + b * x + c * y
				there += int(picture.get_pixelv(Vector2i(p.posmod(1.0) * size).min(picture.get_size() - Vector2i.ONE)).a > 0.5)
			full[t] = there / 12.0
	cover.append_array(full)
	return [at, first, count, mesh.get_aabb()]


## {colour, two_sided, picture (that cuts holes, or null)} of a material, or nothing when light does not bounce off it.
func _look(material: Material) -> Dictionary:
	if _colour_ids.has(material):
		return _colour_ids[material]
	var look := {}
	var c := Color(0.4, 0.4, 0.4)
	if material == null:
		look = {"two_sided": false, "picture": null}
		c = Color.WHITE
	elif material is BaseMaterial3D:
		if material.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED and material.blend_mode == BaseMaterial3D.BLEND_MODE_MIX \
				and material.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA:
			c = material.albedo_color.srgb_to_linear()
			if material.albedo_texture:
				c *= _mean(material.albedo_texture)
			c *= 1.0 - material.metallic # what a metal mirrors is left out
			look = {"two_sided": material.cull_mode != BaseMaterial3D.CULL_BACK,
					"picture": _holes([material.albedo_texture]) if material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED else null}
	elif material is ShaderMaterial and material.shader:
		var code := RenderingServer.shader_get_code(material.shader.get_rid())
		var cut := code.contains("ALPHA_SCISSOR_THRESHOLD") or code.contains("ALPHA_HASH_SCALE") or code.contains("discard")
		var modes := ""
		for line in code.split(";"):
			if line.strip_edges().begins_with("render_mode"):
				modes += line
		var clear := RegEx.create_from_string("\\bALPHA\\s*[*+-]?=").search(code) != null and not cut and not modes.contains("depth_prepass_alpha")
		if code.contains("shader_type spatial") and not modes.contains("unshaded") and not clear \
				and (not modes.contains("blend_") or modes.contains("blend_mix")):
			var known := false
			var pictures: Array = []
			for uniform in material.shader.get_shader_uniform_list():
				var value: Variant = material.get_shader_parameter(uniform.name)
				pictures.append(value)
				var name := String(uniform.name).to_lower()
				if not (name.contains("albedo") or name.contains("color") or name.contains("base") or name == "tint" or name == "picture"):
					continue
				if value is Texture2D and not known:
					c = _mean(value)
					known = true
				elif value is Color and name in ["albedo", "albedo_color", "color", "base_color", "tint"]:
					c = value.srgb_to_linear() * (c if known else Color.WHITE)
					known = true
			look = {"two_sided": modes.contains("cull_disabled"), "picture": _holes(pictures) if cut else null}
	if not look.is_empty():
		look.colour = colours.size()
		look.name = material.resource_path.get_file() if material else ""
		colours.append(c)
	_colour_ids[material] = look
	return look


func _holes(pictures: Array) -> Image:
	for picture: Variant in pictures:
		if picture is Texture2D:
			var image := _image(picture)
			if image and image.detect_alpha() != Image.ALPHA_NONE:
				return image
	return null


func _image(texture: Texture2D) -> Image:
	var key := texture.get_rid()
	if not _means.has(key):
		var image := texture.get_image()
		if image and image.is_compressed():
			image.decompress()
		_means[key] = image
	return _means[key]


## The mean of a picture in linear light, from 4096 places spread evenly but in no grid.
func _mean(texture: Texture2D) -> Color:
	var image := _image(texture)
	if image == null:
		return Color(0.5, 0.5, 0.5)
	var sum := Color(0, 0, 0)
	var size := Vector2(image.get_size())
	for i in 4096:
		sum += image.get_pixelv(Vector2i(Vector2(fposmod(i * 0.7548776662, 1.0), fposmod(i * 0.5698402910, 1.0)) * size)).srgb_to_linear()
	return sum / 4096.0


## Terrain3D is no mesh of the scene: its heights, with the mean colour of the ground painted there. The few
## centimetres the card pushes the ground up and down are left out.
func _ground(terrain: Node) -> void:
	var data: Object = terrain.data
	if data == null or terrain.assets == null:
		return
	var step: float = terrain.vertex_spacing
	var side := int(terrain.region_size)
	var skip := maxi(roundi(0.5 / step), 1) # half a metre is fine enough for light
	var across := side / skip + 1
	var paints := {}
	for region: Vector2i in data.get_region_locations():
		var at := PackedVector3Array()
		at.resize(across * across)
		var gone := PackedByteArray()
		gone.resize(across * across)
		for z in across:
			for x in across:
				var p := Vector3((region.x * side + x * skip) * step, 0.0, (region.y * side + z * skip) * step)
				p.y = data.get_height(p)
				if not is_finite(p.y):
					p.y = 0.0
					gone[z * across + x] = 1
				at[z * across + x] = p
		for tz in range(0, across - 1, TILE):
			for tx in range(0, across - 1, TILE):
				var order := PackedInt32Array()
				for z in range(tz, mini(tz + TILE, across - 1)):
					for x in range(tx, mini(tx + TILE, across - 1)):
						var a := z * across + x
						var b := a + across
						if gone[a] + gone[a + 1] + gone[b] + gone[b + 1] == 0:
							order.append_array([a, a + 1, b, a + 1, b + 1, b])
				if order.is_empty():
					continue
				var sum := Color(0, 0, 0)
				for k in 4:
					var paint: Vector3 = data.get_texture_id(at[mini(tz + 2 + 4 * (k >> 1), across - 1) * across + mini(tx + 2 + 4 * (k & 1), across - 1)])
					sum += Color(0.05, 0.05, 0.05) if not is_finite(paint.x) else \
							_paint(terrain, int(paint.x), paints).lerp(_paint(terrain, int(paint.y), paints), clampf(paint.z, 0.0, 1.0)) * 0.25
				records.append_array([index.size(), order.size() / 3, points.size(), colours.size(), 0, 0])
				colours.append(sum)
				index.append_array(order)
				var full := PackedFloat32Array()
				full.resize(order.size() / 3)
				full.fill(1.0)
				cover.append_array(full)
				triangles += order.size() / 3
				seen["ground"] = seen.get("ground", 0) + order.size() / 3
		points.append_array(at)
		var around := AABB(at[0], Vector3.ZERO)
		for p in at:
			around = around.expand(p)
		box = box.merge(around)


func _paint(terrain: Node, id: int, known: Dictionary) -> Color:
	if not known.has(id):
		var asset: Object = terrain.assets.get_texture_asset(id) if id < terrain.assets.get_texture_count() else null
		known[id] = Color(0.2, 0.2, 0.2) if asset == null or asset.albedo_texture == null \
				else asset.albedo_color.srgb_to_linear() * _mean(asset.albedo_texture)
	return known[id]
