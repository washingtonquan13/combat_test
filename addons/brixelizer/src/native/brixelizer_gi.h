#pragma once
#include "rd_backend.h"
#include <FidelityFX/host/ffx_brixelizer.h>
#include <FidelityFX/host/ffx_brixelizergi.h>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/typed_array.hpp>

// Distance fields and bounced light from AMD's Brixelizer and Brixelizer GI, recorded into Godot's frame.
// Everything here must be called on the render thread.
class BrixelizerGI : public godot::RefCounted {
	GDCLASS(BrixelizerGI, godot::RefCounted)
	struct Mesh {
		uint32_t vofs, vcount, iofs, icount;
		godot::AABB aabb;
	};
	RDBackend be;
	std::vector<uint8_t> geo;
	std::vector<Mesh> meshes;
	std::unique_ptr<FfxBrixelizerContext> bx;
	std::unique_ptr<FfxBrixelizerBakedUpdateDescription> baked;
	std::unique_ptr<FfxBrixelizerGIContext> gi;
	ExtRes atlas, aabbs, maps[24], trees[24], scratch, depth[2], normal[2], motion, lit, out_diffuse, out_specular, debug_out, env, noise, geo_res;
	RDBackend::Pipe *prepare = nullptr, *copy_color = nullptr;
	int cascades = 4, w = 0, h = 0;
	uint32_t frame = 0, hist = 0;
	float voxel = 0.2f;
	bool stats_on = false, ready = false;
	FfxBrixelizerStats stats = {};
	float prev_view[16], prev_proj[16];
	std::vector<std::pair<int, godot::Transform3D>> dynamic;
	godot::Dictionary params;

	FfxResource wrap(ExtRes &e, FfxSurfaceFormat f, uint32_t rw, uint32_t rh, uint32_t rd_, FfxResourceType t);
	FfxResource wrap_buffer(ExtRes &e, uint32_t size, uint32_t stride);
	FfxBrixelizerInstanceID add_instance(int mesh, const godot::Transform3D &x, bool dyn);

protected:
	static void _bind_methods();

public:
	~BrixelizerGI();
	int add_mesh(const godot::PackedVector3Array &v, const godot::PackedInt32Array &idx);
	bool setup(const godot::Dictionary &d);
	int64_t add_static(int mesh, const godot::Transform3D &x) { return add_instance(mesh, x, false); }
	void remove_static(int64_t id);
	void set_dynamic(const godot::Array &pairs);
	void set_params(const godot::Dictionary &d) { params = d; }
	bool render(const godot::RID &p_depth, const godot::RID &p_normal_roughness, const godot::Transform3D &cam, const godot::Projection &proj, const godot::RID &p_env, const godot::RID &p_noise);
	void capture_color(const godot::RID &color);
	godot::RID get_texture(const godot::String &name);
	godot::Dictionary get_stats();
	void trace(int n) { be.trace_left = n; }
	void _on_readback(const godot::PackedByteArray &data, int index) { be.on_readback(data, index); }
	void release();
};
