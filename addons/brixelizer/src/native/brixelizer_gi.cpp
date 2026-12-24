#include "brixelizer_gi.h"
#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <cstring>
using namespace godot;

static const uint32_t TREE_UINTS = FFX_BRIXELIZER_CASCADE_AABB_TREE_SIZE / 4;
static const uint32_t MAP_UINTS = FFX_BRIXELIZER_CASCADE_BRICK_MAP_SIZE / 4;

BrixelizerGI::~BrixelizerGI() { release(); }

FfxResource BrixelizerGI::wrap(ExtRes &e, FfxSurfaceFormat f, uint32_t rw, uint32_t rh, uint32_t rdp, FfxResourceType t) {
	FfxResource r = {};
	r.resource = e.rid.is_valid() ? &e : nullptr;
	r.description.type = t;
	r.description.format = f;
	r.description.width = rw;
	r.description.height = rh;
	r.description.depth = rdp;
	r.description.mipCount = 1;
	r.description.usage = FFX_RESOURCE_USAGE_UAV;
	r.state = FFX_RESOURCE_STATE_UNORDERED_ACCESS;
	return r;
}
FfxResource BrixelizerGI::wrap_buffer(ExtRes &e, uint32_t size, uint32_t stride) {
	FfxResource r = {};
	r.resource = &e;
	r.description.type = FFX_RESOURCE_TYPE_BUFFER;
	r.description.format = FFX_SURFACE_FORMAT_UNKNOWN;
	r.description.size = size;
	r.description.stride = stride;
	r.description.usage = FFX_RESOURCE_USAGE_UAV;
	r.state = FFX_RESOURCE_STATE_UNORDERED_ACCESS;
	return r;
}

int BrixelizerGI::add_mesh(const PackedVector3Array &v, const PackedInt32Array &idx) {
	ERR_FAIL_COND_V_MSG(ready, -1, "Add meshes before setup().");
	ERR_FAIL_COND_V(v.is_empty() || idx.is_empty() || idx.size() % 3, -1);
	Mesh m;
	m.vofs = geo.size();
	m.vcount = v.size();
	m.aabb = AABB(v[0], Vector3());
	std::vector<float> f;
	for (int64_t i = 0; i < v.size(); i++) {
		f.push_back(v[i].x);
		f.push_back(v[i].y);
		f.push_back(v[i].z);
		m.aabb.expand_to(v[i]);
	}
	for (int64_t i = 0; i < idx.size(); i++) ERR_FAIL_COND_V(idx[i] < 0 || idx[i] >= v.size(), -1);
	geo.insert(geo.end(), (uint8_t *)f.data(), (uint8_t *)(f.data() + f.size()));
	m.iofs = geo.size();
	m.icount = idx.size();
	geo.insert(geo.end(), (const uint8_t *)idx.ptr(), (const uint8_t *)(idx.ptr() + idx.size()));
	meshes.push_back(m);
	return int(meshes.size()) - 1;
}

