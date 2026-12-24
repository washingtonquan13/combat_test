#include "rd_backend.h"
#include <FidelityFX/host/ffx_brixelizer_raw.h>
#include <FidelityFX/host/ffx_brixelizergi.h>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/rd_sampler_state.hpp>
#include <godot_cpp/classes/rd_shader_spirv.hpp>
#include <godot_cpp/classes/rd_texture_format.hpp>
#include <godot_cpp/classes/rd_texture_view.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <algorithm>
#include <cstring>
#include <sstream>
using namespace godot;

static const char *BX_NAMES[] = { "context_ops_clear_counters", "context_ops_collect_clear_bricks", "context_ops_prepare_clear_bricks", "context_ops_clear_brick", "context_ops_collect_dirty_bricks", "context_ops_prepare_eikonal_args", "context_ops_eikonal", "context_ops_merge_cascades", "context_ops_prepare_merge_bricks_args", "context_ops_merge_bricks", "cascade_ops_clear_build_counters", "cascade_ops_reset_cascade", "cascade_ops_scroll_cascade", "cascade_ops_clear_ref_counters", "cascade_ops_clear_job_counter", "cascade_ops_invalidate_job_areas", "cascade_ops_coarse_culling", "cascade_ops_scan_jobs", "cascade_ops_voxelize", "cascade_ops_scan_references", "cascade_ops_compact_references", "cascade_ops_clear_brick_storage", "cascade_ops_emit_sdf", "cascade_ops_compress_brick", "cascade_ops_initialize_cascade", "cascade_ops_mark_cascade_uninitialized", "cascade_ops_build_tree_aabb", "cascade_ops_free_cascade", "debug_visualization", "debug_draw_instance_aabbs", "debug_draw_aabb_tree" };
static const char *GI_NAMES[] = { "blur_x", "blur_y", "clear_cache", "emit_irradiance_cache", "emit_primary_ray_radiance", "fill_screen_probes", "interpolate_screen_probes", "prepare_clear_cache", "project_screen_probes", "propagate_sh", "reproject_gi", "reproject_screen_probes", "spawn_screen_probes", "specular_pre_trace", "specular_trace", "debug_visualization", "generate_disocclusion_mask", "downsample", "upsample" };
static_assert(sizeof(BX_NAMES) / sizeof(char *) == FFX_BRIXELIZER_PASS_COUNT, "pass list");
static_assert(sizeof(GI_NAMES) / sizeof(char *) == FFX_BRIXELIZER_GI_PASS_COUNT, "pass list");

#define SELF ((RDBackend *)i->scratchBuffer)
static uint32_t pow2(uint32_t v) {
	uint32_t p = 256;
	while (p < v) p <<= 1;
	return p;
}

RenderingDevice::DataFormat rd_format(FfxSurfaceFormat f, uint32_t *bytes) {
	uint32_t b = 0;
	RenderingDevice::DataFormat r = RenderingDevice::DATA_FORMAT_MAX;
	switch (f) {
		case FFX_SURFACE_FORMAT_R8_UNORM: r = RenderingDevice::DATA_FORMAT_R8_UNORM; b = 1; break;
		case FFX_SURFACE_FORMAT_R8_UINT: r = RenderingDevice::DATA_FORMAT_R8_UINT; b = 1; break;
		case FFX_SURFACE_FORMAT_R8G8_UNORM: r = RenderingDevice::DATA_FORMAT_R8G8_UNORM; b = 2; break;
		case FFX_SURFACE_FORMAT_R32_UINT: r = RenderingDevice::DATA_FORMAT_R32_UINT; b = 4; break;
		case FFX_SURFACE_FORMAT_R32_FLOAT: r = RenderingDevice::DATA_FORMAT_R32_SFLOAT; b = 4; break;
		case FFX_SURFACE_FORMAT_R16_FLOAT: r = RenderingDevice::DATA_FORMAT_R16_SFLOAT; b = 2; break;
		case FFX_SURFACE_FORMAT_R16G16_FLOAT: r = RenderingDevice::DATA_FORMAT_R16G16_SFLOAT; b = 4; break;
		case FFX_SURFACE_FORMAT_R8G8B8A8_UNORM: r = RenderingDevice::DATA_FORMAT_R8G8B8A8_UNORM; b = 4; break;
		case FFX_SURFACE_FORMAT_R11G11B10_FLOAT: r = RenderingDevice::DATA_FORMAT_B10G11R11_UFLOAT_PACK32; b = 4; break;
		case FFX_SURFACE_FORMAT_R16G16B16A16_FLOAT: r = RenderingDevice::DATA_FORMAT_R16G16B16A16_SFLOAT; b = 8; break;
		case FFX_SURFACE_FORMAT_R32G32B32A32_UINT: r = RenderingDevice::DATA_FORMAT_R32G32B32A32_UINT; b = 16; break;
		case FFX_SURFACE_FORMAT_R32G32B32A32_FLOAT: r = RenderingDevice::DATA_FORMAT_R32G32B32A32_SFLOAT; b = 16; break;
		default: UtilityFunctions::printerr("brixelizer: no format for ", (int)f); break;
	}
	if (bytes) *bytes = b;
	return r;
}

