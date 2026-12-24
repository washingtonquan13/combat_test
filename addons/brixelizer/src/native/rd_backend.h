// FidelityFX backend that records into Godot's RenderingDevice.
#pragma once
#include <FidelityFX/host/ffx_interface.h>
#include <godot_cpp/classes/rendering_device.hpp>
#include <godot_cpp/classes/rd_uniform.hpp>
#include <deque>
#include <map>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

// What FfxResource::resource points at.
struct ExtRes {
	godot::RID rid;
	uint32_t base = 0; // First uint of this resource inside a merged buffer.
	bool scratch = false; // AMD's scratch buffer: every named range gets its own buffer.
};

struct RDBackend {
	struct Res {
		bool used = false, dynamic = false, owned = false;
		int ctx = -1;
		FfxResourceDescription desc = {};
		FfxHeapType heap = FFX_HEAP_TYPE_DEFAULT;
		ExtRes ext;
		std::vector<uint8_t> cpu;
		std::wstring name;
	};
	struct Bind {
		std::string name;
		uint32_t slot;
		char kind; // u ubo, b buffer, t texture, i image, s sampler
	};
	struct Shader {
		std::vector<Bind> binds;
		uint32_t push = 0;
	};
	struct Pipe {
		std::string name;
		Shader *info = nullptr;
		godot::RID shader, pipeline;
	};
	struct Ring {
		std::vector<godot::RID> rids;
		size_t next = 0;
	};

	godot::RenderingDevice *rd = nullptr;
	godot::String dir;
	std::map<std::string, Shader> shaders;
	std::vector<std::unique_ptr<Res>> res;
	std::vector<FfxGpuJobDescription> jobs;
	std::vector<uint8_t> arena;
	size_t arena_at = 0;
	std::map<uint32_t, Ring> ubo_rings, ssbo_rings;
	std::map<std::pair<std::string, uint32_t>, godot::RID> scratch;
	std::unordered_map<const void *, godot::RID> staged; // This execute only.
	std::map<std::pair<int, uint64_t>, godot::RID> uploads; // This execute only.
	std::map<std::vector<uint64_t>, godot::RID> sets;
	godot::RID samplers[4];
	godot::RID geometry; // Every vertex and index the fields are built from.
	uint64_t owned_bytes = 0;
	uint32_t dispatches = 0;
	bool failed = false;
	int trace_left = 0;
	bool no_specular = false;
	int next_ctx = 0;

	bool init(godot::RenderingDevice *p_rd, const godot::String &p_dir);
	void fill_interface(FfxInterface *out);
	void frame_begin();
	void release();
	Pipe *make_pipe(const std::string &name);
	void free_pipe(Pipe *p);
	godot::RID buffer(uint32_t bytes, const uint8_t *data = nullptr, bool zero = true);
	godot::RID texture(FfxSurfaceFormat fmt, FfxResourceType type, uint32_t w, uint32_t h, uint32_t d, uint32_t mips);
	godot::RID ubo(const void *data, uint32_t bytes);
	// Runs one of our own small shaders.
	void run_simple(Pipe *p, const std::vector<std::pair<uint32_t, godot::RID>> &rids, uint32_t x, uint32_t y, uint32_t z);

	godot::RID set_for(Pipe *p, const std::vector<godot::RID> &rids);
	FfxErrorCode compute(const FfxComputeJobDescription &j);
	FfxErrorCode copy(const FfxCopyJobDescription &j);
	FfxErrorCode clear(const FfxClearFloatJobDescription &j);
	Res *get(FfxResourceInternal r) { return r.internalIndex >= 0 && size_t(r.internalIndex) < res.size() && res[r.internalIndex]->used ? res[r.internalIndex].get() : nullptr; }
	int alloc();
	void on_readback(const godot::PackedByteArray &data, int index);
	godot::Object *readback_owner = nullptr;
};
godot::RenderingDevice::DataFormat rd_format(FfxSurfaceFormat f, uint32_t *bytes);
