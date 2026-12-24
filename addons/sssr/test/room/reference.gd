# Path-traced reflections for the visible points, against the exact shapes of the scene.
class_name Reference extends RefCounted
var rd := RenderingServer.get_rendering_device()
var shader: RID; var pipe: RID; var accum: RID; var out: RID; var prims: RID; var ubo: RID; var leaves: RID; var keep_tex: ImageTexture
var count := 0; var samples := 0; var seed := 0; var diffuse := false; var data := PackedByteArray(); var lights := PackedFloat32Array()

func _init(list: Array, size: Vector2i, leaf_tex: ImageTexture = null) -> void:
	if leaf_tex == null: leaf_tex = ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_R8))
	leaves = RenderingServer.texture_get_rd_texture(leaf_tex.get_rid()); keep_tex = leaf_tex
	var src := RDShaderSource.new(); src.source_compute = FileAccess.get_file_as_string("res://room/reference.glsl.txt")
	var spirv := rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "": printerr("ERROR: ", spirv.compile_error_compute)
	shader = rd.shader_create_from_spirv(spirv); pipe = rd.compute_pipeline_create(shader)
	accum = _tex(size, RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT); out = _tex(size, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
	count = list.size(); set_prims(list); prims = rd.storage_buffer_create(data.size(), data); data = PackedByteArray()
	ubo = rd.uniform_buffer_create(192)

func set_prims(list: Array) -> void:
	var f := PackedFloat32Array()
	for p in list:
		var inv: Transform3D = p.xform.affine_inverse()
		for r in 3: f.append_array([inv.basis[0][r], inv.basis[1][r], inv.basis[2][r], inv.origin[r]])
		var a: Color = p.albedo.srgb_to_linear(); var m: Vector4 = p.mat; var e: Vector3 = p.emission
		f.append_array([p.half.x, p.half.y, p.half.z, p.type, a.r, a.g, a.b, 0.0, m.x, m.y, m.z, m.w, e.x, e.y, e.z, float(e != Vector3.ZERO)])
	data = f.to_byte_array()

func _tex(size: Vector2i, fmt: int) -> RID:
	var tf := RDTextureFormat.new(); tf.width = size.x; tf.height = size.y; tf.format = fmt
	tf.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var t := rd.texture_create(tf, RDTextureView.new()); rd.texture_clear(t, Color(0, 0, 0, 0), 0, 1, 0, 1); return t

func trace(cam: Transform3D, proj: Projection, size: Vector2i) -> void:
	if data.size() > 0: rd.buffer_update(prims, 0, data.size(), data); data = PackedByteArray()
	var inv := Projection(cam) * proj.inverse(); var f := PackedFloat32Array()
	for c in 4: for r in 4: f.append(inv[c][r])
	f.append_array([cam.origin.x, cam.origin.y, cam.origin.z, 0.0]); f.append_array(lights)
	rd.buffer_update(ubo, 0, f.size() * 4, f.to_byte_array())
	var pc := PackedInt32Array([samples, count, int(diffuse), seed]).to_byte_array()
	var us: Array[RDUniform] = []
	for e in [[2, RenderingDevice.UNIFORM_TYPE_IMAGE, accum], [3, RenderingDevice.UNIFORM_TYPE_IMAGE, out], [4, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, prims], [5, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, ubo], [6, RenderingDevice.UNIFORM_TYPE_TEXTURE, leaves]]:
		var u := RDUniform.new(); u.binding = e[0]; u.uniform_type = e[1]; u.add_id(e[2]); us.append(u)
	var l := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(l, pipe); rd.compute_list_bind_uniform_set(l, UniformSetCacheRD.get_cache(shader, 0, us), 0)
	rd.compute_list_set_push_constant(l, pc, 16); rd.compute_list_dispatch(l, ceili(size.x / 8.0), ceili(size.y / 8.0), 1); rd.compute_list_end()
	samples += 1
