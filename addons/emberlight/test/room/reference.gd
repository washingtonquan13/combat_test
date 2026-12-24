# Path-traced bounced light for the visible pixels, against the exact shapes of the room.
class_name Reference extends RefCounted
var rd := RenderingServer.get_rendering_device()
var shader: RID; var pipe: RID; var accum: RID; var out: RID; var prims: RID; var ubo: RID
var on_screen := false; var count := 0; var samples := 0

var leaves: RID; var keep_tex: ImageTexture
func _init(list: Array, size: Vector2i, leaf_tex: ImageTexture = null) -> void:
	if leaf_tex == null: leaf_tex = ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_R8))
	leaves = RenderingServer.texture_get_rd_texture(leaf_tex.get_rid()); keep_tex = leaf_tex

	var src := RDShaderSource.new()
	src.source_compute = FileAccess.get_file_as_string("res://room/reference.glsl.txt")
	var spirv := rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "": printerr(spirv.compile_error_compute)
	shader = rd.shader_create_from_spirv(spirv); pipe = rd.compute_pipeline_create(shader)
	accum = _tex(size, RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT); out = _tex(size, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
	var f := pack(list)
	count = list.size()
	prims = rd.storage_buffer_create(f.size() * 4, f.to_byte_array())
	ubo = rd.uniform_buffer_create(160)
	nodes = rd.storage_buffer_create(32 * 400000); tris = rd.storage_buffer_create(48 * 400000)

static func pack(list: Array) -> PackedFloat32Array:
	var f := PackedFloat32Array()
	for p in list:
		var inv: Transform3D = p.xform.affine_inverse()
		for r in 3: f.append_array([inv.basis[0][r], inv.basis[1][r], inv.basis[2][r], inv.origin[r]])
		var a: Color = p.albedo.srgb_to_linear()
		f.append_array([p.half.x, p.half.y, p.half.z, p.type, a.r, a.g, a.b, 0.0])
	return f

var nodes: RID; var tris: RID; var tri_count := 0; var new_tree := []
func people(tree: Array) -> void: new_tree = tree; tri_count = tree[1].size() / 48
var moved := PackedByteArray()
func move(list: Array) -> void:
	moved = pack(list).to_byte_array()

func _tex(size: Vector2i, fmt: int) -> RID:
	var tf := RDTextureFormat.new()
	tf.width = size.x; tf.height = size.y; tf.format = fmt
	tf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var t := rd.texture_create(tf, RDTextureView.new())
	rd.texture_clear(t, Color(0, 0, 0, 0), 0, 1, 0, 1)
	return t

func reset() -> void:
	samples = 0
var lamp := Vector3.ZERO; var lamp_color := Vector3.ZERO; var sun_dir := Vector3.UP; var sun_color := Vector3.ZERO; var sky_scale := 1.0; var lamp_range := 10.0

func trace(depth: RID, normals: RID, cam: Transform3D, proj: Projection, size: Vector2i) -> void:
	if moved.size() > 0: rd.buffer_update(prims, 0, moved.size(), moved); moved = PackedByteArray()
	if new_tree.size() > 0 and tri_count <= 400000: rd.buffer_update(nodes, 0, new_tree[0].size(), new_tree[0]); rd.buffer_update(tris, 0, new_tree[1].size(), new_tree[1]); new_tree = []
	var inv := Projection(cam) * proj.inverse()
	var f := PackedFloat32Array()
	for c in 4: for r in 4: f.append(inv[c][r])
	for c in 3: f.append_array([cam.basis[c].x, cam.basis[c].y, cam.basis[c].z, 0.0])
	f.append_array([lamp.x, lamp.y, lamp.z, lamp_range, lamp_color.x, lamp_color.y, lamp_color.z, sky_scale])
	f.append_array([sun_dir.x, sun_dir.y, sun_dir.z, 0.0])
	rd.buffer_update(ubo, 0, 160, f.to_byte_array().slice(0, 160))
	var pc := PackedFloat32Array([sun_color.x, sun_color.y, sun_color.z, 0.0]).to_byte_array()
	pc.append_array(PackedInt32Array([samples, count, int(on_screen), tri_count]).to_byte_array())
	var us: Array[RDUniform] = []
	for e in [[0, RenderingDevice.UNIFORM_TYPE_TEXTURE, depth], [1, RenderingDevice.UNIFORM_TYPE_TEXTURE, normals], [2, RenderingDevice.UNIFORM_TYPE_IMAGE, accum], [3, RenderingDevice.UNIFORM_TYPE_IMAGE, out], [4, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, prims], [5, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, ubo], [6, RenderingDevice.UNIFORM_TYPE_TEXTURE, leaves], [7, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, nodes], [8, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, tris]]:
		var u := RDUniform.new()
		u.binding = e[0]; u.uniform_type = e[1]; u.add_id(e[2]); us.append(u)
	var set_ := UniformSetCacheRD.get_cache(shader, 0, us)
	var l := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(l, pipe)
	rd.compute_list_bind_uniform_set(l, set_, 0)
	rd.compute_list_set_push_constant(l, pc, 32)
	rd.compute_list_dispatch(l, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	rd.compute_list_end()
	samples += 1
