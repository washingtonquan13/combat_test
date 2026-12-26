class_name Wind
extends RefCounted
## The one answer to "how does the air move here?", in metres a second. It
## adds up what an area blows (WindZone), the blasts still travelling and
## the hot air over fire. Whatever wind should move asks at(); whatever
## makes wind tells it (blast(), or a WindZone in the scene). Only looks
## read it: nothing in the rules may depend on it.
## Owner doc: docs/systems/wind.md.

## A blast's wind reaches this many times the blast's own radius.
const BLAST_REACH := 2.5
## How long the push lasts at one place once the front has reached it.
const BLAST_SECONDS := 0.55
## Speed at which a blast's front crosses the air.
const BLAST_FRONT := 14.0
## A blast this fast leaves nothing of the area's wind.
const BLAST_OVER := 6.0
## Speed of the hot air rising right over a fire, and how far beside the
## fire and above the ground it is still felt.
const FIRE_RISE := 12.0
const FIRE_REACH := 1.5
const FIRE_HEIGHT := 4.0

static var _zones: Array[WindZone] = []
static var _blasts: Array[Dictionary] = []


## The clock wind runs on: game seconds, counted in physics ticks, so gusts
## are the same at any frame rate.
static func now() -> float:
	return float(Engine.get_physics_frames()) / Engine.physics_ticks_per_second


## The wind at a place, without the fire (see fire_at).
static func at(world: World3D, place: Vector3) -> Vector3:
	var time := now()
	var wind := Vector3.ZERO
	var blown := Vector3.ZERO
	for zone in _zones:
		if zone.get_world_3d() == world:
			wind += zone.blows(place, time)
	for i in range(_blasts.size() - 1, -1, -1):
		var one := _blasts[i]
		if time > one.over:
			_blasts.remove_at(i)
		elif one.world == world.get_instance_id():
			blown += _push(one, place, time)
	# A blast shoves the area's own air aside while it passes.
	return wind * maxf(0.0, 1.0 - blown.length() / BLAST_OVER) + blown


## Air thrown outward from centre, by an explosion of this radius. speed is
## what it blows at the centre.
static func blast(world: World3D, centre: Vector3, radius: float, speed: float = 26.0) -> void:
	if world == null:
		return
	var time := now()
	_blasts.append({world = world.get_instance_id(), centre = centre, reach = radius * BLAST_REACH, speed = speed,
			start = time, over = time + radius * BLAST_REACH / BLAST_FRONT + BLAST_SECONDS})


static func _push(one: Dictionary, place: Vector3, time: float) -> Vector3:
	var away: Vector3 = place - one.centre
	var far := away.length()
	var since: float = time - one.start - far / BLAST_FRONT
	if far >= float(one.reach) or since <= 0.0 or since >= BLAST_SECONDS:
		return Vector3.ZERO
	var part := since / BLAST_SECONDS
	# Hits at once and dies away.
	var reach: float = one.reach
	var strength: float = smoothstep(0.0, 0.08, part) * pow(1.0 - part, 1.5) * (1.0 - far / reach)
	return (away.normalized() if far > 0.01 else Vector3.UP) * one.speed * strength


## The hot air of burning ground near a place: up, and a little away from
## the fire. feet is the ground under the place. Reads the surfaces, so ask
## a few times a second, not every tick.
static func fire_at(context: WorldContext, feet: Vector3, height: float, of: Unit = null) -> Vector3:
	if height > FIRE_HEIGHT or not context:
		return Vector3.ZERO
	var hot := 0.0
	var away := Vector3.ZERO
	for ring in 3:
		var out := FIRE_REACH * ring / 2.0
		for k in (8 if ring else 1):
			var side := Vector3(cos(k * TAU / 8.0), 0.0, sin(k * TAU / 8.0)) * out
			if SurfaceManager.element_at(Surface.Element.FIRE, feet + side, context, of):
				var share := 1.0 - 0.7 * ring / 2.0
				hot += share
				away -= side * share
	if hot == 0.0:
		return Vector3.ZERO
	var strength := minf(1.0, hot / 2.5) * (1.0 - height / FIRE_HEIGHT)
	return (Vector3.UP + away.limit_length(1.0) * 0.35) * FIRE_RISE * strength


static func _enter(zone: WindZone) -> void:
	_zones.append(zone)


static func _leave(zone: WindZone) -> void:
	_zones.erase(zone)