bool RDBackend::init(RenderingDevice *p_rd, const String &p_dir) {
	rd = p_rd;
	dir = p_dir;
	arena.resize(16 << 20);
	res.push_back(std::make_unique<Res>()); // Index 0 stays the null resource.
	Ref<FileAccess> f = FileAccess::open(dir.path_join("bindings.txt"), FileAccess::READ);
	if (f.is_null()) return false;
	std::istringstream in(f->get_as_text().utf8().get_data());
	std::string w;
	Shader *cur = nullptr;
	while (in >> w) {
		if (w == "shader") {
			std::string n;
			uint32_t push;
			in >> n >> push;
			cur = &shaders[n];
			cur->push = push;
		} else {
			std::string n, k;
			uint32_t s;
			in >> n >> s >> k;
			cur->binds.push_back({ n, s, k == "ubo" ? 'u' : k == "ssbo" ? 'b' : k == "texture" ? 't' : k == "image" ? 'i' : 's' });
		}
	}
	for (int i = 0; i < 4; i++) { // 0 clamp linear, 1 clamp nearest, 2 wrap linear, 3 wrap nearest
		Ref<RDSamplerState> s;
		s.instantiate();
		RenderingDevice::SamplerFilter flt = (i & 1) ? RenderingDevice::SAMPLER_FILTER_NEAREST : RenderingDevice::SAMPLER_FILTER_LINEAR;
		RenderingDevice::SamplerRepeatMode rep = i < 2 ? RenderingDevice::SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE : RenderingDevice::SAMPLER_REPEAT_MODE_REPEAT;
		s->set_min_filter(flt);
		s->set_mag_filter(flt);
		s->set_mip_filter(flt);
		s->set_repeat_u(rep);
		s->set_repeat_v(rep);
		s->set_repeat_w(rep);
		samplers[i] = rd->sampler_create(s);
	}
	return true;
}

int RDBackend::alloc() {
	for (size_t n = 1; n < res.size(); n++)
		if (!res[n]->used) {
			*res[n] = Res();
			res[n]->used = true;
			return int(n);
		}
	res.push_back(std::make_unique<Res>());
	res.back()->used = true;
	return int(res.size() - 1);
}

RID RDBackend::buffer(uint32_t bytes, const uint8_t *data, bool zero) {
	bytes = (std::max(bytes, 16u) + 15) & ~15u;
	PackedByteArray init;
	if (data) {
		init.resize(bytes);
		memset(init.ptrw(), 0, bytes);
		memcpy(init.ptrw(), data, bytes);
	}
	RID r = rd->storage_buffer_create(bytes, init, RenderingDevice::STORAGE_BUFFER_USAGE_DISPATCH_INDIRECT);
	if (!data && zero) rd->buffer_clear(r, 0, bytes);
	owned_bytes += bytes;
	return r;
}

