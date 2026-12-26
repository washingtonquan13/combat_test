class_name RagdollParts
extends RefCounted
## Builds a body's limp pieces from its RagdollProfile and poses its bones
## from them. Owned by the unit system (see docs/systems/unit.md). Two
## things use it: Corpse (a dead body, limp until it settles) and LimpBody
## (a living unit thrown through the air, limp until it gets up).
##
## One rigid body per profile part, jointed to its parent part. Godot's own
## PhysicalBone3D is not used because the rigs are not all at scale 1,
## which it does not handle; driving the bones by hand from plain
## RigidBody3Ds works at any scale.

## Every limp piece is in this group: a pit's mouth takes each one by itself,
## so a body lying half over the edge is held by the ground on one side only
## (Pit._take_limbs).
const GROUP: StringName = &"ragdoll_parts"

const LINEAR_DAMP: float = 0.2
const ANGULAR_DAMP: float = 2.0
const FRICTION: float = 0.9


## One limp piece: the rigid body standing in for a bone, and where the
## bone sits in that body's frame.
class Part:
	var bone: int = -1
	var rigid: RigidBody3D = null
	var offset: Transform3D = Transform3D.IDENTITY
	var depth: int = 0


## The skeleton under body that carries profile's bones, or null.
static func skeleton_for(body: Node, profile: RagdollProfile) -> Skeleton3D:
	if body == null or profile == null or profile.parts.is_empty():
		return null
	for skeleton: Skeleton3D in body.find_children("*", "Skeleton3D", true, false):
		if skeleton.find_bone(profile.parts[0].bone) != -1:
			return skeleton
	return null


static func bone_world(skeleton: Skeleton3D, bone: int) -> Transform3D:
	return skeleton.global_transform * skeleton.get_bone_global_pose(bone)


## Stops everything animating body, makes the parts and joints as children
## of host from the pose the skeleton is in, and returns
## {parts (parents first), joints, mixers, modifiers}; the last two are
## what it switched off, for a caller that will switch them on again.
## Empty when no part could be made. The parts are on `layer`, collide with
## `mask` as it reads in space `space`, and never with a unit.
static func build(host: Node3D, body: Node, skeleton: Skeleton3D, profile: RagdollProfile,
		layer: int, mask: int, space: int = Space.WORLD) -> Dictionary:
	mask = Space.mask_in(space, mask)
	var mixers: Array[AnimationMixer] = []
	for mixer: AnimationMixer in body.find_children("*", "AnimationMixer", true, false):
		if mixer.active:
			mixers.append(mixer)
		mixer.active = false
	var modifiers: Array[SkeletonModifier3D] = []
	for modifier: SkeletonModifier3D in skeleton.find_children("*", "SkeletonModifier3D", true, false):
		if modifier is SkirtSwing: # follows the falling legs
			continue
		if modifier.active:
			modifiers.append(modifier)
		modifier.active = false

	var parts: Array[Part] = []
	var by_bone: Dictionary = {}
	for part in profile.parts:
		var made := _make_part(host, skeleton, part, layer, mask)
		if made:
			by_bone[made.bone] = made
			parts.append(made)
	if parts.is_empty():
		return {}
	parts.sort_custom(func(a: Part, b: Part) -> bool: return a.depth < b.depth)

	var live: Array[Node] = host.get_tree().get_nodes_in_group("units")
	for made in parts:
		for unit in live:
			if unit is PhysicsBody3D:
				made.rigid.add_collision_exception_with(unit)
	var joints: Array[Joint3D] = []
	for part in profile.parts:
		var bone: int = skeleton.find_bone(part.bone)
		if not by_bone.has(bone):
			continue
		var parent_part: Part = _parent_part(skeleton, bone, by_bone)
		if parent_part:
			joints.append(_join(host, skeleton, parent_part, by_bone[bone], part))
	return {"parts": parts, "joints": joints, "mixers": mixers, "modifiers": modifiers}


## Poses each part's bone from its rigid body, parents first, so each
## bone's local pose is taken against its parent's new one. Bones with no
## part keep their local pose and ride along.
static func pose(skeleton: Skeleton3D, parts: Array[Part]) -> void:
	var to_skeleton: Transform3D = skeleton.global_transform.affine_inverse()
	for made in parts:
		var wanted: Transform3D = to_skeleton * made.rigid.global_transform * made.offset
		var parent: int = skeleton.get_bone_parent(made.bone)
		var local: Transform3D = wanted if parent == -1 else skeleton.get_bone_global_pose(parent).affine_inverse() * wanted
		skeleton.set_bone_pose_position(made.bone, local.origin)
		skeleton.set_bone_pose_rotation(made.bone, local.basis.get_rotation_quaternion())


