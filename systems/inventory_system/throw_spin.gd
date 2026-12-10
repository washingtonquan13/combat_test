class_name ThrowSpin
extends Resource
## How a thrown thing turns in the air (ItemDefinition.throw_spin): an axe
## wheels end over end, a javelin or an arrow flies point first and rolls
## along its shaft, anything else tumbles. Read by GroundItem.fly_to for an
## item thrown from the bag or the hand, and by ProjectileStep for a shot
## (an arrow, a bolt).
##
## Frames are the weapon model convention (assets/weapons/CREDITS.md): the
## grip is the origin and the blade or point runs along the model's +Y.
## turn() answers in that frame, so an item lying on its side (GroundItem
## lays its model down) or a projectile scene pointing down -Z each map it
## to their own.

enum Axis {
	## Wheels about the axis across the flight, the long axis sweeping
	## through the vertical plane of travel: a throwing axe or knife.
	END_OVER_END,
	## Point first along the curve, rolling about the shaft: a javelin, an
	## arrow, a bolt.
	ROLL,
	## Turns about a slanted axis, loose and slow: a bottle, a rock, a sack.
	TUMBLE,
}

## Anything with no spin of its own: a slow tumble.
const DEFAULT_PATH: String = "res://data/throw_spins/tumble.tres"

@export var axis: Axis = Axis.TUMBLE
@export var turns_per_second: float = 1.0
## How far up the model's +Y it turns about, metres: an axe wheels about
## its weight in the head, not about the grip.
@export var pivot: float = 0.0
## A faint ribbon behind the flight, from the model's +Y at `trail_from`
## metres (the point of a javelin, the head of an axe). Off when 0.
@export var trail_width: float = 0.0
@export var trail_from: float = 0.0
@export var trail_color: Color = Color(1.0, 0.97, 0.9, 0.18)


static func default_spin() -> ThrowSpin:
	return load(DEFAULT_PATH)


## The model's turn `seconds` into a flight heading along `travel` (world
## space, need not be level), as a basis whose +Y is the model's long axis.
func turn(travel: Vector3, seconds: float) -> Basis:
	var angle: float = TAU * turns_per_second * seconds
	var ahead: Vector3 = travel.normalized() if travel.length() > 0.0001 else Vector3.FORWARD
	var level: Vector3 = Vector3(ahead.x, 0.0, ahead.z)
	level = level.normalized() if level.length() > 0.0001 else Vector3.FORWARD
	var across: Vector3 = level.cross(Vector3.UP).normalized()
	match axis:
		Axis.END_OVER_END:
			# Starts raised overhead (long axis up) and wheels forward.
			var up: Vector3 = Vector3.UP.rotated(across, -angle)
			return Basis(up.cross(across).normalized(), up, across).orthonormalized()
		Axis.ROLL:
			var side: Vector3 = ahead.cross(Vector3.UP)
			side = side.normalized() if side.length() > 0.0001 else across
			side = side.rotated(ahead, angle)
			return Basis(side, ahead, side.cross(ahead).normalized()).orthonormalized()
		_:
			var tilt: Vector3 = (across + Vector3.UP * 0.6).normalized()
			return Basis(tilt, angle) * Basis(Vector3.RIGHT, PI * 0.5)


## Where the model's origin (its grip) goes so that it turns about the
## pivot, which is at `point`.
func origin_for(point: Vector3, basis: Basis) -> Vector3:
	return point - basis.y * pivot