RID RDBackend::texture(FfxSurfaceFormat fmt, FfxResourceType type, uint32_t w, uint32_t h, uint32_t d, uint32_t mips) {
	Ref<RDTextureFormat> tf;
	tf.instantiate();
	uint32_t b = 0;
	tf->set_format(rd_format(fmt, &b));
	tf->set_texture_type(type == FFX_RESOURCE_TYPE_TEXTURE3D ? RenderingDevice::TEXTURE_TYPE_3D : RenderingDevice::TEXTURE_TYPE_2D);
	tf->set_width(w);
	tf->set_height(h);
	tf->set_depth(type == FFX_RESOURCE_TYPE_TEXTURE3D ? d : 1);
	tf->set_mipmaps(std::max(mips, 1u));
	tf->set_usage_bits(RenderingDevice::TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice::TEXTURE_USAGE_STORAGE_BIT | RenderingDevice::TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice::TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice::TEXTURE_USAGE_CAN_UPDATE_BIT);
	Ref<RDTextureView> v;
	v.instantiate();
	RID r = rd->texture_create(tf, v);
	if (r.is_valid()) {
		rd->texture_clear(r, Color(0, 0, 0, 0), 0, std::max(mips, 1u), 0, 1);
		owned_bytes += uint64_t(w) * h * (type == FFX_RESOURCE_TYPE_TEXTURE3D ? d : 1) * b;
	} else failed = true;
	return r;
}

RDBackend::Pipe *RDBackend::make_pipe(const std::string &name) {
	auto it = shaders.find(name);
	if (it == shaders.end()) {
		UtilityFunctions::printerr("brixelizer: shader missing: ", name.c_str());
		return nullptr;
	}
	PackedByteArray code = FileAccess::get_file_as_bytes(dir.path_join(String(name.c_str()) + ".spv"));
	Ref<RDShaderSPIRV> sp;
	sp.instantiate();
	sp->set_stage_bytecode(RenderingDevice::SHADER_STAGE_COMPUTE, code);
	Pipe *p = new Pipe;
	p->name = name;
	p->info = &it->second;
	p->shader = rd->shader_create_from_spirv(sp, name.c_str());
	if (p->shader.is_valid()) p->pipeline = rd->compute_pipeline_create(p->shader);
	if (!p->pipeline.is_valid()) {
		UtilityFunctions::printerr("brixelizer: pipeline failed: ", name.c_str());
		delete p;
		failed = true;
		return nullptr;
	}
	return p;
}
void RDBackend::free_pipe(Pipe *p) {
	if (!p) return;
	rd->free_rid(p->pipeline);
	rd->free_rid(p->shader);
	delete p;
}

RID RDBackend::ubo(const void *data, uint32_t bytes) {
	uint32_t size = (bytes + 15) & ~15u;
	Ring &r = ubo_rings[size];
	if (r.next == r.rids.size()) {
		r.rids.push_back(rd->uniform_buffer_create(size));
		owned_bytes += size;
	}
	RID b = r.rids[r.next++];
	PackedByteArray a;
	a.resize(size);
	memset(a.ptrw(), 0, size);
	memcpy(a.ptrw(), data, bytes);
	rd->buffer_update(b, 0, size, a);
	return b;
}

void RDBackend::frame_begin() {
	for (auto &r : ubo_rings) r.second.next = 0;
	for (auto &r : ssbo_rings) r.second.next = 0;
	dispatches = 0;
}

RID RDBackend::set_for(Pipe *p, const std::vector<RID> &rids) {
	std::vector<uint64_t> key;
	key.reserve(rids.size() + 1);
	key.push_back(p->shader.get_id());
	for (const RID &r : rids) key.push_back(r.get_id());
	auto it = sets.find(key);
	if (it != sets.end() && rd->uniform_set_is_valid(it->second)) return it->second;
	if (sets.size() > 4000) { // Never expected; keeps a mistake from growing without end.
		for (auto &s : sets)
			if (rd->uniform_set_is_valid(s.second)) rd->free_rid(s.second);
		sets.clear();
	}
	TypedArray<RDUniform> u;
	for (size_t n = 0; n < rids.size(); n++) {
		const Bind &b = p->info->binds[n];
		if (!rids[n].is_valid()) {
			UtilityFunctions::printerr("brixelizer: ", p->name.c_str(), " has nothing bound for ", b.name.c_str());
			failed = true;
			return RID();
		}
		Ref<RDUniform> un;
		un.instantiate();
		un->set_uniform_type(b.kind == 'u' ? RenderingDevice::UNIFORM_TYPE_UNIFORM_BUFFER : b.kind == 'b' ? RenderingDevice::UNIFORM_TYPE_STORAGE_BUFFER : b.kind == 't' ? RenderingDevice::UNIFORM_TYPE_TEXTURE : b.kind == 'i' ? RenderingDevice::UNIFORM_TYPE_IMAGE : RenderingDevice::UNIFORM_TYPE_SAMPLER);
		un->set_binding(b.slot);
		un->add_id(rids[n]);
		u.push_back(un);
	}
	RID s = rd->uniform_set_create(u, p->shader, 0);
	if (!s.is_valid()) {
		UtilityFunctions::printerr("brixelizer: uniform set failed: ", p->name.c_str());
		failed = true;
	}
	sets[key] = s;
	return s;
}