bool BrixelizerGI::setup(const Dictionary &d) {
	ERR_FAIL_COND_V(ready || geo.empty(), false);
	RenderingDevice *rd = RenderingServer::get_singleton()->get_rendering_device();
	ERR_FAIL_COND_V(!rd, false);
	be.readback_owner = this;
	ERR_FAIL_COND_V(!be.init(rd, d["shader_dir"]), false);
	w = d["width"];
	h = d["height"];
	cascades = d.get("cascades", 4);
	voxel = d.get("voxel_size", 0.2);
	stats_on = d.get("stats", false);
	const bool spec = d.get("specular", true);
	const int quality = d.get("resolution", 2); // 0 native, 1 75 %, 2 50 %, 3 25 %
	ERR_FAIL_COND_V(cascades < 1 || cascades > 8 || w < 16 || h < 16, false);
	be.no_specular = !spec;

	be.geometry = be.buffer(geo.size(), geo.data());
	atlas.rid = be.texture(FFX_SURFACE_FORMAT_R8_UNORM, FFX_RESOURCE_TYPE_TEXTURE3D, 512, 512, 512, 1);
	aabbs.rid = be.buffer(FFX_BRIXELIZER_BRICK_AABBS_SIZE);
	const int n = cascades * 3;
	RID map = be.buffer(n * MAP_UINTS * 4), tree = be.buffer(n * TREE_UINTS * 4);
	for (int i = 0; i < n; i++) {
		maps[i].rid = map;
		maps[i].base = i * MAP_UINTS;
		trees[i].rid = tree;
		trees[i].base = i * TREE_UINTS;
	}
	scratch.scratch = true;
	auto tex = [&](FfxSurfaceFormat f) { return be.texture(f, FFX_RESOURCE_TYPE_TEXTURE2D, w, h, 1, 1); };
	for (int i = 0; i < 2; i++) {
		depth[i].rid = tex(FFX_SURFACE_FORMAT_R32_FLOAT);
		normal[i].rid = tex(FFX_SURFACE_FORMAT_R16G16B16A16_FLOAT);
	}
	motion.rid = tex(FFX_SURFACE_FORMAT_R16G16_FLOAT);
	lit.rid = tex(FFX_SURFACE_FORMAT_R16G16B16A16_FLOAT);
	out_diffuse.rid = tex(FFX_SURFACE_FORMAT_R16G16B16A16_FLOAT);
	out_specular.rid = tex(FFX_SURFACE_FORMAT_R16G16B16A16_FLOAT);
	debug_out.rid = tex(FFX_SURFACE_FORMAT_R16G16B16A16_FLOAT);
	prepare = be.make_pipe("prepare");
	copy_color = be.make_pipe("copy_color");
	if (be.failed) return false;

	bx.reset(new FfxBrixelizerContext);
	baked.reset(new FfxBrixelizerBakedUpdateDescription);
	std::unique_ptr<FfxBrixelizerContextDescription> cd(new FfxBrixelizerContextDescription);
	memset(cd.get(), 0, sizeof(*cd));
	Vector3 c = d.get("center", Vector3());
	for (int i = 0; i < 3; i++) cd->sdfCenter[i] = c[i];
	cd->numCascades = cascades;
	cd->flags = stats_on ? FfxBrixelizerContextFlags(FFX_BRIXELIZER_CONTEXT_FLAG_DEBUG_CONTEXT_READBACK_BUFFERS | FFX_BRIXELIZER_CONTEXT_FLAG_DEBUG_CASCADE_READBACK_BUFFERS) : FfxBrixelizerContextFlags(0);
	float v = voxel;
	for (int i = 0; i < cascades; i++, v *= 2.0f) {
		cd->cascadeDescs[i].flags = FfxBrixelizerCascadeFlag(FFX_BRIXELIZER_CASCADE_STATIC | FFX_BRIXELIZER_CASCADE_DYNAMIC);
		cd->cascadeDescs[i].voxelSize = v;
	}
	be.fill_interface(&cd->backendInterface);
	FfxErrorCode e = ffxBrixelizerContextCreate(cd.get(), bx.get());
	if (e != FFX_OK) {
		UtilityFunctions::printerr("ffxBrixelizerContextCreate failed ", String::num_int64(e, 16));
		return false;
	}
	geo_res.rid = be.geometry;
	uint32_t index = 0;
	FfxBrixelizerBufferDescription bd = {};
	bd.buffer = wrap_buffer(geo_res, geo.size(), 4);
	bd.outIndex = &index;
	e = ffxBrixelizerRegisterBuffers(bx.get(), &bd, 1);
	if (e != FFX_OK) {
		UtilityFunctions::printerr("ffxBrixelizerRegisterBuffers failed");
		return false;
	}
	if (d.get("gi", true)) {
		gi.reset(new FfxBrixelizerGIContext);
		FfxBrixelizerGIContextDescription gd = {};
		gd.flags = FfxBrixelizerGIFlags(FFX_BRIXELIZER_GI_FLAG_DEPTH_INVERTED | (spec ? 0 : FFX_BRIXELIZER_GI_FLAG_DISABLE_SPECULAR));
		gd.internalResolution = FfxBrixelizerGIInternalResolution(quality);
		gd.displaySize = { uint32_t(w), uint32_t(h) };
		be.fill_interface(&gd.backendInterface);
		e = ffxBrixelizerGIContextCreate(gi.get(), &gd);
		if (e != FFX_OK) {
			UtilityFunctions::printerr("ffxBrixelizerGIContextCreate failed ", String::num_int64(e, 16));
			return false;
		}
	}
	ready = !be.failed;
	return ready;
}

