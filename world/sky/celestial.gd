## Where the sun, the moon and the stars are, as pure maths: no nodes, no
## state. The day/night rig (docs/systems/sky.md) asks it for directions from
## the game clock's day fraction and moon phase.
##
## The sun runs on one tilted circle about a celestial pole. The default pole
## is derived from the two approved quarry looks, so both lie exactly on the
## path: the day sun of goblin_quarry.tscn's DirectionalLight3D and the dusk
## sun of the old goblin_quarry.gd _go_dusk() (the rig since step 8). With declination 0 the sun is up for
## exactly half the day (06:00-18:00), the pole stands ~46.9 degrees up
## (the latitude) and noon is ~43.1 degrees high.
##
## Directions are unit vectors toward the body, in world space (Y up). The sky
## turns clockwise around the visible pole seen from above it, as in the
## northern hemisphere: a negative right-hand rotation about the pole.
class_name Celestial
extends RefCounted

## Game-clock seconds in one game day (72 real minutes). Mirrors GameClock.
const DAY_SECONDS := 4320.0

## normalize(dusk x day) for the approved poses: the visible celestial pole.
const DEFAULT_POLE := Vector3(0.3281443898, 0.7306294003, -0.5987503127)
## Hours (0-24, local solar time) at which the approved poses occur on the
## default path with declination 0. Noon is 12:00.
const DAY_HOUR := 13.7077827129
const DUSK_HOUR := 17.7069237639
## The approved poses themselves: toward the sun.
## Day: +Z of the quarry scene's DirectionalLight3D basis (elevation 38).
const DAY_SUN_DIR := Vector3(-0.695772, 0.615662, 0.369949)
## Dusk: the old _go_dusk() (now the rig, step 8), yaw -115.51 (atan2 of x over z), elevation 3.
const DUSK_SUN_YAW_DEG := -115.51
const DUSK_SUN_ELEVATION_DEG := 3.0

## Moon: how far from antisolar the phase may pull it, in hour angle. Real
## lunar motion (360) puts a new moon in the day sky; this compresses the
## month into +-swing around antisolar so the moon is up at midnight in every
## phase (the plan's "moon is up every night").
const MOON_PHASE_SWING_DEG := 45.0
## Moon declination offset toward the visible pole, degrees: its arc runs a
## little higher and longer than the sun's and is never exactly antisolar.
const DEFAULT_MOON_INCLINATION_DEG := 5.0
## Extra star turns per game day: a year of 96 days (twelve 8-day months).
const STAR_DRIFT_PER_DAY := 1.0 / 96.0


## Toward the sun at day_fraction (0 = midnight, 0.5 = noon). declination is
## in degrees, positive toward the pole.
static func sun_dir(day_fraction: float, pole: Vector3 = DEFAULT_POLE,
		declination: float = 0.0) -> Vector3:
	return _on_circle(hour_angle(day_fraction), pole, deg_to_rad(declination))


## Toward the moon. moon_phase 0 = new, 0.5 = full (antisolar), 0.25 = first
## quarter. The track is the antisolar point pulled by the phase toward where
## the real moon would be, compressed to +-MOON_PHASE_SWING_DEG of hour angle
## (it jumps sides at new moon, where it is unlit), and lifted toward the pole
## by inclination degrees. Light the disc from moon_lit_fraction(phase), not
## from the sun-moon angle: the compression breaks that geometry.
static func moon_dir(day_fraction: float, moon_phase: float,
		pole: Vector3 = DEFAULT_POLE,
		inclination: float = DEFAULT_MOON_INCLINATION_DEG,
		swing_deg: float = MOON_PHASE_SWING_DEG) -> Vector3:
	var p := fposmod(moon_phase, 1.0)
	# Real moon: H_sun - TAU * p. Waxing (p < 0.5) leads antisolar, so it is
	# already up at sunset; waning trails it and rises later.
	var offset := -(p - 0.5) * 2.0 * deg_to_rad(swing_deg)
	var h := hour_angle(day_fraction) + PI + offset
	return _on_circle(h, pole, deg_to_rad(inclination))


## Lit share of the moon's disc, 0 at new, 1 at full.
static func moon_lit_fraction(phase: float) -> float:
	return 0.5 - 0.5 * cos(TAU * phase)


## The star field's rotation about the pole at game-clock seconds, as a
## right-hand angle in radians (negative-going: the same sense as the sun).
## One turn per game day plus STAR_DRIFT_PER_DAY. 0 at seconds = 0.
static func star_angle(seconds: float) -> float:
	var day := floorf(seconds / DAY_SECONDS)
	var into := seconds - day * DAY_SECONDS
	var turns := into / DAY_SECONDS + fposmod(day * STAR_DRIFT_PER_DAY, 1.0) \
			+ into / DAY_SECONDS * STAR_DRIFT_PER_DAY
	return -TAU * fposmod(turns, 1.0)


## Degrees above the horizon.
static func elevation_deg(dir: Vector3) -> float:
	return rad_to_deg(asin(clampf(dir.normalized().y, -1.0, 1.0)))


## Hour angle in radians: 0 at noon, -PI/2 at 06:00, +PI/2 at 18:00.
static func hour_angle(day_fraction: float) -> float:
	return TAU * (day_fraction - 0.5)


## The day fraction at which the sun (or any point) is at dir's hour angle
## about pole; the inverse of sun_dir for points on the path.
static func day_fraction_for_dir(dir: Vector3, pole: Vector3 = DEFAULT_POLE) -> float:
	var axes := _axes(pole)
	var h := atan2(dir.dot(axes[1]), dir.dot(axes[0]))
	return fposmod(h / TAU + 0.5, 1.0)


## The dusk pose as goblin_quarry.gd builds it.
static func dusk_sun_dir() -> Vector3:
	var e := deg_to_rad(DUSK_SUN_ELEVATION_DEG)
	var y := deg_to_rad(DUSK_SUN_YAW_DEG)
	return Vector3(sin(y) * cos(e), sin(e), cos(y) * cos(e))


static func _on_circle(h: float, pole: Vector3, dec: float) -> Vector3:
	var p := pole.normalized()
	var axes := _axes(p)
	return (p * sin(dec) + (axes[0] * cos(h) + axes[1] * sin(h)) * cos(dec)).normalized()


## [n, w]: n is the circle's highest point (noon), w points toward 18:00.
static func _axes(pole: Vector3) -> Array[Vector3]:
	var p := pole.normalized()
	var n := Vector3.UP - p * p.y
	if n.length_squared() < 1e-12:
		n = Vector3.FORWARD # pole straight up: any horizontal noon will do
	n = n.normalized()
	return [n, n.cross(p)]