void RDBackend::run_simple(Pipe *p, const std::vector<std::pair<uint32_t, RID>> &in, uint32_t x, uint32_t y, uint32_t z) {
	if (!p) return;
	std::vector<RID> rids;
	for (const Bind &b : p->info->binds) {
		RID r;
		for (auto &e : in)
			if (e.first == b.slot) r = e.second;
		if (b.kind == 's') r = samplers[b.slot - 90];
		rids.push_back(r);
	}
	RID s = set_for(p, rids);
	if (!s.is_valid()) return;
	int64_t l = rd->compute_list_begin();
	rd->compute_list_bind_compute_pipeline(l, p->pipeline);
	rd->compute_list_bind_uniform_set(l, s, 0);
	rd->compute_list_dispatch(l, x, y, z);
	rd->compute_list_end();
}

static std::string narrow(const wchar_t *w) {
	std::string s;
	while (*w) s += char(*w++);
	return s;
}

FfxErrorCode RDBackend::compute(const FfxComputeJobDescription &j) {
	Pipe *p = (Pipe *)j.pipeline.pipeline;
	if (!p || failed) return FFX_ERROR_BACKEND_API_ERROR;
	const FfxPipelineState &ps = j.pipeline;
	uint32_t push[4] = { 0, 0, 0, 0 };
	std::vector<RID> rids(p->info->binds.size());
	auto buf = [&](const Bind &b, FfxResourceInternal ri, uint32_t offset, uint32_t size) -> RID {
		Res *r = get(ri);
		if (!r) return RID();
		if (r->ext.scratch) {
			// Three of these tell the shader their size with .length(), so they must be exact.
			bool exact = b.name == "rw_scratch_index_swap" || b.name == "rw_scratch_bricks_storage" || b.name == "rw_scratch_cr1_references";
			uint32_t sz = exact ? size : pow2(size);
			RID &s = scratch[{ b.name, b.name == "rw_scratch_counters" ? 0 : sz }];
			if (!s.is_valid()) s = buffer(sz);
			return s;
		}
		if (r->heap == FFX_HEAP_TYPE_UPLOAD) {
			auto k = std::make_pair(int(ri.internalIndex), (uint64_t(offset) << 32) | size);
			auto it = uploads.find(k);
			if (it != uploads.end()) return it->second;
			uint32_t sz = pow2(size);
			Ring &ring = ssbo_rings[sz];
			if (ring.next == ring.rids.size()) ring.rids.push_back(buffer(sz));
			RID d = ring.rids[ring.next++];
			uint32_t n = (size + 3) & ~3u;
			if (size_t(offset) + n > r->cpu.size()) return RID();
			PackedByteArray a;
			a.resize(n);
			memcpy(a.ptrw(), r->cpu.data() + offset, n);
			rd->buffer_update(d, 0, n, a);
			uploads[k] = d;
			return d;
		}
		if (b.name == "rw_cascade_aabbtree") push[0] = r->ext.base;
		if (b.name == "rw_cascade_brick_map") push[1] = r->ext.base;
		return r->ext.rid;
	};
	for (size_t n = 0; n < rids.size(); n++) {
		const Bind &b = p->info->binds[n];
		if (b.slot == 110) { rids[n] = geometry; continue; }
		if (b.kind == 's') { rids[n] = samplers[b.slot - 90]; continue; }
		if (b.kind == 'u') {
			for (uint32_t c = 0; c < ps.constCount; c++)
				if (ps.constantBufferBindings[c].slotIndex == b.slot) {
					RID &u = staged[j.cbs[c].data];
					if (!u.is_valid()) u = ubo(j.cbs[c].data, j.cbs[c].num32BitEntries * 4);
					rids[n] = u;
				}
		} else if (b.kind == 't') {
			for (uint32_t c = 0; c < ps.srvTextureCount; c++)
				if (ps.srvTextureBindings[c].slotIndex == b.slot)
					if (Res *r = get(j.srvTextures[c].resource)) rids[n] = r->ext.rid;
		} else if (b.kind == 'i') {
			for (uint32_t c = 0; c < ps.uavTextureCount; c++)
				if (ps.uavTextureBindings[c].slotIndex == b.slot)
					if (Res *r = get(j.uavTextures[c].resource)) rids[n] = r->ext.rid;
		} else {
			for (uint32_t c = 0; c < ps.srvBufferCount; c++)
				if (ps.srvBufferBindings[c].slotIndex == b.slot) rids[n] = buf(b, j.srvBuffers[c].resource, j.srvBuffers[c].offset, j.srvBuffers[c].size);
			for (uint32_t c = 0; c < ps.uavBufferCount; c++)
				if (ps.uavBufferBindings[c].slotIndex == b.slot) rids[n] = buf(b, j.uavBuffers[c].resource, j.uavBuffers[c].offset, j.uavBuffers[c].size);
		}
	}
	RID set = set_for(p, rids);
	if (!set.is_valid()) return FFX_ERROR_BACKEND_API_ERROR;
	Res *ind = ps.cmdSignature || j.cmdArgument.internalIndex > 0 ? get(j.cmdArgument) : nullptr;
	if (trace_left > 0) {
		trace_left--;
		UtilityFunctions::print("  ", p->name.c_str(), ind ? " indirect +" + String::num_int64(j.cmdArgumentOffset) : " " + String::num_int64(j.dimensions[0]) + "x" + String::num_int64(j.dimensions[1]) + "x" + String::num_int64(j.dimensions[2]));
	}
	if (!ind) {
		if (!j.dimensions[0] || !j.dimensions[1] || !j.dimensions[2]) return FFX_OK;
		if (j.dimensions[0] > 65535 || j.dimensions[1] > 65535 || j.dimensions[2] > 65535) {
			UtilityFunctions::printerr("brixelizer: dispatch too large in ", p->name.c_str());
			failed = true;
			return FFX_ERROR_BACKEND_API_ERROR;
		}
	}
	int64_t l = rd->compute_list_begin();
	rd->compute_list_bind_compute_pipeline(l, p->pipeline);
	rd->compute_list_bind_uniform_set(l, set, 0);
	if (p->info->push) {
		PackedByteArray a;
		a.resize(16);
		memcpy(a.ptrw(), push, 16);
		rd->compute_list_set_push_constant(l, a, 16);
	}
	if (ind) rd->compute_list_dispatch_indirect(l, ind->ext.rid, j.cmdArgumentOffset);
	else rd->compute_list_dispatch(l, j.dimensions[0], j.dimensions[1], j.dimensions[2]);
	rd->compute_list_end();
	dispatches++;
	return FFX_OK;
}