FfxBrixelizerInstanceID BrixelizerGI::add_instance(int mi, const Transform3D &x, bool dyn) {
	ERR_FAIL_COND_V(!ready || mi < 0 || mi >= int(meshes.size()), FFX_BRIXELIZER_INVALID_ID);
	const Mesh &m = meshes[mi];
	FfxBrixelizerInstanceID id = FFX_BRIXELIZER_INVALID_ID;
	FfxBrixelizerInstanceDescription d = {};
	d.maxCascade = cascades - 1;
	AABB a = x.xform(m.aabb);
	for (int i = 0; i < 3; i++) {
		d.aabb.min[i] = a.position[i];
		d.aabb.max[i] = a.position[i] + a.size[i];
		for (int c = 0; c < 3; c++) d.transform[i * 4 + c] = x.basis.rows[i][c];
		d.transform[i * 4 + 3] = x.origin[i];
	}
	d.indexFormat = FFX_INDEX_TYPE_UINT32;
	d.indexBufferOffset = m.iofs;
	d.triangleCount = m.icount / 3;
	d.vertexStride = 12;
	d.vertexBufferOffset = m.vofs;
	d.vertexCount = m.vcount;
	d.vertexFormat = FFX_SURFACE_FORMAT_R32G32B32_FLOAT;
	d.flags = dyn ? FFX_BRIXELIZER_INSTANCE_FLAG_DYNAMIC : FFX_BRIXELIZER_INSTANCE_FLAG_NONE;
	d.outInstanceID = &id;
	if (ffxBrixelizerCreateInstances(bx.get(), &d, 1) != FFX_OK) UtilityFunctions::printerr("ffxBrixelizerCreateInstances failed");
	return id;
}
void BrixelizerGI::remove_static(int64_t id) {
	FfxBrixelizerInstanceID i = id;
	if (ready) ffxBrixelizerDeleteInstances(bx.get(), &i, 1);
}
void BrixelizerGI::set_dynamic(const Array &pairs) {
	dynamic.clear();
	for (int i = 0; i + 1 < pairs.size(); i += 2) dynamic.push_back({ int(pairs[i]), Transform3D(pairs[i + 1]) });
}

static void store(const Projection &p, float *o) {
	for (int c = 0; c < 4; c++)
		for (int r = 0; r < 4; r++) o[c * 4 + r] = p.columns[c][r];
}

