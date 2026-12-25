extends Node3D
## LAB TRIAL. A dying body made of the corpse's own parts, but with muscles: every part is turned toward the pose a death clip has at
## this moment, measured from its parent part, while the hips are carried along the clip's path. Physics stays in charge of contact.
## `balance` (standing on his own feet) goes when the ground or his footing goes, or when the clip itself lets him fall.
## `muscle` then fades, so he still curls and clutches on the way down and is limp once he lies.
const PULL := 0.35          ## share of the way to the clip's pose made up each physics tick
const MAX_TURN := 22.0      ## rad/s
const LOSE_BALANCE := 0.55  ## seconds
const FADE := 1.6           ## seconds a falling body keeps some muscle
const FOOTING := 0.25       ## m the hips may be off the legs, beyond the clip's own lean, before he is over
var names: Array; var rot: Array; var hips: Array; var clip_fps := 30.0; var fall_frame := 119.0
var skeleton: Skeleton3D; var parts: Array; var parent_of := {}; var bone_track := {}
var t := 0.0; var start := 20.0; var origin := Vector3.ZERO; var push := Vector3.ZERO
var balance := 1.0; var muscle := 1.0; var falling := false; var why := ""; var limp_only := false; var fell_at := 0.0; var ground := 0.0

func begin(body: Node3D, profile: RagdollProfile, clip: Dictionary, where: Vector3, shove: Vector3, limp: bool) -> void:
	names = clip.names; rot = clip.rot; hips = clip.hips; limp_only = limp; push = shove
	skeleton = RagdollParts.skeleton_for(body, profile)
	for i in names.size(): bone_track[skeleton.find_bone(names[i])] = i
	origin = where - Vector3(hips[int(start)][0], 0, hips[int(start)][2])
	_clip_pose(start)
	var made := RagdollParts.build(self, body, skeleton, profile, 1 << 21, 1)
	parts = made.parts
	var by := {}
	for p in parts: by[p.bone] = p
	for p in parts:
		var w := skeleton.get_bone_parent(p.bone)
		while w != -1 and not by.has(w): w = skeleton.get_bone_parent(w)
		parent_of[p] = by.get(w)
		p.rigid.can_sleep = false
		if limp: p.rigid.linear_velocity = shove
	if not limp:
		for j: ConeTwistJoint3D in made.joints:   # the cones are centred on the pose he was hit in: a clip needs more room than a fall did
			if String(j.name).contains("Arm") or String(j.name).contains("Leg"):
				j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(140)); j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(70))
			else:
				j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(60)); j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(40))

func _world(f: float, bone: int) -> Quaternion:
	var a := clampi(int(f), 0, rot.size() - 1); var b := mini(a + 1, rot.size() - 1); var k: int = bone_track[bone]
	var x: Array = rot[a][k]; var y: Array = rot[b][k]
	return Quaternion(x[0], x[1], x[2], x[3]).normalized().slerp(Quaternion(y[0], y[1], y[2], y[3]).normalized(), clampf(f - a, 0, 1))
func _hip(f: float) -> Vector3:
	var a := clampi(int(f), 0, hips.size() - 1); var b := mini(a + 1, hips.size() - 1)
	return Vector3(hips[a][0], hips[a][1], hips[a][2]).lerp(Vector3(hips[b][0], hips[b][1], hips[b][2]), clampf(f - a, 0, 1))
func _clip_pose(f: float) -> void:
	var inv := skeleton.global_transform.affine_inverse()
	for i in skeleton.get_bone_count():
		if not bone_track.has(i): continue
		var q := skeleton.get_bone_parent(i); var up := skeleton.get_bone_global_pose(q) if q >= 0 else Transform3D.IDENTITY
		skeleton.set_bone_pose_rotation(i, (up.basis.get_rotation_quaternion().inverse() * inv.basis.get_rotation_quaternion() * _world(f, i)).normalized())
		if skeleton.get_bone_name(i) == "Hips": skeleton.set_bone_pose_position(i, up.affine_inverse() * (inv * (_hip(f) + origin)))