static func _make_part(host: Node3D, skeleton: Skeleton3D, part: RagdollPart, layer: int, mask: int) -> Part:
	var bone: int = skeleton.find_bone(part.bone)
	if bone == -1:
		return null
	var bone_xf: Transform3D = bone_world(skeleton, bone)
	var scale: float = skeleton.global_basis.get_scale().x
	var tip: int = skeleton.find_bone(part.tip) if part.tip != &"" else -1
	var tip_b: int = skeleton.find_bone(part.tip_b) if part.tip_b != &"" else -1

	var shape: Shape3D
	var frame: Transform3D
	if tip != -1:
		var from: Vector3 = bone_world(skeleton, tip).origin if tip_b != -1 else bone_xf.origin
		var to: Vector3 = bone_world(skeleton, tip_b).origin if tip_b != -1 else bone_world(skeleton, tip).origin
		var length: float = maxf(from.distance_to(to), 0.01)
		var capsule := CapsuleShape3D.new()
		capsule.radius = length * part.radius_ratio
		capsule.height = length + capsule.radius * 2.0
		shape = capsule
		frame = Transform3D(_basis_along(to - from, bone_xf.basis), (from + to) * 0.5)
	else:
		var sphere := SphereShape3D.new()
		sphere.radius = part.sphere_radius * scale
		shape = sphere
		var up: Vector3 = bone_xf.basis.y.normalized()
		frame = Transform3D(bone_xf.basis.orthonormalized(), bone_xf.origin + up * sphere.radius)

	var rigid := RigidBody3D.new()
	rigid.name = "Part" + String(part.bone)
	rigid.add_to_group(GROUP)
	rigid.collision_layer = layer
	rigid.collision_mask = mask
	rigid.mass = part.mass
	rigid.linear_damp = LINEAR_DAMP
	rigid.angular_damp = ANGULAR_DAMP
	rigid.continuous_cd = true
	var material := PhysicsMaterial.new()
	material.friction = FRICTION
	rigid.physics_material_override = material
	var collider := CollisionShape3D.new()
	collider.shape = shape
	rigid.add_child(collider)
	host.add_child(rigid)
	rigid.global_transform = frame

	var made := Part.new()
	made.bone = bone
	made.rigid = rigid
	made.offset = frame.affine_inverse() * bone_xf
	var walk: int = bone
	while walk != -1:
		made.depth += 1
		walk = skeleton.get_bone_parent(walk)
	return made


## An orthonormal basis whose Y runs along `along`, turned to match
## `hint`'s X as near as it can, so a part starts out facing its bone.
static func _basis_along(along: Vector3, hint: Basis) -> Basis:
	var y: Vector3 = along.normalized()
	var x: Vector3 = hint.x - y * y.dot(hint.x)
	if x.length() < 0.001:
		x = y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT)
	x = x.normalized()
	return Basis(x, y, x.cross(y))


static func _parent_part(skeleton: Skeleton3D, bone: int, by_bone: Dictionary) -> Part:
	var walk: int = skeleton.get_bone_parent(bone)
	while walk != -1:
		if by_bone.has(walk):
			return by_bone[walk]
		walk = skeleton.get_bone_parent(walk)
	return null


## A cone at the child bone's origin, its X (the twist axis) along the
## child part's length.
static func _join(host: Node3D, skeleton: Skeleton3D, parent: Part, child: Part, part: RagdollPart) -> Joint3D:
	var at: Vector3 = bone_world(skeleton, child.bone).origin
	var along: Vector3 = child.rigid.global_basis.y
	var x: Vector3 = along.normalized()
	var y: Vector3 = x.cross(Vector3.UP if absf(x.dot(Vector3.UP)) < 0.9 else Vector3.FORWARD).normalized()
	var joint := ConeTwistJoint3D.new()
	joint.name = "Joint" + String(part.bone)
	host.add_child(joint)
	joint.global_transform = Transform3D(Basis(x, y, x.cross(y)), at)
	joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(part.swing_degrees))
	joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(part.twist_degrees))
	joint.node_a = joint.get_path_to(parent.rigid)
	joint.node_b = joint.get_path_to(child.rigid)
	return joint
