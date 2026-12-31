class_name GrantFlightEffect
extends AbilityEffect
## Applies flying_status to attacker and lifts them takeoff_height
## straight up, eased via Tween over a duration scaled by takeoff_height
## (distance/vertical_speed, clamped to [min_ascend_duration,
## max_ascend_duration]) rather than a fixed time or an instant teleport
## — see Unit.land() for the matching landing animation (same
## TRANS_SINE/EASE_IN_OUT curve and same distance-scaled pacing logic,
## so takeoff and landing read as one consistent "this is what airborne
## motion looks like" language rather than two independently-tuned
## effects). Relative (current height + takeoff_height), not an absolute
## Y, so it lifts correctly from whatever height the caster is already
## standing at (a platform, not just y=0).

@export var flying_status: StatusEffect
## Metres lifted at every size: a fixed hop, so a big flier stays in
## melee reach of the ground. See lift_target_y.
@export var takeoff_height: float = 3.0
## Vertical ascent speed (m/s) — see Unit.vertical_speed for why landing
## uses the same idea (kept as a separate value here since takeoff has
## a single call site and landing has several).
@export var vertical_speed: float = 6.0
## Floor on the ascend duration — keeps a tiny takeoff_height from
## reading as an instant snap.
@export var min_ascend_duration: float = 0.15
## Ceiling on the ascend duration. Same rationale as
## Unit.max_land_duration: a generous standalone backstop (not derived
## from any flight-altitude constant) so it never engages for any
## realistic takeoff_height and every normal takeoff reads as true
## constant velocity — it only guards against an unusually large
## takeoff_height set on some future ability.
@export var max_ascend_duration: float = 4.0
## Seconds on the ground between the cast and the climb: room for a
## takeoff clip's crouch to read as the push that lifts the body, rather
## than as a crouch performed already in the air. A body whose takeoff clip
## marks its own "liftoff" goes by that instead (UnitAnimator.liftoff_seconds).
@export var lift_delay: float = 0.0


func apply(attacker: Unit, _target, _ability: Ability, _is_critical: bool) -> Dictionary:
	if not flying_status:
		return {}

	attacker.apply_status(flying_status, attacker)
	attacker.took_off.emit(attacker)
	# Clamped to the same flight envelope every other altitude write in
	# this project already respects (Unit.set_flight_altitude(),
	# UnitMovement.plan_route(), movement_indicator.gd's own preview) —
	# this was the one unclamped write. Without it, taking off from
	# anywhere within takeoff_height of the flight ceiling
	# (NavigationGrid.flight_ceiling_at) left the unit above the ceiling,
	# which NavigationGrid.is_valid_cell() hard-rejects for a flying query
	# — every subsequent find_path() call, preview or real, then starts
	# from a cell the grid considers invalid and returns nothing: no
	# indicator, no movement, until landing brought the unit back into the
	# valid range.
	var target_y: float = lift_target_y(attacker)
	# The unit's next move should hold this new height by default, not
	# snap back toward wherever flight_target_altitude was last left
	# (0.0, or a stale value from a previous flight) — see
	# Unit.set_flight_altitude()/movement_indicator.gd's Ctrl-drag
	# handling for how the player changes this afterward. Set immediately
	# rather than waiting for the ascend animation to finish, so anything
	# reading it mid-animation (the movement preview, an AI decision)
	# already sees the real final altitude, not a stale one.
	attacker.flight_target_altitude = target_y

	# Distance actually traveled (not the nominal takeoff_height) — the
	# two only diverge in the clamped near-ceiling case, same "duration
	# tracks the real distance" discipline Unit.land() already uses for
	# its own descent.
	var ascent: float = target_y - attacker.global_position.y
	var duration: float = clampf(ascent / vertical_speed, min_ascend_duration, max_ascend_duration)

	attacker.begin_busy()
	var tween: Tween = attacker.carry_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	var animator: UnitAnimator = attacker.animator()
	var wait: float = animator.liftoff_seconds(lift_delay) if animator else lift_delay
	if wait > 0.0:
		tween.tween_interval(wait)
	tween.tween_property(attacker, "global_position:y", target_y, duration)
	tween.finished.connect(attacker.end_busy)

	SystemLog.print("%s takes to the air." % LogFormat.unit_name(attacker))
	return {}


## The height unit's takeoff climbs to: takeoff_height above where it
## stands, clamped to the flight envelope. AiScorer prices takeoffs with
## this same call.
func lift_target_y(unit: Unit) -> float:
	var lift: Vector3 = unit.global_position + Vector3.UP * takeoff_height
	return UnitMovement.clamp_flight_altitude(lift.y, lift, unit)


## Whether any of these abilities lets its owner take off: what the
## sheet's Air Move and Unit.can_fly read, body or not.
static func granted_by(abilities: Array) -> bool:
	for ability in abilities:
		if ability:
			for effect in ability.effects:
				if effect is GrantFlightEffect:
					return true
	return false


func describe() -> String:
	return "Grants flight"
