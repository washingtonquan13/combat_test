class_name HydrosphereConstruct
extends InteractableProp
## The Hydrosphere as a thing in the world (data/abilities/hydrosphere.tres,
## SummonObjectEffect): a globe of water hovering over a ground point. Its
## look is hydrosphere.gd (made here, a sibling in the same parent so it
## can finish its collapse after this body is gone); this is the rules.
##
## - A summoned OBJECT: its Breakable child gives it HP, DR and the
##   Diffuse injury of water (B380), and makes it a target for anyone -
##   attacks, area spells, the right-click Attack. No turns, no commands.
## - Water is absorbed (Breakable.absorbs): a water attack does it no harm;
##   it drinks it and answers.
## - A unit's attack of FROST, LIGHTNING or WATER that lands on it
##   (Breakable.element_hit), cast by anyone, sets off a wave out to
##   WAVE_R round it, hitting everyone there whatever their side
##   (AbilityRunner.run_at): its frost_wave, lightning_wave or water_wave
##   ability, whose radius the look's wave runs out to. What the wave does
##   to the ground (water freezing, water charged, fire put out) is
##   SurfaceManager.touch's, from run_at; the water pulse lays its own
##   water (its SpawnSurfaceEffect).
## - Drips a real puddle (puddle: Water) of Hydro.PUDDLE_R under itself,
##   laid again every PUDDLE_REFRESH seconds while it stands, unless the
##   ground there is something else now (frozen, charged: that runs its
##   course). Its collapse splashes out a wider one (Hydro.SPLASH_GROW).
## - Ends (dismiss: the collapse and splash) when it breaks or when the
##   caster's maintained status comes off (EndSummonedObjectBehavior).
##   Breaking it takes that status off the caster. The caster dying ends
##   it too.
## - Not saved (spawned things don't persist; the status takes itself off
##   on load).

const Hydro := preload("res://scenes/vfx/hydrosphere/hydrosphere.gd")
## Seconds between layings of the puddle: well inside Water's rounds.
const PUDDLE_REFRESH := 3.0

@export var frost_wave: Ability
@export var lightning_wave: Ability
@export var water_wave: Ability
## The ground water under the globe.
@export var puddle: Surface = preload("res://data/surfaces/water.tres")

## Set by SummonObjectEffect before it enters the tree.
var caster: Unit
var upkeep_status: StatusEffect
## The look (hydrosphere.gd).
var visual: Node3D

var _ending: bool = false
var _puddle_timer: Timer


func _ready() -> void:
	super._ready()
	var prop := Breakable.of(self)
	if prop:
		prop.broken.connect(_on_broken)
		prop.element_hit.connect(_on_element_hit)
	if is_instance_valid(caster):
		caster.died.connect(_on_caster_died)
	# The look goes in the same parent, at the ground point: it outlives
	# this body for its collapse.
	_place_visual.call_deferred()
	_rebake.call_deferred()


func _place_visual() -> void:
	if not is_inside_tree() or _ending:
		return
	visual = Hydro.summon(get_parent(), position)
	# The collapse's splash lands water wider: from the look, which
	# outlives this body.
	if puddle:
		visual.splashed.connect(SurfaceManager.spawn.bind(puddle, ground_point(),
				Hydro.PUDDLE_R * Hydro.SPLASH_GROW, visual, 0.6))
		# The first puddle gathers as the globe does.
		SurfaceManager.spawn(puddle, ground_point(), Hydro.PUDDLE_R, self, 0.8, 0.1)
		_puddle_timer = Timer.new()
		_puddle_timer.wait_time = PUDDLE_REFRESH
		_puddle_timer.timeout.connect(_keep_puddle)
		add_child(_puddle_timer)
		_puddle_timer.start()


## Lays the puddle again, topping its water up, while the ground under
## the globe is still water or dry again; ice or charged water there
## runs its own course first.
func _keep_puddle() -> void:
	if _ending or not is_inside_tree():
		return
	var context: WorldContext = WorldManager.context_for(self)
	var under: Surface = SurfaceManager.surface_at(ground_point(), context)
	if under == null or under == puddle:
		SurfaceManager.spawn(puddle, ground_point(), Hydro.PUDDLE_R, self)


func _rebake() -> void:
	var prop := Breakable.of(self)
	if prop and is_inside_tree():
		NavigationGrid.invalidate_region(_world_root(), prop.box())


func _world_root() -> Node:
	var ctx: WorldContext = WorldManager.context_for(self)
	if ctx and ctx.world_root and ctx.contains(self):
		return ctx.world_root
	return get_parent()


## The ground point it hangs over: what a wave runs out from.
func ground_point() -> Vector3:
	return global_position


func globe_centre() -> Vector3:
	return global_position + Vector3.UP * Hydro.HOVER


## The spell ends: the globe collapses into a splash and this body goes
## at once (nothing left to hit while the water falls).
func dismiss() -> void:
	if _ending:
		return
	_ending = true
	if is_instance_valid(visual):
		visual.dismiss()
	var prop := Breakable.of(self)
	var box: AABB = prop.box() if prop else AABB(global_position, Vector3.ZERO)
	if is_inside_tree():
		var root: Node = _world_root()
		get_parent().remove_child(self)
		NavigationGrid.invalidate_region(root, box)
	queue_free()


## Broken: the look collapses; Breakable frees this body itself. The
## caster stops paying for it.
func _on_broken() -> void:
	if _ending:
		return
	_ending = true
	if is_instance_valid(visual):
		visual.dismiss()
	_end_upkeep()


func _on_caster_died(_unit: Unit) -> void:
	_end_upkeep()
	dismiss()


func _end_upkeep() -> void:
	if is_instance_valid(caster) and upkeep_status and caster.has_status(upkeep_status):
		caster.remove_status(upkeep_status)


## A unit's frost, lightning or water attack landed on it: the wave.
func _on_element_hit(element: Surface.Element, by: Unit) -> void:
	if _ending or not is_inside_tree():
		return
	var wave: Ability
	var label: String
	match element:
		Surface.Element.COLD:
			wave = frost_wave
			label = "The frost wave"
		Surface.Element.LIGHTNING:
			wave = lightning_wave
			label = "The lightning wave"
		Surface.Element.WATER:
			wave = water_wave
			label = "The water pulse"
		_:
			return
	if wave == null:
		return
	var from_dir := Vector3.ZERO
	if is_instance_valid(by):
		from_dir = by.global_position + Vector3.UP - globe_centre()
	if is_instance_valid(visual):
		# The look's wave runs out as far as the ability reaches.
		var reach: float = Hydro.WAVE_R
		if wave.targeting is AreaTargeting:
			reach = (wave.targeting as AreaTargeting).radius
		match element:
			Surface.Element.COLD:
				visual.hit_frost(from_dir, reach)
			Surface.Element.LIGHTNING:
				visual.hit_lightning(from_dir, reach)
			Surface.Element.WATER:
				visual.hit_water(from_dir, reach)
	SystemLog.print("The Hydrosphere answers with a %s!" % label.trim_prefix("The "))
	# From the Breakable: run_at never catches its source, so the wave
	# does not hit the globe itself.
	AbilityRunner.run_at(wave, Breakable.of(self), ground_point(), by, label)
