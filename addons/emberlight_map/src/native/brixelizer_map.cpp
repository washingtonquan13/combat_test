#include "brixelizer_map.h"
#include <FidelityFX/host/ffx_brixelizer_raw.h>
#include <godot_cpp/classes/rd_texture_format.hpp>
#include <godot_cpp/classes/rd_texture_view.hpp>
#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <algorithm>
#include <chrono>
#include <cstring>
using namespace godot;

static const uint32_t TREE_UINTS = FFX_BRIXELIZER_CASCADE_AABB_TREE_SIZE / 4;
static const uint32_t MAP_UINTS = FFX_BRIXELIZER_CASCADE_BRICK_MAP_SIZE / 4;
static const int RES = 64; // colour cells per side, the same cells as the map's
static const uint32_t COLOR_BYTES = RES * RES * RES * 4; // one size level
static const uint32_t LEAF_BYTES = 64 + COLOR_BYTES; // one size level: a bit for each block of 8 x 8 x 8 cells that has any, then the cells
static const int64_t LEAF_ID = int64_t(1) << 40; // the numbers of placed leaves start here

BrixelizerMap::~BrixelizerMap() { release(); }

FfxResource BrixelizerMap::wrap(ExtRes &e, FfxSurfaceFormat f, uint32_t rw, uint32_t rh, uint32_t rdp, FfxResourceType t) {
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
FfxResource BrixelizerMap::wrap_buffer(ExtRes &e, uint32_t size, uint32_t stride) {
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

int BrixelizerMap::add_mesh(const PackedVector3Array &v, const PackedInt32Array &idx) {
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

void BrixelizerMap::update_mesh(int mi, const PackedVector3Array &v) {
	ERR_FAIL_COND(mi < 0 || mi >= int(meshes.size()) || v.size() != int64_t(meshes[mi].vcount));
	Mesh &m = meshes[mi];
	std::vector<float> f(v.size() * 3);
	m.aabb = AABB(v[0], Vector3());
	for (int64_t i = 0; i < v.size(); i++) {
		for (int k = 0; k < 3; k++) f[i * 3 + k] = v[i][k];
		m.aabb.expand_to(v[i]);
	}
	reshaped.emplace_back(mi, std::move(f));
}

bool BrixelizerMap::setup(const Dictionary &d) {
	ERR_FAIL_COND_V(ready || geo.empty(), false);
	RenderingDevice *rd = RenderingServer::get_singleton()->get_rendering_device();
	ERR_FAIL_COND_V(!rd, false);
	be.readback_owner = this;
	ERR_FAIL_COND_V(!be.init(rd, d["shader_dir"]), false);
	cascades = d.get("cascades", 4);
	voxel = d.get("voxel_size", 0.2);
	stats_on = d.get("stats", false);
	max_refs = uint32_t(int64_t(d.get("max_references", 1 << 20)));
	tri_swap = uint32_t(int64_t(d.get("triangle_swap", 16 << 20)));
	max_bricks = uint32_t(int64_t(d.get("max_bricks", 1 << 14)));
	ERR_FAIL_COND_V(cascades < 1 || cascades > 8, false);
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
	colors = be.buffer(COLOR_BYTES * cascades);
	if (!leaves.empty()) leaf_cells = be.buffer(LEAF_BYTES * cascades);
	info = rd->uniform_buffer_create(8 * 48);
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
	ready = !be.failed;
	return ready;
}

uint32_t BrixelizerMap::add_instance(int mi, const Transform3D &x, bool dyn) {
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
int64_t BrixelizerMap::add_static(int mesh, const Transform3D &x, const Color &c) {
	const uint32_t id = add_instance(mesh, x, false);
	if (id != FFX_BRIXELIZER_INVALID_ID) placed.push_back({ id, mesh, x, c });
	placed_now.reset();
	version++;
	return id;
}
int BrixelizerMap::add_leaves(const PackedVector3Array &v, const PackedInt32Array &idx, const PackedVector2Array &uv, const PackedByteArray &rgba, int w, int h, float threshold) {
	ERR_FAIL_COND_V_MSG(ready, -1, "Add leaves before setup().");
	ERR_FAIL_COND_V(v.is_empty() || idx.size() < 3 || uv.size() != v.size() || w < 1 || h < 1 || rgba.size() < int64_t(w) * h * 4, -1);
	Leaves l;
	l.aabb = AABB(v[0], Vector3());
	double all = 0;
	for (int64_t t = 0; t + 2 < idx.size(); t += 3) {
		for (int k = 0; k < 3; k++) {
			ERR_FAIL_COND_V(idx[t + k] < 0 || idx[t + k] >= v.size(), -1);
			l.aabb.expand_to(v[idx[t + k]]);
		}
		all += (v[idx[t + 1]] - v[idx[t]]).cross(v[idx[t + 2]] - v[idx[t]]).length() * 0.5;
	}
	ERR_FAIL_COND_V(all <= 0, -1);
	const float wide = MAX(l.aabb.get_longest_axis_size(), 1e-3f);
	const int parts[3] = { 24, 12, 6 };
	std::vector<Vector3> sum[3];
	std::vector<float> area[3];
	for (int k = 0; k < 3; k++) {
		l.apart[k] = wide / parts[k];
		sum[k].resize(parts[k] * parts[k] * parts[k]);
		area[k].resize(sum[k].size(), 0.0f);
	}
	Vector3 tone;
	double on = 0;
	uint32_t s = 0;
	for (int64_t t = 0; t + 2 < idx.size(); t += 3) {
		const Vector3 a = v[idx[t]], b = v[idx[t + 1]], c = v[idx[t + 2]];
		const float one = (b - a).cross(c - a).length() * 0.5f;
		const int n = CLAMP(int(one / all * 60000.0) + 1, 1, 256);
		for (int i = 0; i < n; i++, s++) {
			float x = Math::fposmod(double(s) * 0.7548776662466927, 1.0), y = Math::fposmod(double(s) * 0.5698402909980532, 1.0);
			if (x + y > 1) {
				x = 1 - x;
				y = 1 - y;
			}
			const Vector2 q = uv[idx[t]] * (1 - x - y) + uv[idx[t + 1]] * x + uv[idx[t + 2]] * y;
			const int px = CLAMP(int(Math::fposmod(q.x, real_t(1)) * w), 0, w - 1), py = CLAMP(int(Math::fposmod(q.y, real_t(1)) * h), 0, h - 1);
			const uint8_t *o = rgba.ptr() + (int64_t(py) * w + px) * 4;
			if (o[3] < threshold * 255.0f) continue;
			const float share = one / n;
			const Color col = Color(o[0] / 255.0f, o[1] / 255.0f, o[2] / 255.0f).srgb_to_linear();
			tone += Vector3(col.r, col.g, col.b) * share;
			on += share;
			const Vector3 p = a * (1 - x - y) + b * x + c * y;
			for (int k = 0; k < 3; k++) {
				const Vector3 g = (p - l.aabb.position) / l.apart[k];
				const int m = parts[k], at = CLAMP(int(g.x), 0, m - 1) + m * (CLAMP(int(g.y), 0, m - 1) + m * CLAMP(int(g.z), 0, m - 1));
				sum[k][at] += p * share;
				area[k][at] += share;
			}
		}
	}
	if (on <= 0) return -1;
	l.color = Color(tone.x / on, tone.y / on, tone.z / on);
	for (int k = 0; k < 3; k++)
		for (size_t i = 0; i < area[k].size(); i++)
			if (area[k][i] > 0) l.points[k].push_back({ sum[k][i] / area[k][i], area[k][i] });
	leaves.push_back(std::move(l));
	return int(leaves.size()) - 1;
}
Color BrixelizerMap::get_leaves_color(int kind) const {
	ERR_FAIL_COND_V(kind < 0 || kind >= int(leaves.size()), Color());
	return leaves[kind].color;
}
int64_t BrixelizerMap::add_static_leaves(int kind, const Transform3D &x, const Color &c) {
	ERR_FAIL_COND_V(kind < 0 || kind >= int(leaves.size()), -1);
	const int64_t id = LEAF_ID + (leaves_next++ & 0x7fffffff);
	leaves_placed.push_back({ uint32_t(id - LEAF_ID), kind, x, c });
	leaves_now.reset();
	version++;
	return id;
}
void BrixelizerMap::remove_static(int64_t id) {
	if (id >= LEAF_ID) {
		const uint32_t which = uint32_t(id - LEAF_ID);
		leaves_placed.erase(std::remove_if(leaves_placed.begin(), leaves_placed.end(), [&](const Placed &p) { return p.id == which; }), leaves_placed.end());
		leaves_now.reset();
		version++;
		return;
	}
	FfxBrixelizerInstanceID i = id;
	if (ready) ffxBrixelizerDeleteInstances(bx.get(), &i, 1);
	placed.erase(std::remove_if(placed.begin(), placed.end(), [&](const Placed &p) { return p.id == i; }), placed.end());
	placed_now.reset();
	version++;
}
void BrixelizerMap::set_dynamic(const Array &a) {
	dynamic.clear();
	for (int i = 0; i + 1 < a.size(); i += 2) dynamic.push_back({ 0, int(a[i]), Transform3D(a[i + 1]), Color() });
}

static float point_triangle(const Vector3 &p, const Vector3 &a, const Vector3 &b, const Vector3 &c) { // squared distance
	const Vector3 ab = b - a, ac = c - a, ap = p - a;
	const float d1 = ab.dot(ap), d2 = ac.dot(ap);
	if (d1 <= 0 && d2 <= 0) return ap.length_squared();
	const Vector3 bp = p - b;
	const float d3 = ab.dot(bp), d4 = ac.dot(bp);
	if (d3 >= 0 && d4 <= d3) return bp.length_squared();
	const float vc = d1 * d4 - d3 * d2;
	if (vc <= 0 && d1 >= 0 && d3 <= 0) return (ap - ab * (d1 / (d1 - d3))).length_squared();
	const Vector3 cp = p - c;
	const float d5 = ab.dot(cp), d6 = ac.dot(cp);
	if (d6 >= 0 && d5 <= d6) return cp.length_squared();
	const float vb = d5 * d2 - d1 * d6;
	if (vb <= 0 && d2 >= 0 && d6 <= 0) return (ap - ac * (d2 / (d2 - d6))).length_squared();
	const float va = d3 * d6 - d5 * d4;
	if (va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0) return (bp - (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))).length_squared();
	const Vector3 n = ab.cross(ac);
	const float l = n.length_squared();
	return l > 0 ? n.dot(ap) * n.dot(ap) / l : ap.length_squared();
}

Vector3 BrixelizerMap::color_corner(const Vector3 &center, int c) const {
	const float v = voxel * float(1 << c), step = v * 8;
	return (center / step).round() * step - Vector3(1, 1, 1) * (v * RES * 0.5f);
}

// Mean colour of the surfaces in and near every cell of one size level. One colour per instance goes in.
// Runs on the painter thread: reads only what never changes after setup (geo, meshes of static things) and its own job.
void BrixelizerMap::paint(ColorJob &j) const {
	const auto t0 = std::chrono::steady_clock::now();
	const Vector3 low = j.min;
	std::vector<Vector3> sum(RES * RES * RES);
	std::vector<float> weight(RES * RES * RES, 0.0f);
	const float v = voxel * float(1 << j.level), reach = v * 0.9f;
	for (const Placed &p : *j.placed) {
		const Mesh &m = meshes[p.mesh];
		AABB box = p.x.xform(m.aabb).grow(reach);
		if (!box.intersects(AABB(low, Vector3(1, 1, 1) * (v * RES)))) continue;
		const float *vert = (const float *)(geo.data() + m.vofs);
		const uint32_t *idx = (const uint32_t *)(geo.data() + m.iofs);
		for (uint32_t t = 0; t + 2 < m.icount; t += 3) {
			Vector3 q[3];
			Vector3 lo(1e9, 1e9, 1e9), hi(-1e9, -1e9, -1e9);
			for (int k = 0; k < 3; k++) {
				const float *f = vert + idx[t + k] * 3;
				q[k] = (p.x.xform(Vector3(f[0], f[1], f[2])) - low) / v;
				lo = lo.min(q[k]);
				hi = hi.max(q[k]);
			}
			int a[3], b[3];
			for (int k = 0; k < 3; k++) {
				a[k] = std::max(0, int(Math::floor(lo[k] - 0.9f)));
				b[k] = std::min(RES - 1, int(Math::floor(hi[k] + 0.9f)));
			}
			for (int z = a[2]; z <= b[2]; z++)
				for (int y = a[1]; y <= b[1]; y++)
					for (int x = a[0]; x <= b[0]; x++) {
						const float d2 = point_triangle(Vector3(x + 0.5f, y + 0.5f, z + 0.5f), q[0], q[1], q[2]);
						if (d2 > 0.81f) continue;
						const float w = 1.0f - Math::sqrt(d2) / 0.9f + 1e-3f;
						const int i = x + RES * (y + RES * z);
						sum[i] += Vector3(p.color.r, p.color.g, p.color.b) * w;
						weight[i] += w;
					}
		}
	}
	j.out.resize(int64_t(COLOR_BYTES));
	uint8_t *o = j.out.ptrw();
	for (size_t i = 0; i < sum.size(); i++) // square root: finer steps for dark colours
		for (int k = 0; k < 4; k++) o[i * 4 + k] = weight[i] <= 0 ? 0 : k == 3 ? 255 : uint8_t(CLAMP(Math::sqrt(sum[i][k] / weight[i]) * 255.0f + 0.5f, 0.0f, 255.0f));
	if (leaf_cells.is_valid()) paint_leaves(j);
	j.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
}
// How much light the leaves of a cell take from a ray that crosses it, and their colour. Leaves are taken to face every way,
// so a ray meets half of their area. Runs on the painter thread, as paint() does.
void BrixelizerMap::paint_leaves(ColorJob &j) const {
	j.leaf_out.resize(int64_t(LEAF_BYTES));
	uint8_t *o = j.leaf_out.ptrw();
	memset(o, 0, LEAF_BYTES);
	if (!j.leaves || j.leaves->empty()) return;
	std::vector<Vector3> sum(RES * RES * RES);
	std::vector<float> area(RES * RES * RES, 0.0f);
	const float v = voxel * float(1 << j.level);
	const AABB here(j.min, Vector3(1, 1, 1) * (v * RES));
	for (const Placed &p : *j.leaves) {
		const Leaves &l = leaves[p.mesh];
		if (!p.x.xform(l.aabb).grow(v).intersects(here)) continue;
		const float size = Math::pow(Math::abs(p.x.basis.determinant()), real_t(1.0 / 3.0));
		int k = 2; // the fewest points that still lie closer than the cells
		while (k > 0 && l.apart[k] * size > v) k--;
		const float r = 0.5f * MAX(1.0f, l.apart[k] * size / v); // a point's share is spread over a cube this wide, in cells
		const Vector3 tone(p.color.r, p.color.g, p.color.b);
		for (const LeafPoint &q : l.points[k]) {
			const Vector3 g = (p.x.xform(q.p) - j.min) / v;
			int a[3], b[3];
			for (int i = 0; i < 3; i++) {
				a[i] = MAX(0, int(Math::floor(g[i] - r)));
				b[i] = MIN(RES - 1, int(Math::floor(g[i] + r)));
			}
			const float dense = q.area * size * size / (8.0f * r * r * r);
			for (int z = a[2]; z <= b[2]; z++) {
				const float wz = MIN(g.z + r, z + 1.0f) - MAX(g.z - r, float(z));
				for (int y = a[1]; y <= b[1]; y++) {
					const float wy = wz * (MIN(g.y + r, y + 1.0f) - MAX(g.y - r, float(y)));
					for (int x = a[0]; x <= b[0]; x++) {
						const float part = dense * wy * (MIN(g.x + r, x + 1.0f) - MAX(g.x - r, float(x)));
						if (part <= 0) continue;
						const int i = x + RES * (y + RES * z);
						area[i] += part;
						sum[i] += tone * part;
					}
				}
			}
		}
	}
	uint32_t *block = (uint32_t *)o;
	for (int i = 0; i < RES * RES * RES; i++) {
		if (area[i] <= 0) continue;
		const int a = int(Math::sqrt(1.0f - Math::exp(-0.5f * area[i] / (v * v))) * 255.0f + 0.5f); // square root: finer steps for thin foliage
		if (a < 1) continue;
		uint8_t *c = o + 64 + i * 4;
		for (int k = 0; k < 3; k++) c[k] = uint8_t(CLAMP(Math::sqrt(sum[i][k] / area[i]) * 255.0f + 0.5f, 0.0f, 255.0f));
		c[3] = uint8_t(MIN(a, 255));
		const int n = ((i % RES) >> 3) + 8 * (((i / RES) % RES) >> 3) + 64 * ((i / (RES * RES)) >> 3);
		block[n >> 5] |= 1u << (n & 31);
	}
}
void BrixelizerMap::paint_loop() {
	std::unique_lock<std::mutex> l(lock);
	while (true) {
		wake.wait(l, [&] { return quit || (job.level >= 0 && !job.done); });
		if (quit) return;
		l.unlock(); // the job is left alone by the other side until done is set
		paint(job);
		l.lock();
		job.done = true;
	}
}
void BrixelizerMap::use_colors(const ColorJob &j) { // the new colours and their place come into use together
	be.rd->buffer_update(colors, uint32_t(j.level) * COLOR_BYTES, COLOR_BYTES, j.out);
	if (leaf_cells.is_valid()) be.rd->buffer_update(leaf_cells, uint32_t(j.level) * LEAF_BYTES, LEAF_BYTES, j.leaf_out);
	color_min[j.level] = j.min;
	color_version[j.level] = j.version;
	color_ms = j.ms;
}
void BrixelizerMap::update_colors(const Vector3 &center) {
	if (!placed_now) placed_now = std::make_shared<const std::vector<Placed>>(placed);
	if (!leaves_now) leaves_now = std::make_shared<const std::vector<Placed>>(leaves_placed);
	if (!painter.joinable()) { // the first time, all at once: there is nothing older to show
		for (int c = 0; c < cascades; c++) {
			ColorJob j;
			j.level = c;
			j.min = color_corner(center, c);
			j.version = version;
			j.placed = placed_now;
			j.leaves = leaves_now;
			paint(j);
			use_colors(j);
		}
		painter = std::thread(&BrixelizerMap::paint_loop, this);
		return;
	}
	if (busy) {
		{
			std::lock_guard<std::mutex> l(lock);
			if (!job.done) return;
		}
		use_colors(job);
		job.level = -1;
		busy = false;
		return; // one thing a frame
	}
	for (int c = 0; c < cascades; c++) {
		const Vector3 m = color_corner(center, c);
		if (m == color_min[c] && color_version[c] == version) continue;
		{
			std::lock_guard<std::mutex> l(lock);
			job.min = m;
			job.version = version;
			job.placed = placed_now;
			job.leaves = leaves_now;
			job.done = false;
			job.level = c;
		}
		busy = true;
		wake.notify_one();
		return;
	}
}

bool BrixelizerMap::update(const Vector3 &center) {
	if (!ready || be.failed) return false;
	RenderingDevice *rd = be.rd;
	auto t_last = std::chrono::steady_clock::now();
	auto T = [&](int i) { const auto n = std::chrono::steady_clock::now(); part_ms[i] = std::chrono::duration<double, std::milli>(n - t_last).count(); t_last = n; };
	be.frame_begin();
	rd->capture_timestamp("bx_map");
	for (auto &q : reshaped) {
		PackedByteArray b;
		b.resize(q.second.size() * 4);
		memcpy(b.ptrw(), q.second.data(), b.size());
		rd->buffer_update(be.geometry, meshes[q.first].vofs, b.size(), b);
	}
	reshaped.clear();
	for (auto &p : dynamic) add_instance(p.mesh, p.x, true);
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
	for (int i = 0; i < 3; i++) ud.sdfCenter[i] = center[i];
	ud.maxReferences = max_refs;
	ud.triangleSwapSize = tri_swap;
	ud.maxBricksPerBake = max_bricks;
	size_t scratch_size = 0;
	ud.outScratchBufferSize = &scratch_size;
	if (stats_on) ud.outStats = &stats;
	FfxErrorCode e = ffxBrixelizerBakeUpdate(bx.get(), &ud, baked.get());
	if (e != FFX_OK) {
		UtilityFunctions::printerr("ffxBrixelizerBakeUpdate failed ", String::num_int64(e, 16));
		return false;
	}
	T(0);
	e = ffxBrixelizerUpdate(bx.get(), baked.get(), wrap_buffer(scratch, uint32_t(scratch_size), 4), (FfxCommandList)1);
	if (e != FFX_OK) {
		UtilityFunctions::printerr("ffxBrixelizerUpdate failed ", String::num_int64(e, 16));
		return false;
	}

	T(1);
	update_colors(center);
	T(2);
	FfxBrixelizerRawContext *raw = nullptr;
	ffxBrixelizerGetRawContext(bx.get(), &raw);
	std::unique_ptr<FfxBrixelizerContextInfo> ci(new FfxBrixelizerContextInfo);
	ffxBrixelizerRawContextGetInfo(raw, ci.get());
	PackedByteArray b;
	b.resize(8 * 48);
	memset(b.ptrw(), 0, b.size());
	for (int i = 0; i < cascades; i++) { // the merged cascades: static and moving things together
		const FfxBrixelizerCascadeInfo &c = ci->cascades[2 * cascades + i];
		float f[4] = { c.grid_min[0], c.grid_min[1], c.grid_min[2], c.voxel_size };
		uint32_t u[4] = { c.clipmap_offset[0], c.clipmap_offset[1], c.clipmap_offset[2], c.is_enabled };
		float m[4] = { float(color_min[i].x), float(color_min[i].y), float(color_min[i].z), 0 };
		memcpy(b.ptrw() + i * 16, f, 16);
		memcpy(b.ptrw() + 128 + i * 16, u, 16);
		memcpy(b.ptrw() + 256 + i * 16, m, 16);
	}
	rd->buffer_update(info, 0, b.size(), b);
	rd->capture_timestamp("bx_map_end");
	T(3);
	frame++;
	return !be.failed;
}

Dictionary BrixelizerMap::get_map() {
	Dictionary d;
	d["atlas"] = atlas.rid;
	d["aabbs"] = aabbs.rid;
	d["maps"] = maps[0].rid;
	d["trees"] = trees[0].rid;
	d["colors"] = colors;
	d["info"] = info;
	if (leaf_cells.is_valid()) d["leaves"] = leaf_cells;
	d["cascades"] = cascades;
	d["voxel"] = voxel;
	return d;
}

Dictionary BrixelizerMap::get_stats() {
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
	d["color_ms"] = color_ms; // on the painter thread
	d["part_ms"] = Vector4(part_ms[0], part_ms[1], part_ms[2], part_ms[3]); // Brixelizer plans, records; colours; numbers for the shaders
	return d;
}

void BrixelizerMap::release() {
	if (painter.joinable()) {
		{
			std::lock_guard<std::mutex> l(lock);
			quit = true;
		}
		wake.notify_one();
		painter.join();
	}
	if (!be.rd) return;
	if (bx && ready) ffxBrixelizerContextDestroy(bx.get());
	RenderingDevice *rd = be.rd;
	RID map = maps[0].rid, tree = trees[0].rid;
	be.release(); // Frees uniform sets first.
	for (RID r : { atlas.rid, aabbs.rid, map, tree, colors, info, leaf_cells })
		if (r.is_valid()) rd->free_rid(r);
	ready = false;
}

void BrixelizerMap::_bind_methods() {
	ClassDB::bind_method(D_METHOD("add_mesh", "vertices", "indices"), &BrixelizerMap::add_mesh);
	ClassDB::bind_method(D_METHOD("update_mesh", "mesh", "vertices"), &BrixelizerMap::update_mesh);
	ClassDB::bind_method(D_METHOD("setup", "options"), &BrixelizerMap::setup);
	ClassDB::bind_method(D_METHOD("add_static", "mesh", "transform", "linear_color"), &BrixelizerMap::add_static);
	ClassDB::bind_method(D_METHOD("remove_static", "id"), &BrixelizerMap::remove_static);
	ClassDB::bind_method(D_METHOD("add_leaves", "vertices", "indices", "uvs", "rgba", "width", "height", "threshold"), &BrixelizerMap::add_leaves);
	ClassDB::bind_method(D_METHOD("get_leaves_color", "leaves"), &BrixelizerMap::get_leaves_color);
	ClassDB::bind_method(D_METHOD("add_static_leaves", "leaves", "transform", "linear_color"), &BrixelizerMap::add_static_leaves);
	ClassDB::bind_method(D_METHOD("set_dynamic", "mesh_transform_pairs"), &BrixelizerMap::set_dynamic);
	ClassDB::bind_method(D_METHOD("update", "center"), &BrixelizerMap::update);
	ClassDB::bind_method(D_METHOD("get_map"), &BrixelizerMap::get_map);
	ClassDB::bind_method(D_METHOD("get_stats"), &BrixelizerMap::get_stats);
	ClassDB::bind_method(D_METHOD("release"), &BrixelizerMap::release);
	ClassDB::bind_method(D_METHOD("_on_readback", "data", "index"), &BrixelizerMap::_on_readback);
}
