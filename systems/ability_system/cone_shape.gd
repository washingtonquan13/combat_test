class_name ConeShape
extends RefCounted
## The volume a cone ability fills, built by ConeTargeting.shape(). The
## one owner of that volume: the hit test (contains), the preview's mesh
## (mesh) and the floor and cloud scans (bounds, contains) all ask it, so
## they cannot disagree.
##
## It is the hull of a vertical line and a disc. The line hangs from top
## (the caster's mouth) down by drop, to the feet on a level aim. The
## disc is the far end: radius across, length out along aim, square to
## it. From a level aim the volume so starts flush on the floor at the
## caster's feet and opens to a round end. As the aim pitches up or down
## ConeTargeting shortens drop to nothing, and the volume is a plain
## cone from one point again.

## Around-segments of the mesh's far end.
const SEGMENTS: int = 48
## Meters out by which a cone's effects (the flame, the mist: see
## cone_drop.gdshaderinc) have come down the whole origin line. They
## leave the mouth and reach the floor this far out, so they cover the
## floor in front of the caster and not the caster.
const EFFECT_FALL: float = 1.2

var top: Vector3
## Unit vector the cone points along.
var aim: Vector3
var length: float
## Radius of the far end.
var radius: float
## Meters the origin line hangs below top. Zero is a plain cone.
var drop: float


func _init(p_top: Vector3, p_aim: Vector3, p_length: float, p_radius: float, p_drop: float) -> void:
	top = p_top
	aim = p_aim.normalized()
	length = maxf(p_length, 0.001)
	radius = p_radius
	drop = clampf(p_drop, 0.0, length * 0.9)


## The low end of the origin line.
func foot() -> Vector3:
	return top + Vector3.DOWN * drop


## The middle of the far end.
func end() -> Vector3:
	return top + aim * length


## The angle between aim and the side of the plain cone from top.
func half_angle() -> float:
	return atan2(radius, length)


## How far down the origin line, in meters, an effect has come by depth
## meters out along aim (EFFECT_FALL).
func effect_drop(depth: float) -> float:
	return drop * clampf(minf(1.0 - depth / length, depth / EFFECT_FALL), 0.0, 1.0)


## The farthest any of it is from top.
func reach() -> float:
	return sqrt(length * length + radius * radius)


## The box around all of it.
func bounds() -> AABB:
	var far: Vector3 = end()
	var spread := Vector3(
		radius * sqrt(maxf(0.0, 1.0 - aim.x * aim.x)),
		radius * sqrt(maxf(0.0, 1.0 - aim.y * aim.y)),
		radius * sqrt(maxf(0.0, 1.0 - aim.z * aim.z)))
	var box := AABB(top, Vector3.ZERO).expand(foot())
	return box.expand(far - spread).expand(far + spread)


## Whether point is inside, or within slack meters of it (a body part's
## radius).
##
## Every point of the hull is  top + t*length*aim + m*g + t*radius*d,
## with g the origin line (top to foot), d in the unit disc square to
## aim, t in 0..1 how far out, and m in 0..1-t how far down the line.
## Split along and across aim that is one condition on m alone:
##   |across - m*g_across| <= (radius/length) * (along - m*g_along)
## whose left side less its right is convex in m, so its least value is
## at an end of m's range or at the one stationary point between.
func contains(point: Vector3, slack: float = 0.0) -> bool:
	var e: Vector3 = point - top
	var along: float = e.dot(aim)
	# Aimed up, the foot is behind top along the aim.
	if along < minf(0.0, -drop * aim.y) - slack or along > length + slack:
		return false
	var across: Vector3 = e - aim * along
	var k: float = radius / length
	# A part's radius widens the side by this much across.
	var wide: float = slack * sqrt(1.0 + k * k)
	if drop <= 0.0001:
		return across.length() <= k * along + wide
	var g: Vector3 = Vector3.DOWN * drop
	var g_along: float = g.dot(aim)
	var g_across: Vector3 = g - aim * g_along
	var m_max: float = clampf((1.0 - along / length + slack / length) / (1.0 - g_along / length), 0.0, 1.0)
	var tries: Array[float] = [0.0, m_max]
	var g_wide: float = g_across.length()
	if g_wide > 0.0001:
		var kappa: float = k * g_along / g_wide
		if absf(kappa) < 1.0:
			var unit: Vector3 = g_across / g_wide
			var a_par: float = across.dot(unit)
			var a_perp: float = (across - unit * a_par).length()
			tries.append(clampf((a_par - kappa * a_perp / sqrt(1.0 - kappa * kappa)) / g_wide, 0.0, m_max))
	for m: float in tries:
		if (across - g_across * m).length() <= k * (along - g_along * m) + wide:
			return true
	return false


