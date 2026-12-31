// The locks of a head of hair, swung by the rules of Godot 4.4's SpringBoneSimulator3D (MIT, scene/3d/spring_bone_simulator_3d.cpp),
// reckoned in the hair skeleton's own space. Where the capsules are is worked out once a step.
#include <gdextension_interface.h>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/fast_noise_lite.hpp>
#include <godot_cpp/classes/skeleton3d.hpp>
#include <godot_cpp/classes/skeleton_modifier3d.hpp>
#include <godot_cpp/godot.hpp>
#include <vector>
using namespace godot;

class HairSprings : public SkeletonModifier3D {
	GDCLASS(HairSprings, SkeletonModifier3D)

	struct Joint {
		int bone = -1;
		float radius = 0, stiffness = 0, drag = 0;
		Vector3 pull = Vector3(0, -9.8f / 60.0f, 0); // gravity and wind
		Vector3 end; // of its piece, when the hair hangs still
		// as it was last step
		Vector3 tail, tail_before, forward;
		float length = 0;
		Quaternion turned;
	};
	struct Lock {
		std::vector<Joint> joints;
		float firmness = 0;
		Vector3 home, middle; // where it grows, and halfway down it
		float most = 0;
	};
	struct Capsule {
		int carried = -1; // which of the body's bones carries it; -1: turns with the hair
		Transform3D at;
		float radius = 0, half = 0;
		Vector3 a, along; // this step, in the hair's space
		float along_squared = 0;
	};
	struct Bone {
		int parent = -1;
		Transform3D local, back; // how it hangs from its parent, and from the hair's space to its own at rest
		Transform3D now;
		Quaternion turn; // of now
		Quaternion own; // of local
		bool swung = false;
	};

	std::vector<Lock> locks;
	std::vector<Capsule> capsules;
	std::vector<Bone> bones;
	std::vector<int> carriers;
	std::vector<Transform3D> carried_to; // where those bones are, in the body's space
	ObjectID body;
	Ref<FastNoiseLite> noise;
	bool fresh = true;
	bool loose = false;
	bool rounds_head = false;
	float pressed = 0;
	bool groomed = false;
	int steps = 0;

	static constexpr float WEIGHT = 9.8f;
	static constexpr float MOST_THROWN = 4.0f;
	static constexpr float PER_STIFFNESS = 1.1f;

	static float smooth(float from, float to, float x) {
		x = CLAMP((x - from) / (to - from), 0.0f, 1.0f);
		return x * x * (3.0f - 2.0f * x);
	}

	// Air does not go through a head but round it. Of a push on a lock that grows at home and hangs at place: what goes into the head turns
	// aside, to the lock's own side when it has no other; past the widest point it goes straight on, and hair in front of the head, away
	// from the wind, is in its lee. pressed: how much of a wind straight onto where the lock grows only holds it there.
	// The same as round_head in tools/body_lab/godot/hair_moves.gdshaderinc.
	static Vector3 round_head(const Vector3 &push, const Vector3 &home, const Vector3 &place, float pressed) {
		float hard = Math::sqrt(push.x * push.x + push.z * push.z);
		if (hard < 0.001f) {
			return push;
		}
		const float middle_z = -0.025f;
		Vector3 out = Vector3(place.x, 0, place.z - middle_z).normalized();
		Vector3 from = Vector3(home.x, 0, home.z - middle_z).normalized();
		float into = MAX(-push.dot(out), 0.0f);
		Vector3 along(out.z, 0, -out.x);
		float own = SIGN(home.x) * (out.z > 0 ? 1.0f : -1.0f);
		float side = CLAMP(push.dot(along) / hard * 1.3f + own * 0.6f, -1.0f, 1.0f);
		float met = push.dot(from) / hard;
		float lee = smooth(0.35f, 0.95f, met);
		float past = MAX(push.dot(out), 0.0f);
		return (push + out * into + along * (side * into * 0.7f) + Vector3(SIGN(home.x) * past * 0.3f, 0, 0)) * (1.0f - 0.6f * lee) * (1.0f - pressed * smooth(0.2f, 0.95f, -met));
	}

	void place(int i) {
		Bone &b = bones[i];
		if (b.parent < 0) {
			b.now = b.local;
			b.turn = b.own;
		} else {
			const Bone &p = bones[b.parent];
			b.now = p.now * b.local;
			b.turn = p.turn * b.own;
		}
	}

