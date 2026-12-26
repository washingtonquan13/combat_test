class_name ArcShot
extends ShotPath
## An arrow's flight: a shallow curve from the eye to what was aimed at,
## rising `rise` metres for each metre of distance at its top
## (AttackRow.arc). It clears a low wall or a head in the way that a
## straight line would meet. Where the curve is blocked and the straight
## line is not (a low ceiling), the shot is loosed flat instead, so an
## archer can always shoot where a gunner could.
##
## The curve starts at the eye, as every shot's line does; the arrow on
## screen leaves the hand and flies the same height (ProjectileStep).

## Pieces the curve is traced and drawn in.
const SEGMENTS: int = 12

var rise: float = 0.0


func _init(rise_per_metre: float = 0.0) -> void:
	rise = rise_per_metre


func is_clear(attacker: Unit, target, obstruction_mask: int = 1) -> bool:
	return not _route(attacker, target, obstruction_mask).is_empty()


## The clear path to target, or with none the curve to where it was
## aimed (LineOfSight.shot_to), for a preview to draw as blocked.
func points(attacker: Unit, target, obstruction_mask: int = 1) -> PackedVector3Array:
	var route: PackedVector3Array = _route(attacker, target, obstruction_mask)
	if not route.is_empty():
		return route
	var from: Vector3 = LineOfSight.shot_from(attacker)
	return curve(from, LineOfSight.shot_to(target, attacker, obstruction_mask), height(from, LineOfSight.shot_to(target, attacker, obstruction_mask)))


## How high above the straight line the curve from `from` to `to` peaks.
func height(from: Vector3, to: Vector3) -> float:
	return rise * from.distance_to(to)


## The height an arrow from attacker flies to `to` at: the curve's, or 0
## when only the flat shot is clear.
func flown_height(attacker: Unit, to: Vector3, obstruction_mask: int = 1) -> float:
	var from: Vector3 = LineOfSight.shot_from(attacker)
	var peak: float = height(from, to)
	if LineOfSight.has_clear_path(attacker, curve(from, to, peak), obstruction_mask):
		return peak
	if LineOfSight.has_clear_path(attacker, PackedVector3Array([from, to]), obstruction_mask):
		return 0.0
	return peak


## The curve from `from` to `to` peaking `peak` above the line between
## them (ProjectileStep's own formula).
static func curve(from: Vector3, to: Vector3, peak: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in range(SEGMENTS + 1):
		var t: float = float(i) / SEGMENTS
		var point: Vector3 = from.lerp(to, t)
		point.y += peak * 4.0 * t * (1.0 - t)
		points.append(point)
	return points


## The first clear path to one of target's aim points: the curve to
## each, then the flat line to each. Empty when there is none.
func _route(attacker: Unit, target, obstruction_mask: int) -> PackedVector3Array:
	var from: Vector3 = LineOfSight.shot_from(attacker)
	var ends: Array[Vector3] = LineOfSight.aim_points(target)
	var exclude: Array = LineOfSight.bodies_of(target)
	var into := LineOfSight.space_of(target, attacker)
	for end in ends:
		var arc: PackedVector3Array = curve(from, end, height(from, end))
		if LineOfSight.has_clear_path(attacker, arc, obstruction_mask, exclude, into):
			return arc
	for end in ends:
		var flat := PackedVector3Array([from, end])
		if LineOfSight.has_clear_path(attacker, flat, obstruction_mask, exclude, into):
			return flat
	return PackedVector3Array()
