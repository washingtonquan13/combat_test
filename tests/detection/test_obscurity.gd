extends AiTestCase
## How obscured a spot is (BG3's three tiers) and what that does to a
## sneaker. In a real world: shadow and clouds belong to a WorldContext,
## which the bare test floor has none of.


const SWEEPS: int = 40

var DARKNESS: Ability = load("res://data/abilities/darkness.tres")


func wants_world() -> bool:
	return true


func run() -> void:
	_the_quick_contest()
	await _obscurity_tiers()
	await _dark_vision_sees_into_darkness_as_light()
	await _a_sneaker_in_shadow_is_rolled_once_a_round()
	await _contest_in_shadow_however_close()


## The three tiers, from the world: open ground is CLEAR, a darkness
## cloud toward the sun shades the spot (LIGHT, one tier less to Dark Vision),
## and inside the cloud is HEAVY.
func _obscurity_tiers() -> void:
	var watcher: Unit = spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3.ZERO)
	var subject: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3(0.0, 0.0, -6.0))
	var context: WorldContext = WorldManager.context_for(subject)
	check("open ground is CLEAR",
		_obscurity(watcher, subject) == UnitAwareness.Obscurity.CLEAR)

	var cloud_centre: Vector3 = await _darkness_over(subject)
	check("under a darkness cloud is LIGHT",
		_obscurity(watcher, subject) == UnitAwareness.Obscurity.LIGHT)
	watcher.dark_vision = true
	check("and CLEAR to Dark Vision",
		_obscurity(watcher, subject) == UnitAwareness.Obscurity.CLEAR)
	check("inside the cloud is HEAVY",
		DetectionManager.obscurity_at(cloud_centre - Vector3.UP * Shadows.LIFT, context)
			== UnitAwareness.Obscurity.HEAVY)

	SurfaceManager.expire_all_clouds(context)
	free_spawned()


## GURPS Quick Contest verdicts, from built rolls (margin = target - roll).
func _the_quick_contest() -> void:
	check("both fail: the sneaker who failed by less hides",
		DetectionManager.sneaker_hides(_roll(-1), _roll(-3)))
	check("both fail: the observer who failed by less spots",
		not DetectionManager.sneaker_hides(_roll(-3), _roll(-1)))
	check("a Stealth critical success hides, even against a better margin",
		DetectionManager.sneaker_hides(_roll(1, true), _roll(5)))
	check("a Stealth critical failure is spotted, even when Perception fails",
		not DetectionManager.sneaker_hides(_roll(-9, false, true), _roll(-5)))
	check("a Perception critical success spots, even against a better margin",
		not DetectionManager.sneaker_hides(_roll(5), _roll(1, true)))
	check("only the observer succeeding spots",
		not DetectionManager.sneaker_hides(_roll(-1), _roll(0)))
	check("a tie leaves the sneaker hidden",
		DetectionManager.sneaker_hides(_roll(2), _roll(2)))


func _roll(margin: int, critical_success: bool = false, critical_failure: bool = false) -> Dictionary:
	return {margin = margin, success = margin >= 0 or critical_success,
		critical_success = critical_success, critical_failure = critical_failure}


## Standing inside a darkness cloud is HEAVY; to Dark Vision it is LIGHT.
func _dark_vision_sees_into_darkness_as_light() -> void:
	var watcher: Unit = spawn_unit(&"enemy", 10, 12, 20, [melee()], Vector3.ZERO)
	var subject: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3(0.0, 0.0, -6.0))
	var context: WorldContext = WorldManager.context_for(subject)
	SurfaceManager.spawn((DARKNESS.effects[0] as SpawnSurfaceEffect).surface,
		subject.global_position + Vector3.UP * Shadows.LIFT, 1.0, subject)
	await get_tree().process_frame
	check("inside darkness is HEAVY",
		_obscurity(watcher, subject) == UnitAwareness.Obscurity.HEAVY)
	watcher.dark_vision = true
	check("and LIGHT to Dark Vision",
		_obscurity(watcher, subject) == UnitAwareness.Obscurity.LIGHT)
	SurfaceManager.expire_all_clouds(context)
	free_spawned()