	void read_bones(Skeleton3D *hair) {
		int count = hair->get_bone_count();
		bones.resize(count);
		for (int i = 0; i < count; i++) {
			Bone &b = bones[i];
			b.parent = hair->get_bone_parent(i);
			b.local = hair->get_bone_pose(i);
			b.own = b.local.basis.get_rotation_quaternion();
			b.back = hair->get_bone_global_rest(i).affine_inverse();
			b.now = hair->get_bone_global_pose(i);
			b.turn = b.now.basis.get_rotation_quaternion();
			b.swung = false;
		}
		loose = false;
		for (Lock &lock : locks) {
			for (Joint &j : lock.joints) {
				bones[j.bone].swung = true;
			}
		}
		for (const Bone &b : bones) { // a bone that hangs off a lock without being in one
			loose = loose || (!b.swung && b.parent >= 0 && bones[b.parent].swung);
		}
	}

	void start(Skeleton3D *hair) {
		read_bones(hair);
		for (Lock &lock : locks) {
			for (size_t i = 0; i + 1 < lock.joints.size(); i++) {
				Joint &j = lock.joints[i];
				Vector3 axis = hair->get_bone_rest(lock.joints[i + 1].bone).origin;
				j.tail = bones[j.bone].now.xform(axis);
				j.tail_before = j.tail;
				j.forward = axis.normalized();
				j.length = axis.length();
				j.turned = Quaternion();
			}
		}
		fresh = false;
	}

	void place_capsules(const Transform3D &hair) {
		Skeleton3D *on = Object::cast_to<Skeleton3D>(ObjectDB::get_instance(body));
		Transform3D back = hair.affine_inverse();
		if (on && on->is_inside_tree()) {
			back = back * on->get_global_transform();
		}
		std::vector<Transform3D> to(carried_to.size());
		for (size_t i = 0; i < to.size(); i++) {
			to[i] = back * carried_to[i];
		}
		for (Capsule &c : capsules) {
			Transform3D at = c.carried < 0 ? c.at : to[c.carried] * c.at;
			Vector3 up = at.basis.xform(Vector3(0, c.half, 0));
			c.a = at.origin + up;
			c.along = up * -2.0f;
			c.along_squared = c.along.length_squared();
		}
	}

	void pull_lock(Lock &lock, Vector3 pull, const Vector3 &thrown, const Vector3 &twisted, const Vector3 &spin, bool moves, float tick) {
		if (groomed) {
			pull.y += 1.0f;
		}
		if (!groomed && pull.length() < 0.001f) {
			return;
		}
		for (Joint &j : lock.joints) {
			Vector3 all = pull;
			if (moves) { // what lies farther out is thrown harder
				all += ((thrown + twisted.cross(j.end) - spin.cross(spin.cross(j.end))) / WEIGHT).limit_length(MOST_THROWN);
			}
			j.pull = all * (WEIGHT * tick);
		}
	}

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("add_lock", "bones", "radius", "stiffness", "drag", "firmness"), &HairSprings::add_lock);
		ClassDB::bind_method(D_METHOD("add_capsule", "bone", "at", "radius", "height"), &HairSprings::add_capsule);
		ClassDB::bind_method(D_METHOD("set_body", "body"), &HairSprings::set_body);
		ClassDB::bind_method(D_METHOD("set_groomed", "groomed"), &HairSprings::set_groomed);
		ClassDB::bind_method(D_METHOD("hang", "gravity"), &HairSprings::hang);
		ClassDB::bind_method(D_METHOD("go_round_head", "pressed", "most_a_metre"), &HairSprings::go_round_head);
		ClassDB::bind_method(D_METHOD("blow", "push", "speed", "time", "down", "thrown", "twisted", "spin", "moves"), &HairSprings::blow);
		ClassDB::bind_method(D_METHOD("reset"), &HairSprings::reset);
		ClassDB::bind_method(D_METHOD("get_lock_count"), &HairSprings::get_lock_count);
		ClassDB::bind_method(D_METHOD("get_lock", "lock"), &HairSprings::get_lock);
		ClassDB::bind_method(D_METHOD("get_steps"), &HairSprings::get_steps);
		ClassDB::bind_method(D_METHOD("rows"), &HairSprings::rows);
		ClassDB::bind_method(D_METHOD("_hold"), &HairSprings::_hold);
	}

	void _notification(int what) {
		if (what == NOTIFICATION_ENTER_TREE) {
			fresh = true;
		}
	}

