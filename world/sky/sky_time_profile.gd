## A climate for the day/night cycle: the sky's moods keyed on sun elevation,
## and the sun and moon paths. The rig samples it with the sun's elevation each
## frame (docs/systems/sky.md). Between two keys the moods blend linearly;
## above the highest key and below the lowest the end key holds.
class_name SkyTimeProfile
extends Resource

## Preloaded rather than named, so the profile loads before the global class
## cache knows SkyMood and Celestial (headless script runs).
const Mood := preload("res://world/sky/sky_mood.gd")
const Cel := preload("res://world/sky/celestial.gd")

## The keys, each at its own elevation_deg. Any order; sampled sorted.
@export var keys: Array[Mood] = []

## The keys say all there is to say about the ground light: light_energy goes
## to 0 where the sun sets and moon_energy comes up where the moon takes over.
## Off: SkyDriver's own ramps ("Sun to moon") are laid over them.
@export var light_in_keys := false
## With light_in_keys: the sun as it reaches the air. The sky dims and reddens
## it itself, so it must not get the ground light, which has been through the
## air already. Same as the day key's light, or sky and scene drift by day.
@export var sky_sun_color := Color(1, 0.93, 0.8)
@export var sky_sun_energy := 2.3
## With light_in_keys: the sun elevations between which the sky hands over
## from the sun's to the moon's, wide enough that one is up before the other
## is gone (SkyDriver's sky_moon_below_deg and _blend_deg otherwise).
@export var sky_moon_from_deg := 0.0
@export var sky_moon_to_deg := -13.0

@export_group("Paths")
## The visible celestial pole (see Celestial.DEFAULT_POLE).
@export var pole := Cel.DEFAULT_POLE
## Sun declination, degrees toward the pole. 0 = 12 hours of day.
@export var declination_deg := 0.0
## Moon declination offset toward the pole, degrees.
@export var moon_inclination_deg := Cel.DEFAULT_MOON_INCLINATION_DEG
## How far from antisolar the moon's phase pulls it, degrees of hour angle.
@export var moon_phase_swing_deg := Cel.MOON_PHASE_SWING_DEG
## Game days in one lunar month: moon phase = fract(days / lunar_days).
@export var lunar_days := 8.0

var _sorted: Array[Mood] = []


## The mood at this sun elevation, written into out (allocated when null) and
## returned. At a key's elevation it is that key's values exactly.
func sample(sun_elevation_deg: float, out: Mood = null) -> Mood:
	if out == null:
		out = Mood.new()
	var ks := _keys_sorted()
	if ks.is_empty():
		return out
	if sun_elevation_deg <= ks[0].elevation_deg:
		out.copy_from(ks[0])
		return out
	for i in range(1, ks.size()):
		var hi := ks[i]
		if sun_elevation_deg <= hi.elevation_deg:
			var lo := ks[i - 1]
			var t := (sun_elevation_deg - lo.elevation_deg) / (hi.elevation_deg - lo.elevation_deg)
			out.set_lerp(lo, hi, t)
			return out
	out.copy_from(ks[ks.size() - 1])
	return out


func sun_dir(day_fraction: float) -> Vector3:
	return Cel.sun_dir(day_fraction, pole, declination_deg)


func moon_dir(day_fraction: float, moon_phase: float) -> Vector3:
	return Cel.moon_dir(day_fraction, moon_phase, pole, moon_inclination_deg,
			moon_phase_swing_deg)


## Moon phase (0 = new, 0.5 = full) after this many game days.
func moon_phase(days: float) -> float:
	return fposmod(days / lunar_days, 1.0)


## Re-sort after editing keys at run time.
func keys_changed() -> void:
	_sorted.clear()


func _keys_sorted() -> Array[Mood]:
	if _sorted.size() != keys.size():
		_sorted = keys.duplicate()
		_sorted.sort_custom(func(a: Mood, b: Mood) -> bool:
			return a.elevation_deg < b.elevation_deg)
	return _sorted
