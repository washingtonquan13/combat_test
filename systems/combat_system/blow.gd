class_name Blow
extends RefCounted
## A hit as the body taking it feels it: where it came from, where on the
## body it landed and how hard it shoves. Owned by the combat system (see
## docs/systems/combat.md). A damaging effect makes one with struck() and
## hands it to Unit.take_damage; nothing reads it while the unit lives.
## Only the hit that kills is used, by Corpse, to throw the ragdoll the way
## the blow went instead of letting it crumple where it stood.
##
## How hard is GURPS's knockback (B378) turned into a speed: basic damage
## over the target's ST - 2, weighted by how much of that kind of hit is
## shove (WEIGHT), or by the attack row's own `death_push` where it has one.

## Metres per second the whole body gets per point of basic damage, at
## weight 1, against ST 3 (ST - 2 = 1).
const SPEED_PER_POINT: float = 2.0
## Any blow that pushes at all tips the body at least this fast.
const MIN_SPEED: float = 0.8
const MAX_SPEED: float = 6.0
## How much of the push goes upward, as a share of the level push.
const LIFT: float = 0.15
## How much of a wound type's damage is shove. A crushing blow is all
## shove, a cut less, a point or a bullet goes in more than it pushes,
## flame barely pushes, acid and poison not at all.
const WEIGHT: Dictionary = {
	DamageResolver.WoundType.CRUSHING: 1.0,
	DamageResolver.WoundType.CUTTING: 0.7,
	DamageResolver.WoundType.IMPALING: 0.4,
	DamageResolver.WoundType.SMALL_PIERCING: 0.3,
	DamageResolver.WoundType.PIERCING: 0.4,
	DamageResolver.WoundType.LARGE_PIERCING: 0.5,
	DamageResolver.WoundType.HUGE_PIERCING: 0.6,
	DamageResolver.WoundType.BURNING: 0.2,
	DamageResolver.WoundType.CORROSION: 0.0,
	DamageResolver.WoundType.TOXIC: 0.0,
}

var from: Vector3 = Vector3.ZERO
var at: Vector3 = Vector3.ZERO
## Metres per second the whole body is sent at.
var speed: float = 0.0


## The blow `raw` points of basic damage of `wound_type` land on `target`
## from `from_point`, or null when it shoves nothing (not a unit, no
## damage, a kind with no shove). `by` is who struck: the part its use was
## aimed at is where the blow lands (AbilityAction.struck_point), else the
## chest. `weight` at 0 or more replaces the wound type's WEIGHT.
static func struck(target, from_point: Vector3, raw: int, wound_type: DamageResolver.WoundType,
		by: Unit = null, weight: float = -1.0) -> Blow:
	if not target is Unit or raw <= 0:
		return null
	var share: float = weight if weight >= 0.0 else float(WEIGHT.get(wound_type, 0.0))
	if share <= 0.0:
		return null
	var blow := Blow.new()
	blow.from = from_point
	blow.at = _landing(target, by)
	var st: float = maxf((target as Unit).get_stat(StatIds.ST) - 2.0, 1.0)
	blow.speed = clampf(SPEED_PER_POINT * raw * share / st, MIN_SPEED, MAX_SPEED)
	return blow


## The velocity the body gets: level, away from where the blow came from,
## with a little lift. Straight up when it came from right above or below.
func velocity() -> Vector3:
	var along := Vector3(at.x - from.x, 0.0, at.z - from.z)
	if along.length() < 0.001:
		return Vector3.UP * speed * LIFT
	return (along.normalized() + Vector3.UP * LIFT) * speed


static func _landing(target: Unit, by: Unit) -> Vector3:
	if is_instance_valid(by):
		for action: AbilityAction in [by.current_action, by.released_action]:
			if action and typeof(action.target) == TYPE_OBJECT and action.target == target:
				return action.struck_point()
	return LineOfSight.aim_points(target)[0]