## The frame mesh() is built in: at top, -Z along aim, Y as near up as
## that allows.
func frame() -> Transform3D:
	var up: Vector3 = Vector3.UP if absf(aim.dot(Vector3.UP)) < 0.99 else Vector3.BACK
	return Transform3D(Basis.looking_at(aim, up), top)


## What mesh() depends on: two shapes with the same key share a mesh.
func mesh_key() -> Vector4:
	return Vector4(length, radius, drop, aim.y)


## The hull's skin, in frame(): the far disc, a fan from top to the part
## of its rim top can see past the origin line, a fan from the foot to
## the rest, and the two flat triangles between them. The rim splits
## where a plane through the origin line just touches it.
func mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var far := Vector3(0.0, 0.0, -length)
	var g: Vector3 = frame().basis.inverse() * (Vector3.DOWN * drop)
	# Half the rim arc that belongs to the foot, measured from straight
	# down: a quarter turn each side on a level aim, less aimed down,
	# more aimed up.
	var foot_half: float = 0.0
	if drop > 0.0001 and absf(g.y) > 0.0001:
		foot_half = acos(clampf(radius * -g.z / (length * absf(g.y)), -1.0, 1.0))
	var from: float = -PI * 0.5 + foot_half
	if foot_half < PI - 0.001:
		_fan(st, Vector3.ZERO, far, from, TAU - 2.0 * foot_half)
	if foot_half > 0.001:
		_fan(st, g, far, -PI * 0.5 - foot_half, 2.0 * foot_half)
		if foot_half < PI - 0.001:
			for at: float in [-PI * 0.5 - foot_half, -PI * 0.5 + foot_half]:
				var rim: Vector3 = _rim(far, at)
				var normal: Vector3 = g.cross(rim).normalized()
				if normal.dot(rim - far) < 0.0:
					normal = -normal
				for v: Vector3 in [Vector3.ZERO, g, rim]:
					st.set_normal(normal)
					st.add_vertex(v)
	for i in SEGMENTS:
		for v: Vector3 in [far, _rim(far, TAU * float(i) / SEGMENTS), _rim(far, TAU * float(i + 1) / SEGMENTS)]:
			st.set_normal(Vector3.FORWARD)
			st.add_vertex(v)
	return st.commit()


func _rim(far: Vector3, at: float) -> Vector3:
	return far + Vector3(cos(at), sin(at), 0.0) * radius


## A cone's side from apex to the rim's arc starting at from and turning
## through sweep.
func _fan(st: SurfaceTool, apex: Vector3, far: Vector3, from: float, sweep: float) -> void:
	var steps: int = maxi(2, ceili(SEGMENTS * sweep / TAU))
	for i in steps:
		var a0: float = from + sweep * float(i) / steps
		var a1: float = from + sweep * float(i + 1) / steps
		var r0: Vector3 = _rim(far, a0)
		var r1: Vector3 = _rim(far, a1)
		var n0: Vector3 = _side_normal(apex, far, a0)
		var n1: Vector3 = _side_normal(apex, far, a1)
		st.set_normal((n0 + n1).normalized())
		st.add_vertex(apex)
		st.set_normal(n0)
		st.add_vertex(r0)
		st.set_normal(n1)
		st.add_vertex(r1)


## The outward normal of the side from apex where it meets the rim at at.
func _side_normal(apex: Vector3, far: Vector3, at: float) -> Vector3:
	var rim: Vector3 = _rim(far, at)
	var tangent := Vector3(-sin(at), cos(at), 0.0)
	var normal: Vector3 = tangent.cross(rim - apex).normalized()
	return normal if normal.dot(rim - far) >= 0.0 else -normal
