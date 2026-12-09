class_name SpawnSurfaceEffect
extends AbilityEffect
## Creates a persistent Surface on the battlefield at a ground point —
## target here is a Vector3 (an AoE center), the same shape as
## AreaDamageEffect/AreaApplyStatusEffect, pairing with AreaTargeting the
## same way. Unlike those two, this doesn't affect any unit itself at the
## moment of casting — it just hands off to SurfaceManager, which is what
## actually checks unit overlap, on an ongoing basis, every round from
## here on (see that file). Combine with AreaDamageEffect in the same
## ability's effects array for something like "the initial fireball
## blast, AND it leaves a patch of fire behind" — the instant blast and
## the lingering surface are deliberately two separate effects rather
## than one effect trying to do both.
##
## radius is NOT set here — same single-source-of-truth reasoning as
## AreaDamageEffect: read from ability.targeting.radius (AreaTargeting) so
## the surface's actual footprint can never drift from what the targeting
## indicator showed the player before they committed to the cast.

@export var surface: Surface
## For a cone or an aerial blast: seconds a front takes to spread the
## surface out to the cone's end or the blast's radius, fast then slowing,
## instead of it spreading in at once. Fire Breath and Explosive Fireball
## match their fire's front_seconds (fire_breath.tscn, fireball_blast.gd),
## so the ground catches as the fire reaches it. 0 for the usual spread.
@export var front_seconds: float = 0.0
## How far a disc or a burst reaches, when that is not the ability's own
## radius (an oil barrel burns a smaller patch than its blast hurts).
## 0 takes the ability's.
@export var radius: float = 0.0


func apply(attacker: Unit, target, ability: Ability, _is_critical: bool) -> Dictionary:
	if target is LineTarget and surface:
		SurfaceManager.spawn_wall(surface, target.from, target.to, attacker)
		return {"spawned_surface": surface.surface_name}
	if not target is Vector3 or not surface:
		return {}

	var cone := ability.targeting as ConeTargeting
	if cone:
		SurfaceManager.spawn_cone(surface, cone.origin(attacker, target), cone.direction(attacker, target), cone.length, cone.half_angle(), attacker, front_seconds)
		return {"spawned_surface": surface.surface_name}

	var targeting := ability.targeting as AreaTargeting
	if not targeting:
		return {}

	if targeting is AerialAreaTargeting and surface.shape == Surface.Shape.DISC:
		# A blast aimed anywhere in the air: only the floor its sphere reaches.
		if SurfaceManager.spawn_burst(surface, target, _reach(targeting), attacker, front_seconds) == null:
			return {}
		return {"spawned_surface": surface.surface_name}
	SurfaceManager.spawn(surface, target, _reach(targeting), attacker)
	return {"spawned_surface": surface.surface_name}


## Nobody cast it (a trap): the surface lands at point in source's world.
## Only an area's disc or cloud; a cone or a wall needs someone aiming.
func apply_from(source: Node3D, point: Vector3, ability: Ability) -> Dictionary:
	var targeting := ability.targeting as AreaTargeting
	if targeting == null or not surface:
		return {}
	if targeting is AerialAreaTargeting and surface.shape == Surface.Shape.DISC:
		if SurfaceManager.spawn_burst(surface, point, _reach(targeting), source, front_seconds) == null:
			return {}
	else:
		SurfaceManager.spawn(surface, point, _reach(targeting), source)
	return {"spawned_surface": surface.surface_name}


func _reach(targeting: AreaTargeting) -> float:
	return radius if radius > 0.0 else targeting.radius


func can_apply_from() -> bool:
	return true


func describe() -> String:
	return "Creates a %s surface" % (surface.surface_name if surface else "(no surface set)")