bool BrixelizerGI::render(const RID &p_depth, const RID &p_nr, const Transform3D &cam, const Projection &p_proj, const RID &p_env, const RID &p_noise) {
	if (!ready || be.failed) return false;
	RenderingDevice *rd = be.rd;
	be.frame_begin();
	// AMD works in a clip space with y up; Godot's renderer flips y for Vulkan.
	Projection proj = p_proj;
	if (proj.columns[1][1] < 0)
		for (int c = 0; c < 4; c++) proj.columns[c][1] = -proj.columns[c][1];
	float view_m[16], proj_m[16];
	store(Projection(cam.affine_inverse()), view_m);
	store(proj, proj_m);
	if (frame == 0) {
		memcpy(prev_view, view_m, 64);
		memcpy(prev_proj, proj_m, 64);
	}
	const uint32_t cur = hist, old = hist ^ 1;
	{
		struct { float inv_vp[16], prev_vp[16], v2w[16]; } u;
		Projection pv, pp;
		for (int c = 0; c < 4; c++)
			for (int r = 0; r < 4; r++) {
				pv.columns[c][r] = prev_view[c * 4 + r];
				pp.columns[c][r] = prev_proj[c * 4 + r];
			}
		store((proj * Projection(cam.affine_inverse())).inverse(), u.inv_vp);
		store(pp * pv, u.prev_vp);
		store(Projection(cam), u.v2w);
		be.run_simple(prepare, { { 0, p_depth }, { 1, p_nr }, { 40, depth[cur].rid }, { 41, normal[cur].rid }, { 42, motion.rid }, { 100, be.ubo(&u, sizeof(u)) } }, (w + 7) / 8, (h + 7) / 8, 1);
	}

	rd->capture_timestamp("bx_fields");
	for (auto &p : dynamic) add_instance(p.first, p.second, true);
	FfxBrixelizerUpdateDescription ud = {};
	auto set_resources = [&](FfxResource &sdf, FfxResource &ab) {
		sdf = wrap(atlas, FFX_SURFACE_FORMAT_R8_UNORM, 512, 512, 512, FFX_RESOURCE_TYPE_TEXTURE3D);
		ab = wrap_buffer(aabbs, FFX_BRIXELIZER_BRICK_AABBS_SIZE, 4);
	};
	set_resources(ud.resources.sdfAtlas, ud.resources.brickAABBs);
	for (int i = 0; i < cascades * 3; i++) {
		ud.resources.cascadeResources[i].aabbTree = wrap_buffer(trees[i], FFX_BRIXELIZER_CASCADE_AABB_TREE_SIZE, 4);
		ud.resources.cascadeResources[i].brickMap = wrap_buffer(maps[i], FFX_BRIXELIZER_CASCADE_BRICK_MAP_SIZE, 4);
	}
	ud.frameIndex = frame;
	Vector3 center = params.get("center", Vector3());
	for (int i = 0; i < 3; i++) ud.sdfCenter[i] = center[i];
	ud.maxReferences = uint32_t(int64_t(params.get("max_references", 1 << 20)));
	ud.triangleSwapSize = uint32_t(int64_t(params.get("triangle_swap", 16 << 20)));
	ud.maxBricksPerBake = uint32_t(int64_t(params.get("max_bricks", 1 << 14)));
	size_t scratch_size = 0;
	ud.outScratchBufferSize = &scratch_size;
	if (stats_on) ud.outStats = &stats;
	const uint32_t start = 2 * cascades, end = 3 * cascades - 1;
	const float eps = params.get("solve_eps", 0.5), pushoff = params.get("ray_pushoff", 0.25);
	const int debug = params.get("debug", -1); // 0..5: AMD's distance field views; 10, 11: radiance and irradiance caches
	FfxBrixelizerDebugVisualizationDescription dv = {};
	if (debug >= 0 && debug < 10) {
		store(Projection(cam), dv.inverseViewMatrix);
		store(proj.inverse(), dv.inverseProjectionMatrix);
		dv.debugState = FfxBrixelizerTraceDebugModes(debug);
		dv.startCascadeIndex = start;
		dv.endCascadeIndex = end;
		dv.sdfSolveEps = eps;
		dv.tMin = 0;
		dv.tMax = params.get("debug_tmax", 12.0);
		dv.renderWidth = w;
		dv.renderHeight = h;
		dv.output = wrap(debug_out, FFX_SURFACE_FORMAT_R16G16B16A16_FLOAT, w, h, 1, FFX_RESOURCE_TYPE_TEXTURE2D);
		dv.commandList = (FfxCommandList)1;
		ud.debugVisualizationDesc = &dv;
	}
	FfxErrorCode e = ffxBrixelizerBakeUpdate(bx.get(), &ud, baked.get());
	if (e != FFX_OK) {
		UtilityFunctions::printerr("ffxBrixelizerBakeUpdate failed ", String::num_int64(e, 16));
		return false;
	}
	e = ffxBrixelizerUpdate(bx.get(), baked.get(), wrap_buffer(scratch, uint32_t(scratch_size), 4), (FfxCommandList)1);
	if (e != FFX_OK) {
		UtilityFunctions::printerr("ffxBrixelizerUpdate failed ", String::num_int64(e, 16));
		return false;
	}

	rd->capture_timestamp("bx_gi");
	FfxBrixelizerRawContext *raw = nullptr;
	ffxBrixelizerGetRawContext(bx.get(), &raw);
	env.rid = p_env;
	noise.rid = p_noise;
	const auto T2 = FFX_RESOURCE_TYPE_TEXTURE2D;
	const auto F16 = FFX_SURFACE_FORMAT_R16G16B16A16_FLOAT;
	if (gi && int64_t(frame) >= int64_t(params.get("gi_from_frame", 0))) {
		std::unique_ptr<FfxBrixelizerGIDispatchDescription> gd(new FfxBrixelizerGIDispatchDescription);
		memset(gd.get(), 0, sizeof(*gd));
		memcpy(&gd->view, view_m, 64);
		memcpy(&gd->projection, proj_m, 64);
		memcpy(&gd->prevView, prev_view, 64);
		memcpy(&gd->prevProjection, prev_proj, 64);
		for (int i = 0; i < 3; i++) gd->cameraPosition[i] = cam.origin[i];
		gd->startCascade = start;
		gd->endCascade = end;
		gd->rayPushoff = gd->specularRayPushoff = pushoff;
		gd->sdfSolveEps = gd->specularSDFSolveEps = eps;
		gd->tMin = 0;
		gd->tMax = 10000;
		gd->environmentMap = wrap(env, F16, 64, 64, 1, FFX_RESOURCE_TYPE_TEXTURE_CUBE);
		gd->prevLitOutput = wrap(lit, F16, w, h, 1, T2);
		gd->depth = wrap(depth[cur], FFX_SURFACE_FORMAT_R32_FLOAT, w, h, 1, T2);
		gd->historyDepth = wrap(depth[old], FFX_SURFACE_FORMAT_R32_FLOAT, w, h, 1, T2);
		gd->normal = wrap(normal[cur], F16, w, h, 1, T2);
		gd->historyNormal = wrap(normal[old], F16, w, h, 1, T2);
		gd->roughness = wrap(normal[cur], F16, w, h, 1, T2);
		gd->motionVectors = wrap(motion, FFX_SURFACE_FORMAT_R16G16_FLOAT, w, h, 1, T2);
		gd->noiseTexture = wrap(noise, FFX_SURFACE_FORMAT_R8G8_UNORM, 128, 128, 1, T2);
		gd->normalsUnpackMul = 1;
		gd->normalsUnpackAdd = 0;
		gd->isRoughnessPerceptual = true;
		gd->roughnessChannel = 3;
		gd->roughnessThreshold = 0.9f;
		gd->environmentMapIntensity = params.get("env_intensity", 1.0);
		gd->motionVectorScale = { 1, 1 };
		set_resources(gd->sdfAtlas, gd->bricksAABBs);
		for (int i = 0; i < cascades * 3; i++) {
			gd->cascadeAABBTrees[i] = ud.resources.cascadeResources[i].aabbTree;
			gd->cascadeBrickMaps[i] = ud.resources.cascadeResources[i].brickMap;
		}
		gd->outputDiffuseGI = wrap(out_diffuse, F16, w, h, 1, T2);
		gd->outputSpecularGI = wrap(out_specular, F16, w, h, 1, T2);
		gd->brixelizerContext = raw;
		e = ffxBrixelizerGIContextDispatch(gi.get(), gd.get(), (FfxCommandList)1);
		if (e != FFX_OK) {
			UtilityFunctions::printerr("ffxBrixelizerGIContextDispatch failed ", String::num_int64(e, 16));
			return false;
		}
		if (debug >= 10) {
			std::unique_ptr<FfxBrixelizerGIDebugDescription> dd(new FfxBrixelizerGIDebugDescription);
			memset(dd.get(), 0, sizeof(*dd));
			memcpy(&dd->view, view_m, 64);
			memcpy(&dd->projection, proj_m, 64);
			dd->startCascade = start;
			dd->endCascade = end;
			dd->outputSize[0] = w;
			dd->outputSize[1] = h;
			dd->debugMode = FfxBrixelizerGIDebugMode(debug - 10);
			dd->normalsUnpackMul = 1;
			dd->depth = gd->depth;
			dd->normal = gd->normal;
			dd->sdfAtlas = gd->sdfAtlas;
			dd->bricksAABBs = gd->bricksAABBs;
			for (int i = 0; i < 24; i++) {
				dd->cascadeAABBTrees[i] = gd->cascadeAABBTrees[i];
				dd->cascadeBrickMaps[i] = gd->cascadeBrickMaps[i];
			}
			dd->outputDebug = wrap(debug_out, F16, w, h, 1, T2);
			dd->brixelizerContext = raw;
			ffxBrixelizerGIContextDebugVisualization(gi.get(), dd.get(), (FfxCommandList)1);
		}
	}
	rd->capture_timestamp("bx_end");
	memcpy(prev_view, view_m, 64);
	memcpy(prev_proj, proj_m, 64);
	hist ^= 1;
	frame++;
	return !be.failed;
}