public:
	void add_lock(const PackedInt32Array &p_bones, const PackedFloat32Array &radius, const PackedFloat32Array &stiffness, const PackedFloat32Array &drag, float firmness) {
		ERR_FAIL_COND(radius.size() != p_bones.size() || stiffness.size() != p_bones.size() || drag.size() != p_bones.size() || p_bones.is_empty());
		Skeleton3D *hair = Object::cast_to<Skeleton3D>(get_parent()); // get_skeleton() has none before it is in the world
		ERR_FAIL_NULL(hair);
		for (int i = 0; i < p_bones.size(); i++) {
			ERR_FAIL_INDEX(p_bones[i], hair->get_bone_count());
		}
		Lock lock;
		lock.firmness = firmness;
		int last = p_bones.size() - 1;
		for (int i = 0; i <= last; i++) {
			Joint j;
			j.bone = p_bones[i];
			j.radius = radius[i];
			j.stiffness = stiffness[i];
			j.drag = drag[i];
			j.end = hair->get_bone_global_rest(p_bones[MIN(i + 1, last)]).origin;
			lock.joints.push_back(j);
		}
		lock.home = hair->get_bone_global_rest(p_bones[0]).origin;
		lock.middle = hair->get_bone_global_rest(p_bones[(last + 2) / 2 > last ? last : (last + 2) / 2]).origin;
		lock.most = lock.home.distance_to(hair->get_bone_global_rest(p_bones[last]).origin);
		locks.push_back(lock);
		fresh = true;
	}

	/// `bone` of the body carries it; -1: it turns with the hair.
	void add_capsule(int bone, const Transform3D &at, float radius, float height) {
		Capsule c;
		c.at = at;
		c.radius = radius;
		c.half = MAX(height * 0.5f - radius, 0.0f);
		if (bone >= 0) {
			for (size_t i = 0; i < carriers.size(); i++) {
				if (carriers[i] == bone) {
					c.carried = i;
				}
			}
			if (c.carried < 0) {
				c.carried = carriers.size();
				carriers.push_back(bone);
				carried_to.push_back(Transform3D());
			}
		}
		capsules.push_back(c);
	}

	/// Call after the capsules are added.
	void set_body(Skeleton3D *p_body) {
		ERR_FAIL_NULL(p_body);
		body = p_body->get_instance_id();
		p_body->connect("skeleton_updated", Callable(this, "_hold"));
		_hold();
	}

	/// The body's bones have what moves them only while its skeleton tells of its update.
	void _hold() {
		Skeleton3D *on = Object::cast_to<Skeleton3D>(ObjectDB::get_instance(body));
		if (!on) {
			return;
		}
		for (size_t i = 0; i < carriers.size(); i++) {
			carried_to[i] = on->get_bone_global_pose(carriers[i]);
		}
	}

	void set_groomed(bool p_groomed) { groomed = p_groomed; }

	/// What pulls every lock down until the wind first blows.
	void hang(float gravity) {
		for (Lock &lock : locks) {
			for (Joint &j : lock.joints) {
				j.pull = Vector3(0, -gravity, 0);
			}
		}
	}

	void go_round_head(float p_pressed, float most_a_metre) {
		rounds_head = true;
		pressed = p_pressed;
		for (Lock &lock : locks) {
			lock.most *= most_a_metre;
		}
	}

	/// The wind's push and what the head's own movement does, in the hair's space, in times the hair's weight; see hair_wind.gd.
	void blow(const Vector3 &push, float speed, double time, const Vector3 &down, const Vector3 &thrown, const Vector3 &twisted, const Vector3 &spin, bool moves) {
		if (noise.is_null()) {
			noise.instantiate();
			noise->set_frequency(1.0);
		}
		const float tick = 1.0f / Engine::get_singleton()->get_physics_ticks_per_second();
		bool windy = speed >= 0.05f;
		for (size_t i = 0; i < locks.size(); i++) {
			Lock &lock = locks[i];
			Vector3 felt;
			if (windy) {
				felt = push;
				if (rounds_head) {
					felt = round_head(push, lock.home, lock.middle, pressed);
					if (lock.most > 0) {
						felt *= lock.most / (lock.most + felt.length());
					}
				}
				float stiff = 1.0f + PER_STIFFNESS * MAX(0.0f, lock.firmness - 0.25f);
				// Air tumbles past each lock, faster in a stronger wind.
				felt *= stiff * (1.0f + 0.55f * noise->get_noise_1d(time * (1.2 + speed * 0.12) + i * 0.35));
			}
			pull_lock(lock, down + felt, thrown, twisted, spin, moves, tick);
		}
	}

	void reset() { fresh = true; }
	int get_lock_count() const { return locks.size(); }
	int get_steps() const { return steps; }

	PackedInt32Array get_lock(int lock) const {
		PackedInt32Array all;
		ERR_FAIL_INDEX_V(lock, (int)locks.size(), all);
		for (const Joint &j : locks[lock].joints) {
			all.push_back(j.bone);
		}
		return all;
	}

	/// How far each bone has gone from its rest, three rows of four numbers for each, as hair_guides.gdshader reads them.
	PackedByteArray rows() {
		if (bones.empty()) {
			read_bones(Object::cast_to<Skeleton3D>(get_parent()));
		}
		PackedByteArray all;
		all.resize(bones.size() * 48);
		float *to = (float *)all.ptrw();
		for (const Bone &b : bones) {
			Transform3D goes = b.now * b.back;
			for (int row = 0; row < 3; row++) {
				*to++ = goes.basis.rows[row].x;
				*to++ = goes.basis.rows[row].y;
				*to++ = goes.basis.rows[row].z;
				*to++ = goes.origin[row];
			}
		}
		return all;
	}

	void _process_modification() override {
		Skeleton3D *hair = get_skeleton();
		if (locks.empty() || !hair || !hair->is_inside_tree()) { // still posed once more after leaving the world
			return;
		}
		if (fresh || (int)bones.size() != hair->get_bone_count()) {
			start(hair);
		}
		place_capsules(hair->get_global_transform());
		const float delta = hair->get_physics_process_delta_time();
		for (Lock &lock : locks) {
			size_t last = lock.joints.size() - 1;
			for (size_t i = 0; i < last; i++) {
				Joint &j = lock.joints[i];
				place(j.bone);
				Bone &b = bones[j.bone];
				const Vector3 origin = b.now.origin;
				const Vector3 from = b.turn.xform(j.forward);

				// Moves on as it was going, back towards its shape, and with what pulls it.
				Vector3 next = j.tail + (j.tail - j.tail_before) * (1.0f - j.drag) + from * (j.stiffness * delta) + j.pull * delta;
				next = origin + (next - origin).normalized() * j.length;
				for (const Capsule &c : capsules) {
					Vector3 off = next - c.a;
					float along = c.along.dot(off);
					if (along > 0) {
						off -= c.along * (along >= c.along_squared ? 1.0f : along / c.along_squared);
					}
					float room = c.radius + j.radius;
					float far = off.length_squared();
					if (far < room * room) {
						next += off.normalized() * room - off;
						next = origin + (next - origin).normalized() * j.length;
					}
				}
				j.tail_before = j.tail;
				j.tail = next;

				Vector3 to = (next - origin).normalized();
				Vector3 axis = from.cross(to);
				if (!Math::is_equal_approx(from.dot(to), -1.0f) && !axis.is_zero_approx()) {
					j.turned = Quaternion(axis.normalized(), from.angle_to(to));
				}
				b.turn = (j.turned * b.turn).normalized();
				b.now.basis = Basis(b.turn);
				Quaternion parent = b.parent < 0 ? Quaternion() : bones[b.parent].turn;
				hair->set_bone_pose_rotation(j.bone, parent.inverse() * b.turn);
			}
			place(lock.joints[last].bone);
		}
		if (loose) {
			for (size_t i = 0; i < bones.size(); i++) {
				if (!bones[i].swung) {
					place(i);
				}
			}
		}
		steps++;
	}
};

static void init(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(HairSprings);
	}
}
static void term(ModuleInitializationLevel) {}
extern "C" GDExtensionBool GDE_EXPORT hair_springs_init(GDExtensionInterfaceGetProcAddress address, const GDExtensionClassLibraryPtr library, GDExtensionInitialization *r) {
	GDExtensionBinding::InitObject o(address, library, r);
	o.register_initializer(init);
	o.register_terminator(term);
	o.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return o.init();
}