FfxErrorCode RDBackend::copy(const FfxCopyJobDescription &j) {
	Res *s = get(j.src), *d = get(j.dst);
	if (!s || !d) return FFX_ERROR_INVALID_ARGUMENT;
	if (s->desc.type != FFX_RESOURCE_TYPE_BUFFER) {
		Vector3 z, size(s->desc.width, s->desc.height, s->desc.type == FFX_RESOURCE_TYPE_TEXTURE3D ? s->desc.depth : 1);
		rd->texture_copy(s->ext.rid, d->ext.rid, z, z, size, 0, 0, 0, 0);
		return FFX_OK;
	}
	uint32_t size = j.size ? j.size : s->desc.size;
	if (d->heap == FFX_HEAP_TYPE_READBACK) {
		RID from = s->ext.rid;
		if (s->ext.scratch) {
			auto it = scratch.find({ "rw_scratch_counters", 0 });
			if (it == scratch.end()) return FFX_OK;
			from = it->second;
		}
		rd->buffer_get_data_async(from, Callable(readback_owner, "_on_readback").bind(int(j.dst.internalIndex)), j.srcOffset, size);
		return FFX_OK;
	}
	if (s->heap == FFX_HEAP_TYPE_UPLOAD) {
		if (size_t(j.srcOffset) + size > s->cpu.size()) return FFX_ERROR_OUT_OF_RANGE;
		PackedByteArray a;
		a.resize(size);
		memcpy(a.ptrw(), s->cpu.data() + j.srcOffset, size);
		rd->buffer_update(d->ext.rid, j.dstOffset + d->ext.base * 4, size, a);
		return FFX_OK;
	}
	rd->buffer_copy(s->ext.rid, d->ext.rid, j.srcOffset + s->ext.base * 4, j.dstOffset + d->ext.base * 4, size);
	return FFX_OK;
}
void RDBackend::on_readback(const PackedByteArray &data, int index) {
	if (index <= 0 || size_t(index) >= res.size() || !res[index]->used) return;
	std::vector<uint8_t> &c = res[index]->cpu;
	memcpy(c.data(), data.ptr(), std::min(c.size(), size_t(data.size())));
}