void BrixelizerGI::capture_color(const RID &color) {
	if (ready && !be.failed) be.run_simple(copy_color, { { 0, color }, { 40, lit.rid } }, (w + 7) / 8, (h + 7) / 8, 1);
}

RID BrixelizerGI::get_texture(const String &n) {
	if (n == "diffuse") return out_diffuse.rid;
	if (n == "specular") return out_specular.rid;
	if (n == "debug") return debug_out.rid;
	if (n == "normal") return normal[hist ^ 1].rid;
	if (n == "motion") return motion.rid;
	return lit.rid;
}

Dictionary BrixelizerGI::get_stats() {
	Dictionary d;
	d["frame"] = frame;
	d["dispatches"] = be.dispatches;
	d["owned_mb"] = double(be.owned_bytes) / 1048576.0;
	d["uniform_sets"] = int64_t(be.sets.size());
	d["failed"] = be.failed;
	d["cascade"] = stats.cascadeIndex;
	auto cas = [](const FfxBrixelizerCascadeStats &c) { return Vector3i(c.trianglesAllocated, c.referencesAllocated, c.bricksAllocated); };
	d["static_tri_ref_brick"] = cas(stats.staticCascadeStats);
	d["dynamic_tri_ref_brick"] = cas(stats.dynamicCascadeStats);
	d["free_bricks"] = stats.contextStats.freeBricks;
	d["alloc_tried"] = stats.contextStats.brickAllocationsAttempted;
	d["alloc_ok"] = stats.contextStats.brickAllocationsSucceeded;
	d["cleared"] = stats.contextStats.bricksCleared;
	d["merged"] = stats.contextStats.bricksMerged;
	return d;
}