func _physics_process(dt: float) -> void:
	if parts.is_empty(): return
	t += dt
	var f := start + t * clip_fps
	if limp_only: RagdollParts.pose(skeleton, parts); return
	var hip: RigidBody3D = parts[0].rigid
	if not falling:
		var ray := PhysicsRayQueryParameters3D.create(hip.global_position, hip.global_position + Vector3.DOWN * 1.35, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		_clip_pose(f)
		var lead := _lead(func(p): return (p.rigid.global_transform * p.offset).origin) - _lead(func(p): return RagdollParts.bone_world(skeleton, p.bone).origin)   # how far his hips are off his legs, beyond what the clip asks for
		if not hit.is_empty(): ground = hit.position.y
		var feet := Vector3.ZERO      # it is the feet that need ground, not the hips: a shin's capsule ends at the ankle
		for p in parts:
			if String(skeleton.get_bone_name(p.bone)).ends_with("LowerLeg"): feet += (p.rigid.global_position + p.rigid.global_basis.y * p.rigid.get_child(0).shape.height * 0.5) * 0.5
		var under := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.4, feet + Vector3.DOWN * 0.5, 1)
		if get_world_3d().direct_space_state.intersect_ray(under).is_empty():
			_fall("stepped off the edge")
			for p in parts: p.rigid.linear_velocity += push.normalized() * 0.9
		elif lead.length() > FOOTING: _fall("lost his footing")
		elif f >= fall_frame: _fall("the clip falls")
		else:
			var v := (_hip(f + 1) - _hip(f)) * clip_fps + push * exp(-t * 3.0)
			v.y = clampf((ground + _hip(f).y - hip.global_position.y - (skeleton_hip_offset())) * 12.0, -3, 3)
			hip.linear_velocity = hip.linear_velocity.lerp(v, 0.6)
	if falling:
		balance = maxf(balance - dt / LOSE_BALANCE, 0.0)
		var on := (_hip(f + 1) - _hip(f)) * clip_fps      # still falling the way the clip falls, for as long as any balance is left; down is gravity's
		hip.linear_velocity.x = lerpf(hip.linear_velocity.x, on.x, balance * 0.3); hip.linear_velocity.z = lerpf(hip.linear_velocity.z, on.z, balance * 0.3)
		muscle = lerpf(0.9, 0.0, smoothstep(0.35, 1.0, (t - fell_at) / FADE))
	if muscle > 0.01:
		for p in parts:
			var q: Quaternion = _part_target(p, f); var up = parent_of[p]; var spin := Vector3.ZERO
			if up:
				var rel: Quaternion = _part_target(up, f).inverse() * q
				q = (up.rigid.global_basis.get_rotation_quaternion() * rel).slerp(q, balance * 0.7); spin = up.rigid.angular_velocity * (1.0 - balance * 0.7)
			elif balance <= 0.0: continue
			var e: Quaternion = q * p.rigid.global_basis.get_rotation_quaternion().inverse()
			if e.w < 0: e = -e
			var angle := e.get_angle()
			var want := spin + (e.get_axis() * minf(angle * PULL / dt, MAX_TURN) if angle > 0.002 else Vector3.ZERO)
			p.rigid.angular_velocity = p.rigid.angular_velocity.lerp(want, muscle * (balance if not up else 1.0) * 0.8)
	_clip_pose(minf(f, start + (fell_at if falling else t) * clip_fps + 12.0 if falling else f))   # hands and feet have no part of their own: they follow the clip
	RagdollParts.pose(skeleton, parts)
func _lead(at: Callable) -> Vector3:
	var legs := Vector3.ZERO
	for p in parts:
		if String(skeleton.get_bone_name(p.bone)).ends_with("LowerLeg"): legs += at.call(p) * 0.5
	var v: Vector3 = at.call(parts[0]) - legs; v.y = 0; return v
func skeleton_hip_offset() -> float: return -(parts[0].rigid.global_transform * parts[0].offset).origin.y + parts[0].rigid.global_position.y
func _part_target(p, f: float) -> Quaternion: return _world(f, p.bone) * p.offset.basis.get_rotation_quaternion().inverse()
func _fall(reason: String) -> void: falling = true; fell_at = t; why = "%s at %.2f s" % [reason, t]
