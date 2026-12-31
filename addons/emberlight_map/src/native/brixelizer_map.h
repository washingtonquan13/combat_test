#pragma once
#include "rd_backend.h"
#include <FidelityFX/host/ffx_brixelizer.h>
#include <godot_cpp/classes/ref_counted.hpp>
#include <condition_variable>
#include <mutex>
#include <thread>

// Only the shape map of AMD's Brixelizer (distance fields), without Brixelizer GI, plus a coarse volume of surface colours.
// Everything here must be called on the render thread.
class BrixelizerMap : public godot::RefCounted {
	GDCLASS(BrixelizerMap, godot::RefCounted)
	struct Mesh {
		uint32_t vofs, vcount, iofs, icount;
		godot::AABB aabb;
	};
	struct Placed {
		uint32_t id;
		int mesh;
		godot::Transform3D x;
		godot::Color color; // linear
	};
	// Leaves are no surfaces in the map: how much leaf there is in every cell, which thins a ray out as haze does.
	struct LeafPoint {
		godot::Vector3 p;
		float area; // of leaf, one side, holes left out
	};
	struct Leaves {
		std::vector<LeafPoint> points[3]; // finer to coarser
		float apart[3];
		godot::AABB aabb;
		godot::Color color; // linear, the mean where there is leaf
	};
	std::vector<Leaves> leaves;
	std::vector<Placed> leaves_placed; // mesh: which of leaves
	int64_t leaves_next = 0;
	godot::RID leaf_cells;
	RDBackend be;
	std::vector<uint8_t> geo;
	std::vector<Mesh> meshes;
	std::unique_ptr<FfxBrixelizerContext> bx;
	std::unique_ptr<FfxBrixelizerBakedUpdateDescription> baked;
	ExtRes atlas, aabbs, maps[24], trees[24], scratch, geo_res;
	godot::RID colors, info;
	int cascades = 4;
	uint32_t frame = 0;
	float voxel = 0.2f;
	bool stats_on = false, ready = false;
	godot::Vector3 color_min[8]; // where the colours in use lie; the map itself may already be further on
	FfxBrixelizerStats stats = {};
	std::vector<Placed> placed, dynamic;
	std::vector<std::pair<int, std::vector<float>>> reshaped; // new vertices, sent on before the next update
	uint32_t max_refs = 1 << 20, tri_swap = 16 << 20, max_bricks = 1 << 14;
	double color_ms = 0, part_ms[5] = {};

	// Surface colours are worked out one size level at a time by a thread of their own.
	struct ColorJob {
		int level = -1; // -1: nothing to do
		godot::Vector3 min;
		uint64_t version = 0;
		std::shared_ptr<const std::vector<Placed>> placed, leaves;
		godot::PackedByteArray out, leaf_out;
		double ms = 0;
		bool done = false;
	} job;
	std::thread painter;
	std::mutex lock;
	std::condition_variable wake;
	bool quit = false, busy = false;
	std::shared_ptr<const std::vector<Placed>> placed_now, leaves_now; // what the jobs read; made anew after a change
	uint64_t version = 1, color_version[8] = {};

	FfxResource wrap(ExtRes &e, FfxSurfaceFormat f, uint32_t rw, uint32_t rh, uint32_t rd_, FfxResourceType t);
	FfxResource wrap_buffer(ExtRes &e, uint32_t size, uint32_t stride);
	uint32_t add_instance(int mesh, const godot::Transform3D &x, bool dyn);
	godot::Vector3 color_corner(const godot::Vector3 &center, int level) const;
	void paint(ColorJob &j) const;
	void paint_leaves(ColorJob &j) const;
	void paint_loop();
	void use_colors(const ColorJob &j);
	void update_colors(const godot::Vector3 &center);

protected:
	static void _bind_methods();

public:
	~BrixelizerMap();
	int add_mesh(const godot::PackedVector3Array &v, const godot::PackedInt32Array &idx);
	void update_mesh(int mesh, const godot::PackedVector3Array &v); // same number of vertices: an animated body
	bool setup(const godot::Dictionary &d);
	int64_t add_static(int mesh, const godot::Transform3D &x, const godot::Color &linear_color);
	void remove_static(int64_t id);
	int add_leaves(const godot::PackedVector3Array &v, const godot::PackedInt32Array &idx, const godot::PackedVector2Array &uv, const godot::PackedByteArray &rgba, int w, int h, float threshold);
	godot::Color get_leaves_color(int kind) const;
	int64_t add_static_leaves(int kind, const godot::Transform3D &x, const godot::Color &linear_color); // remove_static takes it out
	void set_dynamic(const godot::Array &triples);
	bool update(const godot::Vector3 &center);
	godot::Dictionary get_map();
	godot::Dictionary get_stats();
	void _on_readback(const godot::PackedByteArray &data, int index) { be.on_readback(data, index); }
	void release();
};