void BrixelizerGI::release() {
	if (!be.rd) return;
	if (gi && ready) ffxBrixelizerGIContextDestroy(gi.get());
	if (bx && ready) ffxBrixelizerContextDestroy(bx.get());
	be.free_pipe(prepare);
	be.free_pipe(copy_color);
	prepare = copy_color = nullptr;
	RenderingDevice *rd = be.rd;
	RID map = maps[0].rid, tree = trees[0].rid;
	be.release(); // Frees uniform sets first.
	for (RID r : { atlas.rid, aabbs.rid, map, tree, depth[0].rid, depth[1].rid, normal[0].rid, normal[1].rid, motion.rid, lit.rid, out_diffuse.rid, out_specular.rid, debug_out.rid })
		if (r.is_valid()) rd->free_rid(r);
	ready = false;
}

void BrixelizerGI::_bind_methods() {
	ClassDB::bind_method(D_METHOD("add_mesh", "vertices", "indices"), &BrixelizerGI::add_mesh);
	ClassDB::bind_method(D_METHOD("setup", "options"), &BrixelizerGI::setup);
	ClassDB::bind_method(D_METHOD("add_static", "mesh", "transform"), &BrixelizerGI::add_static);
	ClassDB::bind_method(D_METHOD("remove_static", "id"), &BrixelizerGI::remove_static);
	ClassDB::bind_method(D_METHOD("set_dynamic", "mesh_transform_pairs"), &BrixelizerGI::set_dynamic);
	ClassDB::bind_method(D_METHOD("set_params", "params"), &BrixelizerGI::set_params);
	ClassDB::bind_method(D_METHOD("render", "depth", "normal_roughness", "camera", "projection", "environment", "noise"), &BrixelizerGI::render);
	ClassDB::bind_method(D_METHOD("capture_color", "color"), &BrixelizerGI::capture_color);
	ClassDB::bind_method(D_METHOD("get_texture", "name"), &BrixelizerGI::get_texture);
	ClassDB::bind_method(D_METHOD("get_stats"), &BrixelizerGI::get_stats);
	ClassDB::bind_method(D_METHOD("trace", "dispatches"), &BrixelizerGI::trace);
	ClassDB::bind_method(D_METHOD("release"), &BrixelizerGI::release);
	ClassDB::bind_method(D_METHOD("_on_readback", "data", "index"), &BrixelizerGI::_on_readback);
}