FfxErrorCode RDBackend::clear(const FfxClearFloatJobDescription &j) {
	Res *r = get(j.target);
	if (!r) return FFX_ERROR_INVALID_ARGUMENT;
	if (r->desc.type == FFX_RESOURCE_TYPE_BUFFER) rd->buffer_clear(r->ext.rid, 0, r->desc.size & ~3u);
	else rd->texture_clear(r->ext.rid, Color(j.color[0], j.color[1], j.color[2], j.color[3]), 0, std::max(r->desc.mipCount, 1u), 0, 1);
	return FFX_OK;
}

static FfxVersionNumber cb_version(FfxInterface *) { return FFX_SDK_MAKE_VERSION(1, 1, 4); }
static FfxErrorCode cb_mem(FfxInterface *, FfxUInt32, FfxEffectMemoryUsage *) { return FFX_OK; }
static FfxErrorCode cb_ctx(FfxInterface *i, FfxEffect, FfxEffectBindlessConfig *, FfxUInt32 *id) { *id = SELF->next_ctx++; return FFX_OK; }
static FfxErrorCode cb_ctx_free(FfxInterface *, FfxUInt32) { return FFX_OK; }
static FfxErrorCode cb_caps(FfxInterface *, FfxDeviceCapabilities *c) {
	memset(c, 0, sizeof(*c));
	c->maximumSupportedShaderModel = FFX_SHADER_MODEL_6_6;
	c->waveLaneCountMin = 32;
	c->waveLaneCountMax = 64;
	c->shaderStorageBufferArrayNonUniformIndexing = true; // Not needed: the arrays are merged.
	return FFX_OK;
}
static FfxErrorCode cb_create_res(FfxInterface *i, const FfxCreateResourceDescription *d, FfxUInt32 ctx, FfxResourceInternal *out) {
	RDBackend *b = SELF;
	int n = b->alloc();
	RDBackend::Res &r = *b->res[n];
	r.owned = true;
	r.ctx = ctx;
	r.desc = d->resourceDescription;
	r.heap = d->heapType;
	r.name = d->name ? d->name : L"";
	out->internalIndex = n;
	const uint32_t size = r.desc.size;
	if (r.desc.type == FFX_RESOURCE_TYPE_BUFFER) {
		if (r.heap != FFX_HEAP_TYPE_DEFAULT) {
			r.cpu.assign((size + 15) & ~15u, 0);
			return FFX_OK;
		}
		std::vector<uint8_t> init;
		if (d->initData.type == FFX_RESOURCE_INIT_DATA_TYPE_BUFFER || d->initData.type == FFX_RESOURCE_INIT_DATA_TYPE_VALUE) {
			init.assign((std::max(size, 16u) + 15) & ~15u, d->initData.type == FFX_RESOURCE_INIT_DATA_TYPE_VALUE ? d->initData.value : 0);
			if (d->initData.type == FFX_RESOURCE_INIT_DATA_TYPE_BUFFER) memcpy(init.data(), d->initData.buffer, std::min<size_t>(size, d->initData.size));
		}
		r.ext.rid = b->buffer(size, init.empty() ? nullptr : init.data());
	} else r.ext.rid = b->texture(r.desc.format, r.desc.type, r.desc.width, r.desc.height, r.desc.depth, r.desc.mipCount);
	return r.ext.rid.is_valid() ? FFX_OK : FFX_ERROR_BACKEND_API_ERROR;
}
static FfxErrorCode cb_register(FfxInterface *i, const FfxResource *in, FfxUInt32 ctx, FfxResourceInternal *out) {
	out->internalIndex = 0;
	if (!in->resource) return FFX_OK;
	RDBackend *b = SELF;
	int n = b->alloc();
	RDBackend::Res &r = *b->res[n];
	r.dynamic = true;
	r.ctx = ctx;
	r.desc = in->description;
	r.ext = *(ExtRes *)in->resource;
	r.name = in->name;
	out->internalIndex = n;
	return FFX_OK;
}
static FfxResource cb_get(FfxInterface *i, FfxResourceInternal ri) {
	FfxResource o = {};
	if (RDBackend::Res *r = SELF->get(ri)) {
		o.resource = &r->ext;
		o.description = r->desc;
		o.state = FFX_RESOURCE_STATE_UNORDERED_ACCESS;
	}
	return o;
}
static FfxErrorCode cb_unregister(FfxInterface *i, FfxCommandList, FfxUInt32 ctx) {
	for (auto &r : SELF->res)
		if (r->used && r->dynamic && r->ctx == int(ctx)) r->used = false;
	return FFX_OK;
}
static FfxErrorCode cb_static(FfxInterface *, const FfxStaticResourceDescription *, FfxUInt32) { return FFX_OK; }
static FfxResourceDescription cb_desc(FfxInterface *i, FfxResourceInternal ri) {
	RDBackend::Res *r = SELF->get(ri);
	return r ? r->desc : FfxResourceDescription{};
}
static FfxErrorCode cb_destroy(FfxInterface *i, FfxResourceInternal ri, FfxUInt32) {
	RDBackend::Res *r = SELF->get(ri);
	if (!r || !ri.internalIndex) return FFX_OK;
	if (r->owned && r->ext.rid.is_valid()) SELF->rd->free_rid(r->ext.rid);
	*r = RDBackend::Res();
	return FFX_OK;
}
static FfxErrorCode cb_map(FfxInterface *i, FfxResourceInternal ri, void **p) {
	RDBackend::Res *r = SELF->get(ri);
	if (!r || r->cpu.empty()) return FFX_ERROR_INVALID_ARGUMENT;
	*p = r->cpu.data();
	return FFX_OK;
}
static FfxErrorCode cb_unmap(FfxInterface *, FfxResourceInternal) { return FFX_OK; }
static FfxErrorCode cb_stage(FfxInterface *i, void *data, FfxUInt32 size, FfxConstantBuffer *cb) {
	RDBackend *b = SELF;
	size_t n = (size_t(size) + 255) & ~size_t(255);
	if (b->arena_at + n > b->arena.size()) b->arena_at = 0;
	if (data) memcpy(b->arena.data() + b->arena_at, data, size);
	cb->data = (uint32_t *)(b->arena.data() + b->arena_at);
	cb->num32BitEntries = size / 4;
	b->arena_at += n;
	return FFX_OK;
}
static FfxErrorCode cb_pipeline(FfxInterface *i, FfxEffect effect, FfxPass pass, uint32_t, const FfxPipelineDescription *d, FfxUInt32, FfxPipelineState *out) {
	RDBackend *b = SELF;
	std::string n = effect == FFX_EFFECT_BRIXELIZER ? std::string("ffx_brixelizer_") + BX_NAMES[pass] + (pass >= FFX_BRIXELIZER_PASS_DEBUG_INSTANCE_AABBS ? "" : "_pass") : std::string("ffx_brixelizergi_") + GI_NAMES[pass] + (b->no_specular ? "_nospec" : "");
	RDBackend::Pipe *p = b->make_pipe(n);
	if (!p) return FFX_ERROR_BACKEND_API_ERROR;
	memset(out, 0, sizeof(*out));
	out->passId = pass;
	out->pipeline = (FfxPipeline)p;
	out->cmdSignature = (FfxCommandSignature)(uintptr_t)(d->indirectWorkload ? 1 : 0);
	wcsncpy(out->name, d->name, FFX_RESOURCE_NAME_SIZE - 1);
	for (const RDBackend::Bind &bi : p->info->binds) {
		if (bi.slot == 110 || bi.kind == 's') continue;
		FfxResourceBinding fb = {};
		fb.slotIndex = bi.slot;
		for (size_t c = 0; c < bi.name.size() && c < FFX_RESOURCE_NAME_SIZE - 1; c++) fb.name[c] = bi.name[c];
		if (bi.kind == 'u') out->constantBufferBindings[out->constCount++] = fb;
		else if (bi.kind == 't') out->srvTextureBindings[out->srvTextureCount++] = fb;
		else if (bi.kind == 'i') out->uavTextureBindings[out->uavTextureCount++] = fb;
		else if (bi.slot < 40) out->srvBufferBindings[out->srvBufferCount++] = fb;
		else out->uavBufferBindings[out->uavBufferCount++] = fb;
	}
	return FFX_OK;
}
static FfxErrorCode cb_pipeline_free(FfxInterface *i, FfxPipelineState *p, FfxUInt32) {
	SELF->free_pipe((RDBackend::Pipe *)p->pipeline);
	p->pipeline = nullptr;
	return FFX_OK;
}
static FfxErrorCode cb_job(FfxInterface *i, const FfxGpuJobDescription *j) {
	SELF->jobs.push_back(*j);
	return FFX_OK;
}
static FfxErrorCode cb_execute(FfxInterface *i, FfxCommandList, FfxUInt32) {
	RDBackend *b = SELF;
	FfxErrorCode r = FFX_OK;
	for (const FfxGpuJobDescription &j : b->jobs) {
		if (b->failed) break;
		if (j.jobType == FFX_GPU_JOB_CLEAR_FLOAT) r = b->clear(j.clearJobDescriptor);
		else if (j.jobType == FFX_GPU_JOB_COPY) r = b->copy(j.copyJobDescriptor);
		else if (j.jobType == FFX_GPU_JOB_COMPUTE) r = b->compute(j.computeJobDescriptor);
		if (r != FFX_OK) {
			UtilityFunctions::printerr("brixelizer: job failed: ", narrow(j.jobLabel).c_str());
			b->failed = true;
		}
	}
	b->jobs.clear();
	b->staged.clear();
	b->uploads.clear();
	return b->failed ? FFX_ERROR_BACKEND_API_ERROR : FFX_OK;
}

