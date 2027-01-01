// systems/unit_system/eye/eye_follow.gd in compiled code: the same steps in the same order, so the same numbers.
#include <gdextension_interface.h>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/godot.hpp>
#include <cstring>
#include <vector>
using namespace godot;

class EyeFollow : public RefCounted {
	GDCLASS(EyeFollow, RefCounted)

	PackedVector3Array rest, now;
	PackedInt32Array starts, moved, ends, above;
	PackedVector3Array moves;
	PackedVector4Array boxes;

	// Rows of 64, as the shader reads them.
	static PackedByteArray picture(const void *from, int64_t things, int each) {
		PackedByteArray out;
		out.resize((things + 63) / 64 * 64 * each);
		uint8_t *to = out.ptrw();
		memcpy(to, from, things * each);
		memset(to + things * each, 0, out.size() - things * each);
		return out;
	}

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("setup", "points", "starts", "moved", "moves", "boxes", "ends", "above"), &EyeFollow::setup);
		ClassDB::bind_method(D_METHOD("follow", "weights"), &EyeFollow::follow);
		ClassDB::bind_method(D_METHOD("points"), &EyeFollow::points);
		ClassDB::bind_method(D_METHOD("points_picture"), &EyeFollow::points_picture);
		ClassDB::bind_method(D_METHOD("boxes_picture"), &EyeFollow::boxes_picture);
	}

public:
	void setup(const PackedVector3Array &p, const PackedInt32Array &s, const PackedInt32Array &m, const PackedVector3Array &d,
			const PackedVector4Array &b, const PackedInt32Array &e, const PackedInt32Array &a) {
		rest = p;
		now = p;
		starts = s;
		moved = m;
		moves = d;
		boxes = b;
		ends = e;
		above = a;
	}

	void follow(const PackedFloat32Array &weights) {
		now = rest;
		Vector3 *p = now.ptrw();
		const int32_t *start = starts.ptr(), *which = moved.ptr();
		const Vector3 *by = moves.ptr();
		for (int64_t s = 0; s < weights.size(); s++) {
			const float w = weights[s];
			if (w == 0.0f) {
				continue;
			}
			for (int32_t k = start[s]; k < start[s + 1]; k++) {
				p[which[k]] += by[k] * w;
			}
		}
		const float ROOM = 0.012f;
		const Vector3 wide(ROOM, ROOM, ROOM);
		Vector4 *box = boxes.ptrw();
		const int32_t *end = ends.ptr();
		for (int64_t i = 0; i < ends.size(); i += 2 + end[i + 1]) {
			Vector3 low = p[end[i + 2]], high = low;
			for (int32_t k = 1; k < end[i + 1]; k++) {
				low = low.min(p[end[i + 2 + k]]);
				high = high.max(p[end[i + 2 + k]]);
			}
			low -= wide;
			high += wide;
			Vector4 &a = box[end[i]], &b = box[end[i] + 1];
			a = Vector4(low.x, low.y, low.z, a.w);
			b = Vector4(high.x, high.y, high.z, b.w);
		}
		const int32_t *up = above.ptr();
		for (int64_t i = 0; i < above.size(); i += 3) {
			Vector4 low = box[up[i + 1]].min(box[up[i + 2]]), high = box[up[i + 1] + 1].max(box[up[i + 2] + 1]);
			low.w = box[up[i]].w;
			high.w = -1.0f;
			box[up[i]] = low;
			box[up[i] + 1] = high;
		}
	}

	PackedVector3Array points() const { return now; }
	PackedByteArray points_picture() const { return picture(now.ptr(), now.size(), 12); }
	PackedByteArray boxes_picture() const { return picture(boxes.ptr(), boxes.size(), 16); }
};

static void init(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(EyeFollow);
	}
}
static void term(ModuleInitializationLevel) {}
extern "C" GDExtensionBool GDE_EXPORT eye_follow_init(GDExtensionInterfaceGetProcAddress address, const GDExtensionClassLibraryPtr library, GDExtensionInitialization *r) {
	GDExtensionBinding::InitObject o(address, library, r);
	o.register_initializer(init);
	o.register_terminator(term);
	o.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return o.init();
}