## A sneaker in the open is spotted even though this round's contest was
## already won; in shadow a won contest holds however close they creep
## (there is no near circle: BG3 has none).
func _contest_in_shadow_however_close() -> void:
	_ensure_out_of_combat()
	var watcher: Unit = spawn_unit(&"neutral", 10, 12, 20, [melee()], Vector3.ZERO)
	var subject: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3(0.0, 0.0, -6.0))
	watcher.snap_face_point(subject.global_position)
	var context: WorldContext = WorldManager.context_for(subject)
	subject.sneaking = true
	watcher.awareness().hidden_from[subject.get_instance_id()] = true
	DetectionManager.scan()
	check("a sneaker in the open is spotted", watcher.awareness().is_aware_of(subject))

	watcher.awareness().reset()
	subject.global_position = Vector3(0.0, 0.0, -1.5)
	await _darkness_over(subject)
	check("(the close sneaker is in shadow)",
		_obscurity(watcher, subject) == UnitAwareness.Obscurity.LIGHT)
	subject.sneaking = false
	DetectionManager.scan()
	check("(not sneaking, the same spot is spotted)", watcher.awareness().is_aware_of(subject))
	watcher.awareness().reset()
	subject.sneaking = true
	watcher.awareness().hidden_from[subject.get_instance_id()] = true
	DetectionManager.scan()
	check("a close sneaker in shadow who won the contest stays hidden",
		not watcher.awareness().is_aware_of(subject))

	SurfaceManager.expire_all_clouds(context)
	if CombatManager.any_combat_running():
		CombatManager.end_combat(&"")
	free_spawned()


## How obscured subject is to watcher, as detection asks.
func _obscurity(watcher: Unit, subject: Unit) -> UnitAwareness.Obscurity:
	return DetectionManager.obscurity_for(watcher, subject)


## In shadow, walking is seen at once; sneaking means a Stealth contest,
## and a won contest holds for the rest of the round rather than being
## re-rolled every sweep.
func _a_sneaker_in_shadow_is_rolled_once_a_round() -> void:
	_ensure_out_of_combat()
	var watcher: Unit = spawn_unit(&"neutral", 10, 12, 20, [melee()], Vector3.ZERO)
	var subject: Unit = spawn_unit(&"player", 10, 12, 20, [melee()], Vector3(0.0, 0.0, -6.0))
	watcher.snap_face_point(subject.global_position)
	var context: WorldContext = WorldManager.context_for(subject)
	await _darkness_over(subject)

	DetectionManager.scan()
	check("walking in shadow in plain view is spotted on the first sweep",
		watcher.awareness().is_aware_of(subject))
	watcher.awareness().reset()

	subject.sneaking = true
	watcher.awareness().hidden_from[subject.get_instance_id()] = true
	var noticed: bool = _sweep_until_aware(watcher, subject)
	check("a sneaker who won this round's contest stays hidden all round", not noticed)

	RoundClock.tick_world(context)
	check("the next round spends it", watcher.awareness().hidden_from.is_empty())

	# The real contest, through scan(): replay each seed's rolls by hand
	# (Stealth first, then Perception) and the sweep must agree, keeping
	# a win for the round and spotting on a loss.
	var agreed: bool = true
	var outcomes: Dictionary = {}
	for i in SWEEPS:
		watcher.awareness().reset()
		# A neutral that catches it warns it off and it stands: crouch again.
		subject.sneaking = true
		seed(i)
		var hides: bool = DetectionManager.sneaker_hides(
			SuccessRoll.roll_vs(DetectionManager._stealth_of(subject)),
			SuccessRoll.roll_vs(floori(watcher.get_stat(StatIds.PER))))
		seed(i)
		DetectionManager.scan()
		outcomes[hides] = true
		var kept: bool = watcher.awareness().hidden_from.has(subject.get_instance_id())
		if watcher.awareness().is_aware_of(subject) == hides or kept != hides:
			agreed = false
	check("the sweep rolls the contest and keeps a win (both outcomes seen)",
		agreed and outcomes.size() == 2)

	SurfaceManager.expire_all_clouds(context)
	if CombatManager.any_combat_running():
		CombatManager.end_combat(&"")
	free_spawned()


## A darkness cloud between unit and the sun, which is where Shadows
## looks (the sun is slanted, so straight overhead would miss). It shades
## the ground at unit's feet without lying across a watcher's line of
## sight to the body. Returns the cloud's centre.
func _darkness_over(unit: Unit) -> Vector3:
	var dark: Surface = (DARKNESS.effects[0] as SpawnSurfaceEffect).surface
	var sun: DirectionalLight3D = Shadows._sun_of(WorldManager.context_for(unit))
	var toward: Vector3 = sun.global_basis.z.normalized() if sun else Vector3.UP
	var centre: Vector3 = unit.global_position + Vector3.UP * Shadows.LIFT + toward * 2.0
	SurfaceManager.spawn(dark, centre, 1.0, unit)
	await get_tree().process_frame
	return centre


func _ensure_out_of_combat() -> void:
	for encounter in CombatManager.encounters.duplicate():
		if is_instance_valid(encounter) and encounter.is_running:
			encounter.finish(&"")


func _sweep_until_aware(observer: Unit, subject: Unit) -> bool:
	for i in SWEEPS:
		DetectionManager.scan()
		if observer.awareness().is_aware_of(subject):
			return true
	return false