void RDBackend::fill_interface(FfxInterface *o) {
	memset(o, 0, sizeof(*o));
	o->fpGetSDKVersion = cb_version;
	o->fpGetEffectGpuMemoryUsage = cb_mem;
	o->fpCreateBackendContext = cb_ctx;
	o->fpGetDeviceCapabilities = cb_caps;
	o->fpDestroyBackendContext = cb_ctx_free;
	o->fpCreateResource = cb_create_res;
	o->fpRegisterResource = cb_register;
	o->fpGetResource = cb_get;
	o->fpUnregisterResources = cb_unregister;
	o->fpRegisterStaticResource = cb_static;
	o->fpGetResourceDescription = cb_desc;
	o->fpDestroyResource = cb_destroy;
	o->fpMapResource = cb_map;
	o->fpUnmapResource = cb_unmap;
	o->fpStageConstantBufferDataFunc = cb_stage;
	o->fpCreatePipeline = cb_pipeline;
	o->fpDestroyPipeline = cb_pipeline_free;
	o->fpScheduleGpuJob = cb_job;
	o->fpExecuteGpuJobs = cb_execute;
	o->scratchBuffer = this;
	o->scratchBufferSize = sizeof(*this);
	o->device = this;
}

void RDBackend::release() {
	if (!rd) return;
	for (auto &s : sets)
		if (s.second.is_valid() && rd->uniform_set_is_valid(s.second)) rd->free_rid(s.second);
	sets.clear();
	for (auto &s : scratch) rd->free_rid(s.second);
	scratch.clear();
	for (auto *m : { &ubo_rings, &ssbo_rings }) {
		for (auto &r : *m)
			for (RID &x : r.second.rids) rd->free_rid(x);
		m->clear();
	}
	for (auto &r : res)
		if (r->used && r->owned && r->ext.rid.is_valid()) rd->free_rid(r->ext.rid);
	res.clear();
	for (RID &s : samplers) if (s.is_valid()) rd->free_rid(s);
	if (geometry.is_valid()) rd->free_rid(geometry);
	rd = nullptr;
}
