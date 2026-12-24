#pragma once
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/typed_array.hpp>

// Test helper: skins bodies on the processor and sorts their triangles into a tree for the path-traced reference.
class PeopleMesh : public godot::RefCounted {
	GDCLASS(PeopleMesh, godot::RefCounted)
protected:
	static void _bind_methods();

public:
	// matrices: 12 numbers a bone, row by row; four bones a vertex
	godot::PackedVector3Array skin(const godot::PackedVector3Array &v, const godot::PackedInt32Array &bones, const godot::PackedFloat32Array &weights, const godot::PackedFloat32Array &matrices, const godot::Transform3D &x);
	// returns [nodes, triangles]; colours: one linear colour a triangle
	godot::Array tree(const godot::PackedVector3Array &v, const godot::PackedInt32Array &idx, const godot::PackedVector3Array &colours);
};
