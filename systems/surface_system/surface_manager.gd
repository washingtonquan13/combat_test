extends Node
## Autoload singleton. Register as "SurfaceManager" under
## Project > Project Settings > AutoLoad, alongside CombatManager/
## AbilityManager/SelectionManager.
##
## Tracks every surface currently in any loaded world — ground surfaces
## (Grease) as cells of the world's SurfaceGrid, clouds (Fog) as cubes of
## its CloudGrid: the world-persistent counterpart to
## StatusManager (which tracks status effects owned by a unit); a surface
## is instead anchored to a position, with no owning unit at all.
##
## EVERY ONE BELONGS TO A WORLD. spawn() files it into the caster's
## WorldContext and parents it under that world, and every reader below
## asks the context of the unit or point it is about — never the focused
## world, which is only the one on screen.
##
## AND TO A SPACE of it (Space). A pit has grids of its own, so what lies in
## one and what lies in a room at the same place never meet. What makes or
## keeps a surface is told which by `parent`, the node its visual hangs from:
## the Pit itself for one in a pit, the world for any other. What crosses a
## mouth (a blast, a breath, a gas) is worked out once per space it reaches.
##
## GROUND SURFACES are BG3's grid. A cast spills over the floor cell by
## cell from where it lands (_spill()), through the navigation grid's
## walkable cells, so it covers exactly the floor a unit could walk to from
## there: walls, ledges and slopes too steep to walk stop it, as they stop
## units (units themselves don't). It overwrites cells of any other
## kind and merges with touching cells of its own kind into one
## SurfacePatch, drawn as one film. Cells age one by one; the cells that
## run out recede from the film.
##
## CLOUDS are the same idea in 3D: a cast fills 1 m cubes out from where
## it lands (_fill(): rays again, so walls, floors and ceilings stop it),
## overwrites cubes of another cloud and tops up its own. Each cast keeps
## its own visual; cubes age one by one and recede from it. Sight lines
## are walked cube by cube (blocks_sight).
##
## BOTH:
##  - Every physics tick (_physics_process), each unit is checked against the cells under
##    its footprint and the cubes its body touches (_holding): getting
##    into one applies its status, the INSTANT it happens, mid-move,
##    and the status's on_contact bites then too (fire burns at once);
##    getting out takes a status_only_inside one (Blinded) back off,
##    unless something else still holding the unit gives it too.
##  - CombatManager.turn_started(unit), and RoundClock.turn_passed(unit)
##    for a unit outside a fight: re-applies status_effects to
##    whoever's still inside at the START of their own turn — entering
##    fires once per stay, so without this Burning would run out under a
##    unit standing in the fire.
##  - Rounds (see _on_round_started_in / _on_quiet_round): one clock per
##    world. While a fight runs there, its rounds age the world's
##    surfaces; with none running, a round is RoundClock's (6 s of real
##    time, BG3's rule), so a surface cast outside combat still runs out.
##    Combat ending does NOT clear them — they finish their time.

## The body whose footing a spill covers (NavigationGrid.spill_cells): it
## floods where a body this wide could stand, and the floor that body
## covers. Unit.radius's default, with no avoidance margin; one cell tall,
## so a table or a low beam doesn't keep a puddle out from under it.
const SPILL_BODY_RADIUS: float = 0.25
const SPILL_BODY_HEIGHT: float = SurfaceGrid.CELL
## How far across the ground a WALL cloud's cubes reach from its line, to
## their centres, unless its Surface says otherwise (wall_half_thickness:
## Wall of Water's thin sheet). Over half a cube's diagonal (0.71), so a
## wall run at an angle to the grid stays face-connected and floods end to
## end; a thin wall needs at least half a cube's face diagonal (0.18).
const WALL_HALF_THICKNESS: float = 0.75
## Where movement_cost_multiplier_at also looks for a WALL's cubes round a
## route's sample point: a body's width either way, at knee height.
const COST_REACH: Array[Vector3] = [Vector3(0, 0.3, 0), Vector3(0.3, 0.3, 0), Vector3(-0.3, 0.3, 0), Vector3(0, 0.3, 0.3), Vector3(0, 0.3, -0.3)]
## How far round the struck spot a single-target attack at the ground
## touches the floor (touch), meters.
const POINT_TOUCH_RADIUS: float = 0.4
## The physics layer of a blocks_movement cloud's barrier: the navigation
## grid bakes a body on any layer, but sight and shots only test layer 1,
## so the barrier stops walkers and nothing else.
const BARRIER_LAYER: int = 1 << 18

## The focused world's clouds — what's on screen. Kept for readers that
## really mean that (the world-scoping suite); everything here goes
## through _clouds_for() with the world it is actually about.
var cloud_grid: CloudGrid:
	get:
		return _clouds_for(WorldManager.context())

## Surfaces cast with no world loaded (the main menu, headless tests).
var _detached_clouds := CloudGrid.new()
var _detached_grid := SurfaceGrid.new()

## A pit's space -> [SurfaceGrid, CloudGrid], from its first surface until
## the pit is gone.
var _in_pits: Dictionary = {}

## Unit -> the surfaces holding it last frame (underfoot or around it).
var _inside: Dictionary = {}

## ignored_props for the frame it was gathered in (_props_frame).
var _props: Dictionary = {}
var _props_frame: int = -1
## The space of each of them.
var _prop_spaces: Dictionary = {}


func _ready() -> void:
	CombatManager.round_started_in.connect(_on_round_started_in)
	CombatManager.turn_started.connect(_on_turn_started)
	RoundClock.round_passed.connect(_on_quiet_round)
	RoundClock.turn_passed.connect(_on_turn_started)


## Called by SpawnSurfaceEffect.apply() — see that file. radius is passed
## in rather than read here (same "targeting owns radius" source of truth
## AreaDamageEffect/AreaApplyStatusEffect already follow). caster decides
## the world; null means the focused one.
##
## A ground surface (DISC) spills into the grid and returns its
## SurfacePatch; a cloud (SPHERE) fills the cloud grid and returns its
## CloudPatch. A disc spreads out from position, or, given front_seconds,
## with a front reaching radius in that long (see DecalSurface.show_cells):
## a spell's wave washing the water out (Water Orb, the Hydrosphere's
## pulse), setting off front_delay seconds from now. A cloud takes none.
func spawn(surface: Surface, position: Vector3, radius: float, caster: Node = null, front_seconds: float = 0.0, front_delay: float = 0.0) -> RefCounted:
	var context: WorldContext = WorldManager.context_for(caster) if caster else WorldManager.context()
	var parent: Node = _parent_for(context, caster, position)
	_play_spawn_fx(surface, parent, position)
	if surface.shape == Surface.Shape.DISC:
		return _spill(surface, position, radius, context, parent, front_seconds, front_delay)
	var squash := Vector3(1.0, 1.0 / surface.height_scale, 1.0)
	var inside := func(point: Vector3) -> bool: return ((point - position) * squash).length() <= radius
	# The cast point sits on the floor; lift it clear of it.
	var seeds: Dictionary[Vector3i, Vector3] = {CloudGrid.key_of(position): position + Vector3.UP * 0.1}
	var patch: CloudPatch = _fill(surface, seeds, inside, position, context, parent)
	_hold(patch, caster)
	return patch


## Raises a WALL cloud (Wall of Fire) along the ground from from to to:
## every cube within the surface's wall_half_thickness of the line, from the ground up
## to the surface's wall_height, flooded out from both ends the way any
## cloud fills — so a wall it meets cuts it off — and standing on stairs
## and slopes, the ground lerped between the two ends. Returns its
## CloudPatch.
func spawn_wall(surface: Surface, from: Vector3, to: Vector3, caster: Node = null) -> CloudPatch:
	var context: WorldContext = WorldManager.context_for(caster) if caster else WorldManager.context()
	var parent: Node = _parent_for(context, caster, from)
	var middle: Vector3 = from.lerp(to, 0.5)
	_play_spawn_fx(surface, parent, middle)
	var seeds: Dictionary[Vector3i, Vector3] = {}
	for end: Vector3 in [from, to]:
		var lifted: Vector3 = end + Vector3.UP * 0.1
		seeds[CloudGrid.key_of(lifted)] = lifted
	var patch: CloudPatch = _fill(surface, seeds, _within_wall.bind(from, to, surface.wall_height, surface.wall_half_thickness),
			middle, context, parent, _wall_point.bind(from, to), false, from, to)
	_hold(patch, caster)
	# A wall with a front (Wall of Water's curl) faces away from its caster.
	if patch and caster is Node3D and is_instance_valid(patch.visual) and patch.visual.has_method("lean_away_from"):
		patch.visual.lean_away_from(caster.global_position)
	if patch and surface.lays_ground_under and surface.leaves_behind and not patch.cells.is_empty():
		# Burns under the wall for as long as it stands, and its own
		# rounds after: the cubes running out only top it up.
		_leave_behind(patch, patch.cells, parent, surface.duration_rounds)
	return patch


## A maintained cloud (Surface.upkeep) a unit cast is theirs to keep up
## (_maintain). A recast that only topped one up hands it to the new
## caster, as a recast status does (StatusManager.apply, REFRESH).
func _hold(patch: CloudPatch, caster: Node) -> void:
	if patch and patch.surface.upkeep and caster is Unit:
		patch.caster = caster


## Every maintained cloud unit keeps up, in every world (see
## MaintainedSpell).
func maintained_by(unit: Unit) -> Array[CloudPatch]:
	var out: Array[CloudPatch] = []
	var grids: Array[CloudGrid] = [_detached_clouds]
	for context in WorldManager.all_contexts():
		grids.append(context.cloud_grid)
	for grids_there: Array in _in_pits.values():
		grids.append(grids_there[1])
	for grid in grids:
		for patch in grid.patches:
			if patch.maintained() and patch.caster == unit and not patch.cells.is_empty():
				out.append(patch)
	return out


## Ends a maintained cloud at once, as its time running out would: its
## cubes go and leave what they leave behind. Its caster stopping paying
## (_maintain) and ending it from a portrait (MaintainedSpell.end) both
## come here.
func end_maintained(patch: CloudPatch) -> void:
	patch.caster = null
	if not patch.cells.is_empty():
		expire_cloud_cells(_clouds_for(patch.context, patch.space), patch, patch.cells.duplicate())
	for grid in _all_clouds(patch.context):
		for other in grid.patches.duplicate():
			if other.part_of == patch and not other.cells.is_empty():
				expire_cloud_cells(grid, other, other.cells.duplicate())


## Lays a ground surface (Fire Breath's burning ground) wherever cone
## (ConeTargeting.shape) washes over the floor: every cell whose floor is
## inside it with no wall between it and the cone's top, the same shadow
## the cone's damage casts. It spreads out from the top, or, given
## front_seconds, with a front reaching the cone's end in that long (see
## DecalSurface.show_cells). Returns its SurfacePatch, or null if the cone
## touches no floor (breathed into the air).
func spawn_cone(surface: Surface, cone: ConeShape, caster: Node = null, front_seconds: float = 0.0) -> SurfacePatch:
	var context: WorldContext = WorldManager.context_for(caster) if caster else WorldManager.context()
	var from_space: int = Space.of(caster)
	var first: SurfacePatch = null
	for parent in _reached_from(context, _parent_in(context, from_space, caster), cone.top, cone.reach()):
		var reached: Dictionary = _cone_cells(_space_of(parent), cone, caster as Unit, parent, context, from_space)
		if reached.is_empty():
			continue
		var apex: Vector3 = cone.top
		if front_seconds <= 0.0:
			apex.y = reached.values().min()
		var patch: SurfacePatch = _land(surface, reached, context, parent, apex, cone.reach(), 0, front_seconds)
		first = first if first else patch
	return first


## An attack of element landing without leaving a surface of its own
## (Lightning Breath, a frost bolt): what's on the ground where it lands
## reacts to it all the same, as if a surface of that element had landed
## there (_react) — cold freezes the water a target stands in, fire lights
## the grease. Where: the target's footprint for a unit, else the
## ability's area — its cone, its blast's floor, its spill — or, for a
## single-target attack aimed at the ground, the spot it struck. Nothing of the
## element is left behind, so a reaction that would only let it TAKE the
## cells does nothing.
## `source` is where it came from when nobody cast it (AbilityRunner: a
## blast, a Hydrosphere's wave): its world is the one touched.
func touch(element: Surface.Element, ability: Ability, attacker: Unit, target, source: Node3D = null) -> void:
	if element == Surface.Element.NONE:
		return
	# A prop struck: the floor under it, as a shot at the ground would.
	if target is Breakable:
		target = target.ground_point()
	var from: Node = attacker if attacker else source
	var context: WorldContext = WorldManager.context_for(from) if from else WorldManager.context()
	var cone := ability.targeting as ConeTargeting if ability else null
	var area := ability.targeting as AreaTargeting if ability else null
	# Where it comes from, and every space it gets to: a cone or a blast
	# through a mouth, a shot from the attacker's to its target's.
	var at: Vector3 = target.global_position if target is Unit else (target if target is Vector3 else Vector3.ZERO)
	var own: int = Space.of(target) if target is Unit else _space_at(at, from)
	var places: Array[Node] = []
	if cone and attacker:
		own = Space.of(attacker)
		var volume: ConeShape = cone.shape(attacker, at)
		places = _reached_from(context, _parent_in(context, own, from), volume.top, volume.reach())
	elif area:
		places = _reached_from(context, _parent_in(context, own, from), at, area.radius)
	else:
		places = [_parent_in(context, own, from)]
		if attacker and Space.of(attacker) != own:
			places.append(_parent_in(context, Space.of(attacker), from))
	# The air first, so a cloud the ground gives off now (steam off water
	# under fire) isn't touched by the same attack.
	for parent in places:
		_touch_clouds(element, ability, attacker, target, context, parent, _space_of(parent), own)
	for parent in places:
		# One thing struck is in one space; only a cone or a blast is in more.
		if target is Unit and Space.of(parent) != Space.of(target):
			continue
		if not cone and not area and Space.of(parent) != own:
			continue
		_touch_ground(element, ability, attacker, target, context, parent, own)


## touch() on the ground of one space, parent's. from_space is where the
## cone or blast starts.
func _touch_ground(element: Surface.Element, ability: Ability, attacker: Unit, target, context: WorldContext, parent: Node, from_space: int) -> void:
	var space: PhysicsDirectSpaceState3D = _space_of(parent)
	var grid: SurfaceGrid = _grid_for(context, Space.of(parent))
	if grid.is_empty():
		return
	var reached: Dictionary = {}
	var position: Vector3
	var radius: float = 0.0
	if target is Unit:
		position = target.global_position
		radius = target.radius
		reached = _body_cells(grid, target)
	elif target is Vector3:
		position = target
		var cone := ability.targeting as ConeTargeting
		var area := ability.targeting as AreaTargeting
		if cone:
			var volume: ConeShape = cone.shape(attacker, target)
			position = volume.top
			radius = volume.reach()
			reached = _cone_cells(space, volume, attacker, parent, context, from_space)
		elif area is AerialAreaTargeting:
			radius = area.radius
			reached = _burst_cells(space, parent, context, position, radius, from_space)
		elif area and Space.of(parent) != from_space:
			return # a spill stays where it is poured
		elif area:
			radius = area.radius
			reached = _spill_cells(parent, context, position, radius)
		else:
			# A single-target attack at the ground (Fire Bolt at a patch
			# of grease): the spot it struck. One cell is enough - a
			# spreading reaction floods the rest.
			radius = POINT_TOUCH_RADIUS
			reached = _footprint_cells(grid, position, radius)
	if reached.is_empty():
		return
	_land_turned(_react(element, null, reached, grid), context, parent, position, radius)


## touch() in the air: every cloud an attack of element reached reacts by
## its SurfaceReaction to that element (Surface.reactions, as on the
## ground) — lightning through steam electrifies it. Only BECOMES does
## anything to a cloud (nothing of the element is left in the air for
## TAKEN to land), and with spreads it runs through every touching cube
## of that cloud, so one cube reached is enough. What a cloud becomes is
## another cloud in its cubes, or nothing (cleared).
func _touch_clouds(element: Surface.Element, ability: Ability, attacker: Unit, target, context: WorldContext, parent: Node, space: PhysicsDirectSpaceState3D, from_space: int) -> void:
	var grid: CloudGrid = _clouds_for(context, Space.of(parent))
	if grid.is_empty():
		return
	var reach: Dictionary = _cloud_reach(grid, ability, attacker, target, Space.of(parent), from_space)
	var exclude: Array[RID] = []
	if space and reach.sight_from != null:
		exclude = _see_past()
	var done: Dictionary = {}  # Vector3i -> true: cubes already reacted
	for cell: CloudCell in reach.cells:
		if done.has(cell.key) or grid.cells.get(cell.key) != cell:
			continue
		var reaction: SurfaceReaction = cell.surface.reaction_to(element)
		if reaction == null or reaction.outcome != SurfaceReaction.Outcome.BECOMES:
			continue
		if space and reach.sight_from != null:
			if not _way_clear(parent, reach.sight_from, from_space, cell.centre(), exclude):
				continue
		var cubes: Array[CloudCell] = [cell]
		# A wall's line, for a section-by-section reaction and to hand on
		# to what it becomes. Read now: the struck patch may be gone after.
		var line_from: Vector3 = cell.patch.line_from if cell.patch else Vector3.ZERO
		var line_to: Vector3 = cell.patch.line_to if cell.patch else Vector3.ZERO
		if reaction.spreads:
			cubes = _cloud_through(grid, cell)
			if reaction.section_length > 0.0 and not line_from.is_equal_approx(line_to):
				cubes = _same_section(cubes, cell, line_from, line_to, reaction.section_length)
		for cube in cubes:
			done[cube.key] = true
		var becomes: Surface = reaction.becomes_surface()
		if becomes and becomes.shape == Surface.Shape.DISC:
			push_warning("SurfaceManager: a cloud can't become a ground surface (%s)" % becomes.surface_name)
			continue
		if becomes == null:
			var by_patch: Dictionary = {}  # CloudPatch -> Array[CloudCell]
			for cube in cubes:
				if not by_patch.has(cube.patch):
					var list: Array[CloudCell] = []
					by_patch[cube.patch] = list
				by_patch[cube.patch].append(cube)
			for patch: CloudPatch in by_patch:
				expire_cloud_cells(grid, patch, by_patch[patch])
			continue
		# The struck cube first: the new cloud thickens in from there.
		var seeds: Dictionary[Vector3i, Vector3] = {cell.key: cell.centre()}
		for cube in cubes:
			seeds[cube.key] = cube.centre()
		_play_spawn_fx(becomes, parent, cell.centre())
		_fill(becomes, seeds, func(point: Vector3) -> bool: return seeds.has(CloudGrid.key_of(point)),
				cell.centre(), context, parent, Callable(), true, line_from, line_to)


## Of cubes, those in the same section of the wall from line_from to
## line_to as struck: sections length metres long along the line from
## line_from (SurfaceReaction.section_length), the last one whatever is
## left. A cube past either end counts in the end section.
func _same_section(cubes: Array[CloudCell], struck: CloudCell, line_from: Vector3, line_to: Vector3, length: float) -> Array[CloudCell]:
	var span := Vector2(line_to.x - line_from.x, line_to.z - line_from.z).length()
	var last: int = maxi(ceili(span / length) - 1, 0)
	var section := func(cube: CloudCell) -> int:
		return clampi(floori(_along(cube.centre(), line_from, line_to) * span / length), 0, last)
	var wanted: int = section.call(struck)
	var kept: Array[CloudCell] = []
	for cube in cubes:
		if section.call(cube) == wanted:
			kept.append(cube)
	return kept


## The cloud cubes an attack reached (_touch_clouds), as {cells:
## Array[CloudCell], sight_from: Vector3 or null}: a cone's cubes or a
## blast's, each only if a ray from sight_from to it is clear (walls
## shadow them, as they do the ground); for a single-target attack the
## cubes along the shot, from the attacker's eye to where it landed — a
## bolt fired through steam reaches it with its target outside — and
## those round the target's body. The shot's own line is clear by
## construction, so it needs no sight test. grid is the clouds of the space
## `here`; `own` is the space of what was struck.
func _cloud_reach(grid: CloudGrid, ability: Ability, attacker: Unit, target, here: int, own: int) -> Dictionary:
	var cells: Array[CloudCell] = []
	var cone := ability.targeting as ConeTargeting if ability else null
	var area := ability.targeting as AreaTargeting if ability else null
	var point: Vector3 = target.global_position if target is Unit else (target if target is Vector3 else Vector3.ZERO)
	var half_cube: float = CloudGrid.CELL * 0.87
	if cone and attacker:
		var volume: ConeShape = cone.shape(attacker, point)
		for cell: CloudCell in grid.cells.values():
			if volume.contains(cell.centre(), half_cube):
				cells.append(cell)
		return {cells = cells, sight_from = volume.top}
	if area:
		# Lifted a little, as _burst_cells sees the floor round a burst.
		var centre: Vector3 = point + Vector3.UP * 0.3
		for cell: CloudCell in grid.cells.values():
			if cell.centre().distance_to(centre) <= area.radius + half_cube:
				cells.append(cell)
		return {cells = cells, sight_from = centre}
	if attacker and (target is Unit or target is Vector3):
		for piece: Array in Space.pieces(LineOfSight.shot_from(attacker), Space.of(attacker), LineOfSight.shot_to(target, attacker), own):
			if piece[2] == here:
				cells.append_array(grid.cells_along(piece[0], piece[1]))
	if here != own:
		return {cells = cells, sight_from = null}
	if target is Unit:
		for part in target.body_shape().segments():
			cells.append_array(grid.cells_touching(part[0], part[1], part[2]))
	elif target is Vector3:
		var struck: CloudCell = grid.cell_at(point)
		if struck:
			cells.append(struck)
	return {cells = cells, sight_from = null}


## Every cube of start's cloud joined to it face to face: the whole
## connected cloud, however many casts filled it.
func _cloud_through(grid: CloudGrid, start: CloudCell) -> Array[CloudCell]:
	var found: Array[CloudCell] = [start]
	var seen: Dictionary = {start.key: true}
	var i: int = 0
	while i < found.size():
		var key: Vector3i = found[i].key
		i += 1
		for step in CloudGrid.NEIGHBOURS:
			var next: Vector3i = key + step
			if seen.has(next):
				continue
			seen[next] = true
			var beside: CloudCell = grid.cells.get(next)
			if beside and beside.surface == start.surface:
				found.append(beside)
	return found


## The cells (SurfaceGrid key -> floor y) on the ground under a footprint
## of radius round feet, as surfaces_under reads them.
func _footprint_cells(grid: SurfaceGrid, feet: Vector3, radius: float) -> Dictionary:
	var reached: Dictionary = {}
	var reach := Vector3(radius, 0.0, radius)
	var low: Vector2i = SurfaceGrid.key_of(feet - reach)
	var high: Vector2i = SurfaceGrid.key_of(feet + reach)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var cell: SurfaceCell = grid.cell_at(Vector2i(x, z), feet.y)
			if cell == null:
				continue
			var near := Vector2(clampf(feet.x, x * SurfaceGrid.CELL, (x + 1) * SurfaceGrid.CELL),
					clampf(feet.z, z * SurfaceGrid.CELL, (z + 1) * SurfaceGrid.CELL))
			if near.distance_to(Vector2(feet.x, feet.z)) <= radius:
				reached[cell.key] = cell.y
	return reached


## The cells (SurfaceGrid key -> floor y) on the ground under unit's
## footprint (UnitBody.ground_touches_rect), at its feet's floor — what
## surfaces_under reads and touch() reacts.
func _body_cells(grid: SurfaceGrid, unit: Unit) -> Dictionary:
	var reached: Dictionary = {}
	var body: UnitBody = unit.body_shape()
	var bounds: Array[Vector2] = body.ground_bounds()
	var feet_y: float = unit.global_position.y
	var low: Vector2i = SurfaceGrid.key_of(Vector3(bounds[0].x, 0.0, bounds[0].y))
	var high: Vector2i = SurfaceGrid.key_of(Vector3(bounds[1].x, 0.0, bounds[1].y))
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var cell: SurfaceCell = grid.cell_at(Vector2i(x, z), feet_y)
			if cell == null:
				continue
			var square := Rect2(x * SurfaceGrid.CELL, z * SurfaceGrid.CELL, SurfaceGrid.CELL, SurfaceGrid.CELL)
			if body.ground_touches_rect(square):
				reached[cell.key] = cell.y
	return reached


## The floor cells (SurfaceGrid key -> floor y) cone washes over, as
## spawn_cone lays them, less the cells caster stands on: its own breath
## starts at its feet but is not laid under them. The floor in each column
## is the highest walkable one under the cone (_floors_in_column). Empty
## with no physics space.
func _cone_cells(space: PhysicsDirectSpaceState3D, cone: ConeShape, caster: Unit = null, parent: Node = null, context: WorldContext = null, from_space: int = Space.WORLD) -> Dictionary:
	var reached: Dictionary = {}
	if not space:
		return reached
	var exclude: Array[RID] = _see_past()
	# From the highest the cone reaches, so a floor under any of it is
	# found from above and a ceiling over it is not mistaken for one.
	var body: UnitBody = caster.body_shape() if is_instance_valid(caster) and Space.of(caster) == Space.of(parent) else null
	var box: AABB = cone.bounds()
	var top: float = box.end.y + 0.1
	var low: Vector2i = SurfaceGrid.key_of(box.position)
	var high: Vector2i = SurfaceGrid.key_of(box.end)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var key := Vector2i(x, z)
			if body and body.ground_touches_rect(Rect2(x * SurfaceGrid.CELL, z * SurfaceGrid.CELL, SurfaceGrid.CELL, SurfaceGrid.CELL)):
				continue
			var floors: Array[float] = _floors_in_column(space, parent, context, key, top, box.position.y - 0.1, exclude)
			if floors.is_empty():
				continue
			var floor_point: Vector3 = SurfaceGrid.centre_of(key, floors[0] + 0.05)
			if not cone.contains(floor_point):
				continue
			if not _way_clear(parent, cone.top, from_space, floor_point, exclude):
				continue
			reached[key] = floors[0]
	return reached


## Lays a ground surface (Explosive Fireball's burning ground) wherever a
## blast sphere of radius round centre reaches the floor: every cell whose
## floor is within radius of centre with no wall between, the same shadow
## the blast's damage casts. A burst on the ground burns a full patch, one
## in the air a smaller one the higher it is, and one higher than radius
## none. It spreads out from centre, or, given front_seconds, with a front
## reaching radius in that long (see DecalSurface.show_cells). Returns its
## SurfacePatch, or null if the blast touches no floor.
func spawn_burst(surface: Surface, centre: Vector3, radius: float, caster: Node = null, front_seconds: float = 0.0) -> SurfacePatch:
	var context: WorldContext = WorldManager.context_for(caster) if caster else WorldManager.context()
	var own: Node = _parent_for(context, caster, centre)
	var first: SurfacePatch = null
	for parent in _reached_from(context, own, centre, radius):
		var reached: Dictionary = _burst_cells(_space_of(parent), parent, context, centre, radius, Space.of(own))
		if reached.is_empty():
			continue
		var patch: SurfacePatch = _land(surface, reached, context, parent, centre, radius, 0, front_seconds)
		first = first if first else patch
	return first


## The floor cells (SurfaceGrid key -> floor y) a blast round centre
## reaches, as spawn_burst lays them. The floor is the nav grid's, as for
## spills and cones (_floors_in_column): where units stand, nothing else.
## Whether the blast reaches it is a ray, its line of effect: a wall
## between leaves the floor behind it dry; props are not there to it
## (ignored_props), so the ground under a barrel burns and a crate casts
## no dry shadow. Empty with no physics space or no nav grid.
func _burst_cells(space: PhysicsDirectSpaceState3D, parent: Node, context: WorldContext, centre: Vector3, radius: float, from_space: int = Space.WORLD) -> Dictionary:
	var reached: Dictionary = {}
	if not space:
		return reached
	var exclude: Array[RID] = _see_past()
	# Lifted a little, so a burst on the ground sees the floor round it
	# rather than grazing it.
	var eye: Vector3 = centre + Vector3.UP * 0.3
	var low: Vector2i = SurfaceGrid.key_of(centre - Vector3(radius, 0.0, radius))
	var high: Vector2i = SurfaceGrid.key_of(centre + Vector3(radius, 0.0, radius))
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var key := Vector2i(x, z)
			var column: Vector3 = SurfaceGrid.centre_of(key, centre.y)
			if Vector2(column.x - centre.x, column.z - centre.z).length() > radius:
				continue
			# The nearest floor the sphere reaches with nothing between:
			# highest first, so a deck over the blast shadows the ground
			# under it (the ray to the lower floor hits the deck).
			for y: float in _floors_in_column(space, parent, context, key, centre.y + radius, centre.y - radius, exclude):
				var floor_point := Vector3(column.x, y + 0.05, column.z)
				if floor_point.distance_to(centre) > radius:
					continue
				if _way_clear(parent, eye, from_space, floor_point, exclude):
					reached[key] = y
					break
	return reached


## Whether the cube centred on point is part of a wall from from to to:
## its centre within half_thickness of the line, across the ground,
## and its height overlapping the ground there up to height.
func _within_wall(point: Vector3, from: Vector3, to: Vector3, height: float, half_thickness: float = WALL_HALF_THICKNESS) -> bool:
	var on_line: Vector3 = from.lerp(to, _along(point, from, to))
	if Vector2(point.x - on_line.x, point.z - on_line.z).length() > half_thickness:
		return false
	var ground: float = on_line.y
	var half: float = CloudGrid.CELL * 0.5
	return point.y + half > ground and point.y - half < ground + height


## Where the fill passes through a wall's cube: its centre, lifted clear
## of the ground line where the cube straddles it — a ground-row centre
## can sit right on the floor, and a ray along the floor hits it.
func _wall_point(key: Vector3i, from: Vector3, to: Vector3) -> Vector3:
	var centre: Vector3 = CloudGrid.centre_of(key)
	centre.y = maxf(centre.y, lerpf(from.y, to.y, _along(centre, from, to)) + 0.1)
	return centre


## How far along from-to, 0 to 1 across the ground, point lies.
func _along(point: Vector3, from: Vector3, to: Vector3) -> float:
	var along := Vector2(to.x - from.x, to.z - from.z)
	if along.length_squared() == 0.0:
		return 0.0
	return clampf((Vector2(point.x, point.z) - Vector2(from.x, from.z)).dot(along) / along.length_squared(), 0.0, 1.0)


## The space `point` is in for `by` (Space.of_point): who asks, or a thing
## in the space meant. The ordinary world for nobody.
func _space_at(point: Vector3, by: Node) -> int:
	var seen_by: Node3D = (by as Breakable).prop() if by is Breakable else by as Node3D
	return Space.of_point(point, seen_by) if seen_by and seen_by.is_inside_tree() else Space.WORLD


## Whether nothing solid is between `from`, in from_space, and `to`, in
## parent's: a straight line, through a mouth if they differ.
func _way_clear(parent: Node, from: Vector3, from_space: int, to: Vector3, exclude: Array[RID]) -> bool:
	var there := parent as Node3D
	var world: World3D = there.get_world_3d() if there else parent.get_viewport().find_world_3d()
	return Space.ray(world, from, from_space, to, Space.of(parent), 1, exclude).is_empty()


## own and what else something reaching radius round centre could get to
## through a mouth, each as the parent of what lies there.
func _reached_from(context: WorldContext, own: Node, centre: Vector3, radius: float) -> Array[Node]:
	var out: Array[Node] = [own]
	var inside := own as Pit
	if inside:
		if centre.y + radius > inside.global_position.y:
			out.append(_parent_in(context, Space.WORLD, inside))
		return out
	for pit in _pits_beside(own):
		var from: Vector3 = centre - pit.global_position
		if from.y > -1.0 and from.y < radius + 1.0 and Vector2(from.x, from.z).length() < radius + Pit.RADIUS * 1.1:
			out.append(pit)
	return out


## The pits in node's World3D.
func _pits_beside(node: Node) -> Array[Pit]:
	var out: Array[Pit] = []
	var there := node as Node3D
	if there and there.is_inside_tree():
		for pit: Pit in get_tree().get_nodes_in_group(Pit.GROUP):
			if pit.get_world_3d() == there.get_world_3d():
				out.append(pit)
	return out


## The pits whose mouths are gaps in the floor of parent's space. (To the nav
## grid a mouth is a block standing on the floor, which has a top.)
func _mouths_in(parent: Node) -> Array[Pit]:
	return ([] as Array[Pit]) if parent is Pit else _pits_beside(parent)


## Whether a floor of the ordinary world's is no floor, but an open mouth.
func _over_a_mouth(mouths: Array[Pit], point: Vector3) -> bool:
	for pit in mouths:
		if point.y > pit.global_position.y - 0.5 and pit.over_mouth(point, Pit.PLUG + SurfaceGrid.CELL):
			return true
	return false


## Where a surface cast at `at` hangs from: the pit that point is in, else
## _parent_in the ordinary world.
func _parent_for(context: WorldContext, caster: Node, at: Vector3) -> Node:
	return _parent_in(context, _space_at(at, caster), caster)


## The pit, for a pit's space. Else the caster's world; failing that,
## wherever the caster stands (a bare test scene has no world and no scene
## root).
func _parent_in(context: WorldContext, space: int, caster: Node) -> Node:
	var pit: Pit = Space.pit(space)
	if pit:
		return pit
	var parent: Node = WorldManager.spawn_parent()
	if context and is_instance_valid(context.world_root):
		parent = context.world_root
	elif parent == null and caster and caster.is_inside_tree():
		parent = caster.get_parent()
	return parent


## Where what comes of a patch (what it leaves behind, its last effects)
## hangs from: beside its visual, or in its space when it has none.
func _parent_of(visual: Node3D, space: int) -> Node:
	if visual != null and is_instance_valid(visual) and visual.is_inside_tree():
		return visual.get_parent()
	var pit: Pit = Space.pit(space)
	return pit if pit else WorldManager.spawn_parent()


func _play_spawn_fx(surface: Surface, parent: Node, position: Vector3) -> void:
	if surface.spawn_vfx:
		surface.spawn_vfx.play(parent, position, position)
	if surface.spawn_sfx:
		surface.spawn_sfx.play(parent, position)


## Where the fill passes through the cube at key: point_of(key), or its
## centre.
func _fill_point(key: Vector3i, point_of: Callable) -> Vector3:
	return point_of.call(key) if point_of.is_valid() else CloudGrid.centre_of(key)


## Fills the cubes inside (a cube centre -> whether the shape holds it)
## that a gas let out at seeds (start cube -> the point it's let out at)
## would reach: flooding out from those cubes, one face at a
## time, each step only where a ray between the two cubes is clear (from
## point_of(key) to point_of(next), their centres by default)
## — so walls, floors and ceilings stop it, and it doesn't leak through
## them. Units don't block it. With no physics (a bare test scene), it
## fills the plain shape. The visual is placed at position.
##
## Lands on the grid: cubes of another cloud are taken (their old visual
## recedes them), cubes of this one topped up to the longer time and left
## with the visual already showing them. Returns this cast's patch — the
## first start cube's, if the cast only topped up.
##
## A solid cloud (blocks_movement: a frozen Wall of Water) is rock to a
## gas: a fill neither floods into its cubes nor takes them, so fog cast
## over ice leaves the ice. A reaction turning those very cubes into
## something else (_touch_clouds: fire melting the ice) passes
## may_take_solid; then the cubes change hands in place: a visual that
## can (hand_over_cubes) drops the taken cubes at once rather than
## receding them, and the new visual is told it is already formed
## (formed), so water turning to ice or charged neither collapses nor
## rises again.
##
## line_from/line_to: a WALL's line, kept on the patch (CloudPatch) and
## given to a visual that asks for it (set_line) before its cubes.
##
## It fills parent's space. A gas that comes to a pit's mouth goes on in the
## space beyond (may_cross) as a patch of its own there, part_of this one; a
## wall ends at the mouth.
func _fill(surface: Surface, seeds: Dictionary[Vector3i, Vector3], inside: Callable, position: Vector3, context: WorldContext, parent: Node, point_of: Callable = Callable(), may_take_solid: bool = false, line_from := Vector3.ZERO, line_to := Vector3.ZERO, may_cross: bool = true) -> CloudPatch:
	var here: int = Space.of(parent)
	var solid_layer: int = Space.solid(here)
	var grid: CloudGrid = _clouds_for(context, here)
	var mouths: Array[Pit] = []
	if parent is Pit:
		mouths.append(parent)
	else:
		mouths = _pits_beside(parent)
	var beyond: Dictionary = {}  # space -> the seeds that got there
	var space: PhysicsDirectSpaceState3D = _space_of(parent)
	var exclude: Array[RID] = _see_past()
	var solid := func(key: Vector3i) -> bool:
		if may_take_solid:
			return false
		var held: CloudCell = grid.cells.get(key)
		return held != null and held.surface != surface and held.surface.blocks_movement

	var start: Vector3i = seeds.keys()[0]
	var reached: Dictionary[Vector3i, bool] = {}
	var frontier: Array[Vector3i] = []
	var buried: Array[Vector3i] = []
	for key: Vector3i in seeds:
		if solid.call(key):
			buried.append(key)
			continue
		reached[key] = true
		frontier.append(key)
	# Let out inside the solid (fog aimed at the ice): it comes out at the
	# solid's surface, every free cube of the shape touching it from the
	# buried seeds' side.
	var dug: Dictionary[Vector3i, bool] = {}
	while not buried.is_empty():
		var key: Vector3i = buried.pop_front()
		dug[key] = true
		for step in CloudGrid.NEIGHBOURS:
			var next: Vector3i = key + step
			if dug.has(next) or reached.has(next) or not inside.call(CloudGrid.centre_of(next)):
				continue
			if solid.call(next):
				dug[next] = true
				buried.append(next)
			else:
				reached[next] = true
				frontier.append(next)
	while not frontier.is_empty():
		var key: Vector3i = frontier.pop_front()
		var from: Vector3 = seeds.get(key, _fill_point(key, point_of))
		for step in CloudGrid.NEIGHBOURS:
			var next: Vector3i = key + step
			if reached.has(next):
				continue
			if not inside.call(CloudGrid.centre_of(next)) or solid.call(next):
				continue
			var to: Vector3 = _fill_point(next, point_of)
			var through: Pit = null
			if step.y != 0:
				for pit in mouths:
					if pit.crossing(from, to) != null:
						through = pit
			if through:
				if not may_cross or may_take_solid or not line_from.is_equal_approx(line_to):
					continue
				var other: int = Space.WORLD if here != Space.WORLD else Space.of(through)
				if not beyond.has(other):
					beyond[other] = {} as Dictionary[Vector3i, Vector3]
				beyond[other][next] = to
				continue
			if space:
				var ray := PhysicsRayQueryParameters3D.create(from, to, solid_layer, exclude)
				if not space.intersect_ray(ray).is_empty():
					continue
			reached[next] = true
			frontier.append(next)

	var patch := CloudPatch.new(surface, context)
	patch.space = here
	patch.line_from = line_from
	patch.line_to = line_to
	var robbed: Array[CloudPatch] = []
	var taken: Dictionary = {}
	var start_patch: CloudPatch = null
	for key: Vector3i in reached:
		var cell: CloudCell = grid.cells.get(key)
		if cell and cell.surface == surface:
			if cell.rounds < 0 or surface.duration_rounds < 0:
				cell.rounds = -1
			else:
				cell.rounds = maxi(cell.rounds, surface.duration_rounds)
			if key == start:
				start_patch = cell.patch
			continue
		if cell:
			cell.patch.cells.erase(cell)
			grid.remove(cell)
			if not robbed.has(cell.patch):
				robbed.append(cell.patch)
				taken[cell.patch] = [] as Array[CloudCell]
			taken[cell.patch].append(cell)
		cell = CloudCell.new(surface, key, surface.duration_rounds)
		cell.patch = patch
		grid.add(cell)
		patch.cells.append(cell)

	for other: CloudPatch in robbed:
		if other.cells.is_empty():
			grid.patches.erase(other)
		if may_take_solid and is_instance_valid(other.visual) and other.visual.has_method("hand_over_cubes"):
			_sync_barrier(other, null)
			other.visual.hand_over_cubes(taken[other])
			# Every cube changed hands: nothing of it is left to show.
			if other.cells.is_empty():
				other.visual.queue_free()
		else:
			_recede(other, taken[other])

	for other: int in beyond:
		var part: CloudPatch = _fill(surface, beyond[other], inside, position, context, _parent_in(context, other, parent), point_of, false, line_from, line_to, false)
		if part and part.caster == null and part.part_of == null:
			part.part_of = start_patch if patch.cells.is_empty() else patch

	if patch.cells.is_empty():
		return start_patch
	grid.patches.append(patch)
	if surface.ambient_scene:
		patch.visual = surface.ambient_scene.instantiate()
		if may_take_solid and "formed" in patch.visual:
			patch.visual.formed = true
		parent.add_child(patch.visual)
		patch.visual.global_position = position
		if patch.visual.has_method("set_line") and not line_from.is_equal_approx(line_to):
			patch.visual.set_line(line_from, line_to)
		if patch.visual.has_method("show_cubes"):
			patch.visual.show_cubes(patch.cells)
	_sync_barrier(patch, parent)
	return patch


## Fills the cells within radius of position that a liquid poured there
## would reach: the floor the nav grid says a body could walk to from
## where it lands, a walker's step at a time, and the floor that body
## covers (NavigationGrid.spill_cells, SPILL_BODY_RADIUS), so walls,
## ledges and slopes too steep to walk stop it where they stop units.
## Units and corpses don't block it. Poured where no one can stand (a
## steep face), it starts on the nearest walkable floor within radius.
##
## Lands on the grid: cells of another surface are overwritten, cells of
## this one topped up to the longer time, and every patch of this
## surface the new cells overlap or touch merges into the biggest.
func _spill(surface: Surface, position: Vector3, radius: float, context: WorldContext, parent: Node, front_seconds: float = 0.0, front_delay: float = 0.0) -> SurfacePatch:
	return _land(surface, _spill_cells(parent, context, position, radius), context, parent, position, radius, 0, front_seconds, front_delay)


## The floor cells (SurfaceGrid key -> floor y) a liquid poured at
## position reaches within radius, as _spill lays them. The nav grid says
## which cells; a ray inside each cell only makes its height exact (the
## grid's floors are whole cells), as UnitMovement places feet.
func _spill_cells(parent: Node, context: WorldContext, position: Vector3, radius: float) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = _space_of(parent)
	var exclude: Array[RID] = _see_past()
	var reached: Dictionary = {}
	if not _has_nav_grid(context):
		return reached
	# Nearest first: where a column is reached at two floors (a ramp up
	# onto a deck over the spill), the nearer one is kept.
	var here: int = Space.of(parent)
	var mouths: Array[Pit] = _mouths_in(parent)
	for point: Vector3 in NavigationGrid.spill_cells(get_tree(), position, radius, SPILL_BODY_RADIUS, SPILL_BODY_HEIGHT, parent):
		var key: Vector2i = SurfaceGrid.key_of(point)
		if not reached.has(key) and not _on_a_prop(_props_over(point, here), point.y) and not _over_a_mouth(mouths, point):
			reached[key] = _exact_floor(space, point, exclude, here)
	_run_under_props(space, reached, position, radius, exclude, here)
	return reached


## Grows reached (as _spill_cells lays it) under the props it runs up to
## (ignored_props): the nav grid has no floor under a barrel or crate, so
## its spill parts round it. A cell under a prop's footprint within radius
## joins where a reached side neighbour's floor is within a step of the
## floor under the prop there, a cell at a time.
func _run_under_props(space: PhysicsDirectSpaceState3D, reached: Dictionary, position: Vector3, radius: float, exclude: Array[RID], here: int) -> void:
	if space == null or reached.is_empty():
		return
	const SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var under: Dictionary = {}  # key -> the prop box over it
	for box: AABB in _props_in(here):
		var grown: AABB = box.grow(SurfaceGrid.CELL)
		var low: Vector2i = SurfaceGrid.key_of(grown.position)
		var high: Vector2i = SurfaceGrid.key_of(grown.end)
		for x in range(low.x, high.x + 1):
			for z in range(low.y, high.y + 1):
				var key := Vector2i(x, z)
				var c: Vector3 = SurfaceGrid.centre_of(key, 0.0)
				if not reached.has(key) and Vector2(c.x - position.x, c.z - position.z).length() <= radius:
					under[key] = box
	var grew := true
	while grew and not under.is_empty():
		grew = false
		for key: Vector2i in under.keys():
			for side: Vector2i in SIDES:
				if not reached.has(key + side):
					continue
				var beside: float = reached[key + side]
				var box: AABB = under[key]
				var y: float = _floor_under_props(space, SurfaceGrid.centre_of(key, 0.0), minf(box.end.y, beside + 0.5), beside - 0.5, exclude, here)
				if not is_nan(y) and absf(y - beside) <= SurfaceGrid.CELL:
					reached[key] = y
					under.erase(key)
					grew = true
					break


## Whether context's world has a nav grid, where ground surfaces lie
## (_spill_cells, _floors_in_column). Every world combat and spells run in
## has one: a surface asked for in a world without (GameArea.
## needs_navigation() false) is a bug, warned of, and lays nothing.
func _has_nav_grid(context: WorldContext) -> bool:
	if context == null or not is_instance_valid(context.world_root):
		return true
	var area := context.world_root as GameArea
	if area == null or area.needs_navigation():
		return true
	push_warning("SurfaceManager: a ground surface in %s, which has no nav grid; nothing laid" % area.name)
	return false


## A nav-grid floor (a walkable cell's bottom, at its centre) made exact:
## the floor a ray finds within that cell, or the cell's bottom if none.
func _exact_floor(space: PhysicsDirectSpaceState3D, point: Vector3, exclude: Array[RID], here: int) -> float:
	if space == null:
		return point.y
	var down := PhysicsRayQueryParameters3D.create(point + Vector3.UP * (SurfaceGrid.CELL + 0.05), point + Vector3.DOWN * (SurfaceGrid.CELL + 0.05), Space.solid(here), exclude)
	var hit: Dictionary = space.intersect_ray(down)
	return point.y if hit.is_empty() else hit.position.y


## The floors in key's column from top down to bottom, highest first: the
## nav grid's walkable floors made exact (_exact_floor), as if no prop
## stood there (ignored_props). The grid bakes props in with the level, so
## over a prop's footprint it has the prop's top for a floor and nothing
## under it; there the top is dropped and the floor under the prop is
## found by a ray that passes through props (_floor_under_props).
func _floors_in_column(space: PhysicsDirectSpaceState3D, parent: Node, context: WorldContext, key: Vector2i, top: float, bottom: float, exclude: Array[RID]) -> Array[float]:
	var floors: Array[float] = []
	var column: Vector3 = SurfaceGrid.centre_of(key, top)
	if not _has_nav_grid(context):
		return floors
	var here: int = Space.of(parent)
	var over: Array[AABB] = _props_over(column, here)
	var mouths: Array[Pit] = _mouths_in(parent)
	for y: float in NavigationGrid.walkable_floors(get_tree(), column, top, bottom, parent):
		if not _on_a_prop(over, y) and not _over_a_mouth(mouths, Vector3(column.x, y, column.z)):
			floors.append(_exact_floor(space, Vector3(column.x, y, column.z), exclude, here))
	if over.is_empty() or space == null:
		return floors
	for box: AABB in over:
		var y: float = _floor_under_props(space, column, minf(top, box.end.y), bottom, exclude, here)
		if is_nan(y) or y > top or y < bottom:
			continue
		var known := false
		for f: float in floors:
			if absf(f - y) < SurfaceGrid.CELL:
				known = true
		if not known:
			floors.append(y)
	floors.sort()
	floors.reverse()
	return floors


## The rigid bodies surfaces see past (units, ignored_props), for their
## rays' exclude lists.
func _see_past() -> Array[RID]:
	var out: Array[RID] = []
	for unit in UnitQuery.all_units(get_tree()):
		out.append(unit.get_rid())
	out.append_array(ignored_props().keys())
	return out


## The props ground surfaces and clouds treat as not there (RID -> the
## world AABB round its shapes): every InteractableProp (interactables,
## movable_props, a Breakable's prop) but those that
## stand in a wall (blocks_surfaces: doors), and MovableProp's tumbling
## bodies. A fire burns, a spill runs and fog drifts under and round a
## barrel, crate, table or bed, and none casts a dry shadow; what is in
## them answers on its own (Breakable, _burn_breakables). The nav grid
## still paths units round them. Gathered once a physics frame.
func ignored_props() -> Dictionary:
	var frame: int = Engine.get_physics_frames()
	if frame == _props_frame:
		return _props
	_props_frame = frame
	_props = {}
	_prop_spaces = {}
	# A prop is in one or more of these (a scene's own groups can stand in
	# for the one InteractableProp tags itself with), so all are read.
	var found: Dictionary = {}
	for group: StringName in [InteractableHighlight.GROUP, &"movable_props"]:
		for node in get_tree().get_nodes_in_group(group):
			found[node] = true
	for node in get_tree().get_nodes_in_group(&"breakables"):
		if node is Breakable:
			found[(node as Breakable).prop()] = true
	for node: Node in found:
		var prop := node as InteractableProp
		if prop and prop.is_inside_tree() and not prop.blocks_surfaces():
			_add_prop(prop)
	for node in get_tree().get_nodes_in_group(MovableProp.MOVING_GROUP):
		if node is CollisionObject3D and node.is_inside_tree():
			_add_prop(node)
	return _props


func _add_prop(body: CollisionObject3D) -> void:
	var box := AABB()
	var any := false
	for child in body.get_children():
		var shape := child as CollisionShape3D
		if shape == null or shape.disabled or shape.shape == null:
			continue
		var local: AABB = shape.shape.get_debug_mesh().get_aabb()
		var world: AABB = shape.global_transform * local
		box = world if not any else box.merge(world)
		any = true
	if any:
		_props[body.get_rid()] = box
		_prop_spaces[body.get_rid()] = Space.of(body)


## The boxes of the ignored props in one space.
func _props_in(space: int) -> Array[AABB]:
	var out: Array[AABB] = []
	var props: Dictionary = ignored_props()
	for rid: RID in props:
		if _prop_spaces[rid] == space:
			out.append(props[rid])
	return out


## The ignored props of a space whose footprint, grown by a cell (the nav grid rounds
## a prop out to whole cells), holds column's XZ.
func _props_over(column: Vector3, here: int) -> Array[AABB]:
	var out: Array[AABB] = []
	for box: AABB in _props_in(here):
		var grown: AABB = box.grow(SurfaceGrid.CELL)
		if column.x >= grown.position.x and column.x <= grown.end.x and column.z >= grown.position.z and column.z <= grown.end.z:
			out.append(box)
	return out


## Whether a nav-grid floor at y is a prop's top (or inside one): the grid
## counts a barrel's lid as floor, but nothing lies on it once the barrel
## is gone, so surfaces don't.
func _on_a_prop(over: Array[AABB], y: float) -> bool:
	for box: AABB in over:
		if y > box.position.y + SurfaceGrid.CELL * 0.5 and y <= box.end.y + SurfaceGrid.CELL:
			return true
	return false


## The first upward face below from in column, down to bottom, through
## props and units (exclude): the floor a prop stands on. NAN if none.
func _floor_under_props(space: PhysicsDirectSpaceState3D, column: Vector3, from: float, bottom: float, exclude: Array[RID], here: int) -> float:
	var ray := PhysicsRayQueryParameters3D.create(Vector3(column.x, from + 0.05, column.z), Vector3(column.x, bottom - 0.05, column.z), Space.solid(here), exclude)
	var hit: Dictionary = space.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < 0.7:
		return NAN
	return hit.position.y


## Lands reached (SurfaceGrid key -> its floor y) on the grid as surface:
## cells of another surface are overwritten, cells of this one topped up
## to the longer time, and every patch of this surface the new cells
## overlap or touch merges into the biggest. position and radius are
## where the visual spreads from and how far. extra_rounds lengthens the
## surface's own duration_rounds; negative makes it permanent.
##
## First, what's already there reacts to the landing surface's element
## (_react): fire spreads through the grease it touches, ice it touches
## turns to water, water it touches won't take it. Returns null if
## nothing of surface landed (fire poured wholly on water).
func _land(surface: Surface, reached: Dictionary, context: WorldContext, parent: Node, position: Vector3, radius: float, extra_rounds: int = 0, front_seconds: float = 0.0, front_delay: float = 0.0) -> SurfacePatch:
	var grid: SurfaceGrid = _grid_for(context, Space.of(parent))
	for key: Vector2i in reached.keys():
		var held: SurfaceCell = grid.cell_at(key, reached[key])
		if held and held.surface.fixed and held.surface != surface:
			reached.erase(key)  # level water: nothing lands on it
	var cast: int = reached.size()
	_land_turned(_react(surface.element, surface, reached, grid), context, parent, position, radius, front_seconds, front_delay)
	if reached.is_empty():
		return null
	if reached.size() > cast:
		# A reaction carried the surface past where it was cast (through
		# the whole grease patch): its film spreads that far.
		for key: Vector2i in reached:
			radius = maxf(radius, SurfaceGrid.centre_of(key, position.y).distance_to(position))
	var rounds: int = surface.duration_rounds
	if rounds >= 0:
		rounds = -1 if extra_rounds < 0 else rounds + extra_rounds
	var fresh: Array[SurfaceCell] = []
	var merging: Array[SurfacePatch] = []
	var robbed: Array[SurfacePatch] = []
	for key: Vector2i in reached:
		var cell: SurfaceCell = grid.cell_at(key, reached[key])
		if cell and cell.surface == surface:
			if cell.rounds < 0 or rounds < 0:
				cell.rounds = -1
			else:
				cell.rounds = maxi(cell.rounds, rounds)
			if not merging.has(cell.patch):
				merging.append(cell.patch)
			continue
		if cell:
			cell.patch.cells.erase(cell)
			grid.remove(cell)
			if not robbed.has(cell.patch):
				robbed.append(cell.patch)
		cell = SurfaceCell.new(surface, key, reached[key], rounds)
		grid.add(cell)
		fresh.append(cell)
	for cell in fresh:
		for step in SurfaceGrid.NEIGHBOURS:
			var beside: SurfaceCell = grid.cell_at(cell.key + step, cell.y)
			if beside and beside.patch and beside.surface == surface and not merging.has(beside.patch):
				merging.append(beside.patch)

	var patch: SurfacePatch = null
	for other in merging:
		if patch == null or other.cells.size() > patch.cells.size():
			patch = other
	if patch == null:
		patch = SurfacePatch.new(surface, context)
		patch.space = Space.of(parent)
		grid.patches.append(patch)
		if surface.ambient_scene:
			patch.visual = surface.ambient_scene.instantiate()
			parent.add_child(patch.visual)
			if not patch.visual.has_method("show_cells"):
				patch.visual.global_position = position
	for other in merging:
		if other == patch:
			continue
		for cell in other.cells:
			cell.patch = patch
		patch.cells.append_array(other.cells)
		grid.patches.erase(other)
		# Its cells are in the merged film from that film's next picture.
		if other.visual and patch.visual and patch.visual.has_signal("drawn"):
			patch.visual.drawn.connect(other.visual.queue_free, CONNECT_ONE_SHOT)
		elif other.visual:
			other.visual.queue_free()
	for cell in fresh:
		cell.patch = patch
	patch.cells.append_array(fresh)
	if patch.visual and patch.visual.has_method("show_cells"):
		patch.visual.show_cells(patch.cells, fresh, position, radius, front_seconds, front_delay)

	for other in robbed:
		if other.cells.is_empty():
			grid.patches.erase(other)
		if not other.visual:
			continue
		if not other.visual.has_method("set_cells"):
			if other.cells.is_empty():
				other.visual.queue_free()
			continue
		# The overwritten cells go once the new film has spread over them.
		var keep: Array[SurfaceCell] = other.cells.duplicate()
		var seconds: float = patch.visual.spread_seconds if patch.visual is DecalSurface else 0.0
		# Bound to the visual, so the call is dropped if it's freed first.
		get_tree().create_timer(seconds).timeout.connect(other.visual.set_cells.bind(keep))
	return patch


## Lays a level's fixed surface (Surface.fixed: its rivers and ponds)
## over cells (SurfaceGrid key -> floor y) in the world owning node. One
## patch, no visual: the level draws its own water. Called by
## FixedSurfaceLayer once the world's context exists.
func lay_fixed(surface: Surface, cells: Dictionary, node: Node) -> SurfacePatch:
	var context: WorldContext = WorldManager.context_for(node)
	if context == null or cells.is_empty():
		return null
	return _land(surface, cells.duplicate(), context, node, Vector3.ZERO, 0.0)


## Lands what a reaction turned the ground into (_react's result: Surface
## -> its reached): a ground surface onto those cells (_land), a cloud
## rising off them (_rise). position, radius, front_seconds and
## front_delay as for _land; a cloud only gathers, so it takes none.
func _land_turned(turned: Dictionary, context: WorldContext, parent: Node, position: Vector3, radius: float, front_seconds: float = 0.0, front_delay: float = 0.0) -> void:
	for result: Surface in turned:
		if result.shape == Surface.Shape.DISC:
			_land(result, turned[result], context, parent, position, radius, 0, front_seconds, front_delay)
		else:
			_rise(result, turned[result], context, parent)


## Raises cloud (steam) off the ground cells in reached (SurfaceGrid key
## -> floor y): the cubes over each cell, from its floor up to the
## cloud's wall_height, filled the way any cloud fills (_fill), so a
## ceiling lower than that stops it. The cloud grid's cubes are the
## surface grid's squares, so each cell is one column. _react has already
## cleared the cells. Returns its CloudPatch.
func _rise(cloud: Surface, reached: Dictionary, context: WorldContext, parent: Node) -> CloudPatch:
	var middle := Vector3.ZERO
	var seeds: Dictionary[Vector3i, Vector3] = {}
	for key: Vector2i in reached:
		var lifted: Vector3 = SurfaceGrid.centre_of(key, reached[key] + 0.1)
		seeds[CloudGrid.key_of(lifted)] = lifted
		middle += SurfaceGrid.centre_of(key, reached[key])
	middle /= reached.size()
	_play_spawn_fx(cloud, parent, middle)
	return _fill(cloud, seeds, _over_ground.bind(reached, cloud.wall_height), middle, context, parent, _ground_point.bind(reached))


## Whether the cube centred on point stands over one of the ground cells
## in reached (key -> floor y), its height overlapping that floor up to
## height.
func _over_ground(point: Vector3, reached: Dictionary, height: float) -> bool:
	var column: Vector2i = SurfaceGrid.key_of(point)
	if not reached.has(column):
		return false
	var ground: float = reached[column]
	var half: float = CloudGrid.CELL * 0.5
	return point.y + half > ground and point.y - half < ground + height


## Where a cloud rising off the ground passes through the cube at key:
## its centre, lifted clear of the floor where the cube straddles it, as
## _wall_point does for a wall.
func _ground_point(key: Vector3i, reached: Dictionary) -> Vector3:
	var centre: Vector3 = CloudGrid.centre_of(key)
	var column := Vector2i(key.x, key.z)
	if reached.has(column):
		centre.y = maxf(centre.y, reached[column] + 0.1)
	return centre


## What the ground already in reached (SurfaceGrid key -> floor y) does
## as something of element reaches it, by its SurfaceReaction to that
## element: landing, the surface landing there (null for an attack that
## only touches the ground, see touch()). Edits reached in place: cells
## that resist or turn into something else come out of it, and cells a
## TAKEN reaction spreads through (the rest of a grease patch) go into
## it. A cell that BECOMES the very surface landing is just taken by it.
## Cells a BECOMES reaction clears, or turns into a cloud rising off
## them, are expired here. Returns what the rest turn into: Surface ->
## its own reached, to be landed in turn (_land_turned).
func _react(element: Surface.Element, landing: Surface, reached: Dictionary, grid: SurfaceGrid) -> Dictionary:
	var turned: Dictionary = {}
	if element == Surface.Element.NONE:
		return turned
	var cleared: Dictionary = {}  # SurfacePatch -> Array[SurfaceCell]
	var frontier: Array[SurfaceCell] = []
	var into: Dictionary = {}  # SurfaceCell spreading -> the reached it spreads into
	for key: Vector2i in reached.keys():
		var cell: SurfaceCell = grid.cell_at(key, reached[key])
		if cell == null or (landing and cell.surface == landing):
			continue
		if cell.surface.fixed:
			reached.erase(key)
			continue
		var reaction: SurfaceReaction = cell.surface.reaction_to(element)
		if reaction == null:
			continue
		var target: Dictionary = reached
		match reaction.outcome:
			SurfaceReaction.Outcome.RESISTS:
				reached.erase(key)
				continue
			SurfaceReaction.Outcome.BECOMES:
				var becomes: Surface = reaction.becomes_surface()
				if landing and becomes == landing:
					# Grease becoming the fire landing on it: just taken.
					if reaction.spreads:
						frontier.append(cell)
						into[cell] = reached
					continue
				reached.erase(key)
				if becomes == null:
					if not cleared.has(cell.patch):
						cleared[cell.patch] = [] as Array[SurfaceCell]
					cleared[cell.patch].append(cell)
					continue
				if not turned.has(becomes):
					turned[becomes] = {}
				target = turned[becomes]
				target[key] = cell.y
		if reaction.spreads:
			frontier.append(cell)
			into[cell] = target
	# Through every touching cell of the same surface, from those reached.
	while not frontier.is_empty():
		var cell: SurfaceCell = frontier.pop_back()
		var target: Dictionary = into[cell]
		for step in SurfaceGrid.NEIGHBOURS:
			var beside: SurfaceCell = grid.cell_at(cell.key + step, cell.y)
			if beside == null or beside.surface != cell.surface or into.has(beside):
				continue
			if reached.has(beside.key) or target.has(beside.key):
				continue
			into[beside] = target
			frontier.append(beside)
			target[beside.key] = beside.y
	# A cloud rising off cells (steam off water) leaves the floor bare.
	for result: Surface in turned:
		if result.shape == Surface.Shape.DISC:
			continue
		for key: Vector2i in turned[result]:
			var cell: SurfaceCell = grid.cell_at(key, turned[result][key])
			if cell == null:
				continue
			if not cleared.has(cell.patch):
				cleared[cell.patch] = [] as Array[SurfaceCell]
			cleared[cell.patch].append(cell)
	for patch: SurfacePatch in cleared:
		expire_cells(grid, patch, cleared[patch])
	return turned


func _space_of(node: Node) -> PhysicsDirectSpaceState3D:
	if node == null or not node.is_inside_tree():
		return null
	if node is Node3D:
		return (node as Node3D).get_world_3d().direct_space_state
	return node.get_viewport().find_world_3d().direct_space_state


## Every physics tick: moves units into and out of surfaces. Reads the cells
## under each unit's footprint and the cubes around its body, so it is
## the grid that decides — the same answer movement cost and turn start
## get.
func _physics_process(_delta: float) -> void:
	for unit in _inside.keys():
		if not is_instance_valid(unit):
			_inside.erase(unit)
	if _inside.is_empty() and _no_surfaces():
		return
	for unit: Unit in UnitQuery.all_units(get_tree()):
		var now: Array[Surface] = _holding(unit) if unit.is_alive() else ([] as Array[Surface])
		var before: Array[Surface] = _inside.get(unit, [] as Array[Surface])
		if now == before:
			continue
		if now.is_empty():
			_inside.erase(unit)
		else:
			_inside[unit] = now
		var had: Array[StatusEffect] = _statuses(before, unit)
		for effect in _statuses(now, unit):
			if not had.has(effect) and unit.inflict_status(effect, null):
				unit.status_contact(effect)
		if unit.is_downed() and unit.is_moving():
			unit.stop_moving()
		for surface in before:
			if not now.has(surface):
				_release(unit, surface, now)


func _no_surfaces() -> bool:
	if not _detached_grid.is_empty() or not _detached_clouds.is_empty():
		return false
	for context in WorldManager.all_contexts():
		if not context.surface_grid.is_empty() or not context.cloud_grid.is_empty():
			return false
	for there: Array in _in_pits.values():
		if not there[0].is_empty() or not there[1].is_empty():
			return false
	return true


## Every surface holding unit: on the floor under it or in the air around
## it.
func _holding(unit: Unit) -> Array[Surface]:
	var found: Array[Surface] = surfaces_under(unit)
	for surface in _clouds_holding(unit):
		if not found.has(surface):
			found.append(surface)
	return found


## The clouds around any part of unit's body (UnitBody: its column feet
## to top, and any hit capsule) — a cloud hanging at head height covers a
## unit whose feet are below it, and one a dragon's tail lies in covers
## the dragon. One in a pit with its head out of the mouth is held by the
## clouds above it too.
func _clouds_holding(unit: Unit) -> Array[Surface]:
	var found: Array[Surface] = []
	var context: WorldContext = WorldManager.context_for(unit)
	var pit: Pit = Space.pit(Space.of(unit))
	var grids: Array[CloudGrid] = [_clouds_for(context, Space.of(unit))]
	if pit:
		grids.append(_clouds_for(context))
	for i in grids.size():
		if grids[i].is_empty():
			continue
		for part in unit.body_shape().segments():
			for cell in grids[i].cells_touching(part[0], part[1], part[2]):
				if i == 1 and cell.centre().y < pit.global_position.y:
					continue
				if not found.has(cell.surface):
					found.append(cell.surface)
	return found


## The ground surfaces under any part of unit's footprint (UnitBody: its
## column's disc and its hit capsules' shadow), in its world.
func surfaces_under(unit: Unit) -> Array[Surface]:
	var found: Array[Surface] = []
	var grid: SurfaceGrid = _grid_for(WorldManager.context_for(unit), Space.of(unit))
	if grid.is_empty():
		return found
	for key: Vector2i in _body_cells(grid, unit):
		var cell: SurfaceCell = grid.cell_at(key, unit.global_position.y)
		if cell and not found.has(cell.surface):
			found.append(cell.surface)
	return found


## The ground surface on the floor at point in context, or null. seen_by, here
## and in the questions below, is who asks (Space.of_point): without one, a
## point is in the ordinary world, never in a pit.
func surface_at(point: Vector3, context: WorldContext, seen_by: Node = null) -> Surface:
	var cell: SurfaceCell = _grid_for(context, _space_at(point, seen_by)).cell_under(point)
	return cell.surface if cell else null


## The film (a DecalSurface with a distance field) of the ground patch
## at point in context, or null: what GroundOutline clips VFX to. Looks
## half a meter round point too, for a target on a cell nothing covers
## (a pillar's foot), and down any pit there.
func film_at(point: Vector3, context: WorldContext) -> Node:
	var film: Node = _film_in(_grid_for(context), point)
	for space: int in _in_pits:
		if film == null and Space.pit(space) and Space.pit(space).holds(point):
			film = _film_in(_grid_for(context, space), point)
	return film


func _film_in(grid: SurfaceGrid, point: Vector3) -> Node:
	for offset: Vector3 in [Vector3.ZERO, Vector3(0.5, 0, 0), Vector3(-0.5, 0, 0), Vector3(0, 0, 0.5), Vector3(0, 0, -0.5)]:
		var cell: SurfaceCell = grid.cell_under(point + offset)
		if cell and cell.patch and is_instance_valid(cell.patch.visual) and cell.patch.visual.has_method("outline"):
			return cell.patch.visual
	return null


## Whether point in context is on element: a ground patch of it, or for
## SHADOW, shade (Shadows). The question a step between surfaces asks.
## `ignore` casts no shadow for the question (the unit stepping), and is who
## asks.
func element_at(element: Surface.Element, point: Vector3, context: WorldContext, ignore: Unit = null) -> bool:
	if element == Surface.Element.SHADOW:
		return Shadows.is_shadowed(point, context, ignore)
	var surface: Surface = surface_at(point, context, ignore)
	return surface != null and surface.element == element


## Whether unit stands on element, as element_at. Shade is read at the feet.
func stands_on_element(unit: Unit, element: Surface.Element) -> bool:
	if element == Surface.Element.SHADOW:
		return Shadows.is_shadowed(unit.global_position, WorldManager.context_for(unit), unit)
	for surface in surfaces_under(unit):
		if surface.element == element:
			return true
	return false


## Takes surface's inside-only statuses off unit, each unless one of the
## surfaces still holding them (`still`) gives the same status.
func _release(unit: Unit, surface: Surface, still: Array[Surface]) -> void:
	if not surface.status_only_inside:
		return
	for effect in surface.status_effects:
		var held: bool = false
		for other in still:
			if other.status_effects.has(effect):
				held = true
				break
		if not held:
			unit.remove_status(effect)


## Whether a sight line from `from` to `to` passes through a cube of a
## sight-blocking cloud in viewer's world. Starting or ending inside
## counts: that is BG3's "blocks ranged attacks in, out and across". Read
## by LineOfSight after its wall raycast.
func blocks_sight(viewer: Node, from: Vector3, to: Vector3) -> bool:
	for cell in _cubes_along(viewer, from, to):
		if cell.surface.blocks_sight and not _sees_through(viewer, cell.surface):
			return true
	return false


## The to-hit modifier for a ranged shot from from to to: the worst (most
## negative) ranged_penalty of any cloud cube on the line in viewer's
## world, once however many cubes it crosses. 0 if none. weapon: the shot
## is a ranged weapon's (a gear row of Kind RANGED), not a spell; a
## surface with ranged_penalty_weapons_only counts only against those.
func ranged_penalty_between(viewer: Node, from: Vector3, to: Vector3, weapon: bool = true) -> int:
	var worst: int = 0
	for cell in _cubes_along(viewer, from, to):
		if cell.surface.ranged_penalty_weapons_only and not weapon:
			continue
		worst = mini(worst, cell.surface.ranged_penalty)
	return worst


## The cloud cubes on viewer's line from from to to, in each space it runs
## through.
func _cubes_along(viewer: Node, from: Vector3, to: Vector3) -> Array[CloudCell]:
	var context: WorldContext = WorldManager.context_for(viewer)
	if _in_pits.is_empty() and _clouds_for(context).is_empty():
		return []
	var found: Array[CloudCell] = []
	for piece: Array in Space.pieces(from, Space.of(viewer), to, _space_at(to, viewer)):
		found.append_array(_clouds_for(context, piece[2]).cells_along(piece[0], piece[1]))
	return found


## The cloud in the cube at point in context, or null.
func cloud_at(point: Vector3, context: WorldContext, seen_by: Node = null) -> Surface:
	var cell: CloudCell = _clouds_for(context, _space_at(point, seen_by)).cell_at(point)
	return cell.surface if cell else null


## Dark Vision ignores a darkness surface: no wall, no Blinded.
func _sees_through(viewer: Node, surface: Surface) -> bool:
	return surface.dark_vision_sees_through and viewer is Unit and viewer.dark_vision


## Whether surface gives mover nothing it can take (a spider on a web), so
## it doesn't hold it back either.
func _treads_freely(mover: Node, surface: Surface) -> bool:
	if not mover is Unit or surface.status_effects.is_empty():
		return false
	for effect in surface.status_effects:
		if effect == null or not mover.ignores_status(effect):
			return false
	return true


## The terrain-cost sampler for a route planned by mover — RoutePlanner.
## plan's cost_sampler, reading only the surfaces in mover's own world, each
## point's in its own space (down a pit it climbs into, or not).
func cost_sampler(mover: Node) -> Callable:
	return movement_cost_multiplier_at.bind(WorldManager.context_for(mover), mover)


## point is a bare sample point along a simulated path, not a unit. The
## higher multiplier of the cell under it and the cube around it wins.
## 1.0 (no effect) if nothing covers it. Call through cost_sampler(),
## which supplies the context.
func movement_cost_multiplier_at(point: Vector3, context: WorldContext, seen_by: Node = null) -> float:
	var multiplier: float = 1.0
	var space: int = _space_at(point, seen_by)
	var cell: SurfaceCell = _grid_for(context, space).cell_under(point)
	if cell and not _treads_freely(seen_by, cell.surface):
		multiplier = cell.surface.movement_cost_multiplier
	var clouds: CloudGrid = _clouds_for(context, space)
	var cube: CloudCell = clouds.cell_at(point)
	if cube:
		multiplier = maxf(multiplier, cube.surface.movement_cost_multiplier)
	# A thin wall (Wall of Water's sheet) can sit between two of a route's
	# samples (RoutePlanner: every 0.5 m): look a body's width round the
	# point, at knee height, so walking through it always costs.
	if not clouds.is_empty():
		for offset: Vector3 in COST_REACH:
			cube = clouds.cell_at(point + offset)
			if cube and cube.surface.shape == Surface.Shape.WALL:
				multiplier = maxf(multiplier, cube.surface.movement_cost_multiplier)
	return multiplier


## A round of a fight ages the surfaces of the fight's own world — but
## only from that world's clock, its oldest running fight, so two fights
## side by side don't burn a Grease patch twice as fast.
func _on_round_started_in(encounter: Encounter, _round_number: int) -> void:
	var context: WorldContext = _context_of(encounter)
	var fights: Array[Encounter] = context.encounters if context else CombatManager.encounters
	for fight in fights:
		if is_instance_valid(fight) and fight.is_running:
			if fight == encounter:
				_age_world(context)
			return


## A world with no fight running ages on RoundClock's rounds instead; each
## world has its own (null is the no-world grids).
func _on_quiet_round(context: WorldContext) -> void:
	if context:
		if not _fighting(context.encounters):
			_age_world(context)
	elif not _fighting(CombatManager.encounters):
		_age_world(null)


## One round off a world's surfaces, and off those in its pits.
func _age_world(context: WorldContext) -> void:
	_age(_clouds_for(context), _grid_for(context))
	for space: int in _in_pits.keys():
		if Space.pit(space) and WorldManager.context_for(Space.pit(space)) == context:
			_age(_clouds_for(context, space), _grid_for(context, space))


## One round off one space's. The ground goes first: ground a cloud
## leaves behind as it runs out (leaves_behind) then lands after this
## round's aging, and keeps its whole duration.
func _age(clouds: CloudGrid, ground: SurfaceGrid) -> void:
	_burn_breakables(ground)
	_age_grid(ground)
	_age_clouds(clouds)


## Each round, what a ground surface does to the props standing in it: the
## damage-over-time of its statuses (a fire's Burning), rolled once per
## prop and taken through its DR and vulnerabilities - a crate in a fire
## burns down as BG3's does. A prop has no statuses, so only the damage
## carries over; the round it is caught in is its first.
func _burn_breakables(ground: SurfaceGrid) -> void:
	if ground.is_empty():
		return
	# Who stands in what is read before anything burns: a barrel going off
	# here lays fresh fire, which must not catch the rest this same round
	# (what it catches goes off on Breakable's fuse).
	var standing: Array = []
	for node in get_tree().get_nodes_in_group(&"breakables"):
		var prop := node as Breakable
		if prop == null or not prop.is_alive():
			continue
		if _grid_for(WorldManager.context_for(prop), Space.of(prop.prop())) != ground:
			continue
		var cell: SurfaceCell = ground.cell_under(prop.ground_point())
		if cell != null and cell.surface != null:
			standing.append([prop, cell.surface])
	for pair in standing:
		var prop: Breakable = pair[0]
		var surface: Surface = pair[1]
		if not is_instance_valid(prop) or not prop.is_alive():
			continue
		# Burning ground: an oil barrel in it goes off (Breakable.ignite).
		var fire: bool = surface.element == Surface.Element.FIRE
		if fire:
			prop.heat()
		for status in surface.status_effects:
			for behavior in status.behaviors:
				if behavior is DamageOverTimeBehavior and prop.is_alive():
					var dot := behavior as DamageOverTimeBehavior
					prop.injure(dot.roll_damage(), dot.wound_type, dot.armor_divisor, dot.ignores_damage_reduction)
		if fire:
			prop.ignite()


## Every cube runs out on its own clock, like ground cells; a maintained
## cloud's don't (_maintain).
func _age_clouds(grid: CloudGrid) -> void:
	for patch in grid.patches.duplicate():
		if patch.maintained():
			if patch.part_of == null: # one is paid for as a whole
				_maintain(patch)
			continue
		var ran_out: Array[CloudCell] = []
		for cell in patch.cells:
			if cell.rounds < 0:
				continue  # permanent
			cell.rounds -= 1
			if cell.rounds <= 0:
				ran_out.append(cell)
		if not ran_out.is_empty():
			expire_cloud_cells(grid, patch, ran_out)


## A round of a maintained cloud: its caster pays for it as for a
## maintained status (FpDrainBehavior.keep_up, on the same clock: a round
## is one of their 6 s turns), or it ends. A wall laying ground under
## itself (Surface.lays_ground_under) lays it again before that runs
## out, so it burns under the wall for as long as the wall stands.
func _maintain(patch: CloudPatch) -> void:
	var caster: Unit = patch.caster if is_instance_valid(patch.caster) else null
	if not patch.surface.upkeep.keep_up(caster, patch.tally):
		SystemLog.print("%s fades." % patch.surface.surface_name)
		end_maintained(patch)
		return
	var surface: Surface = patch.surface
	if not surface.lays_ground_under or not surface.leaves_behind or patch.cells.is_empty():
		return
	var held: int = int(patch.tally.get(FpDrainBehavior.COUNT, 0))
	if held % maxi(surface.duration_rounds, 1) == 0:
		_leave_behind(patch, patch.cells, _parent_of(patch.visual, patch.space), surface.duration_rounds)


## Takes cubes off the grid and out of patch's visual. Whoever was inside
## them is let go on the next frame's check.
func expire_cloud_cells(grid: CloudGrid, patch: CloudPatch, cells: Array[CloudCell]) -> void:
	var at: Vector3 = patch.centroid(cells)
	for cell in cells:
		grid.remove(cell)
		patch.cells.erase(cell)
	if patch.cells.is_empty():
		grid.patches.erase(patch)
	var parent: Node = _parent_of(patch.visual, patch.space)
	if patch.surface.expire_vfx:
		patch.surface.expire_vfx.play(parent, at, at)
	if patch.surface.expire_sfx:
		patch.surface.expire_sfx.play(parent, at)
	_recede(patch, cells)
	if patch.surface.leaves_behind:
		_leave_behind(patch, cells, parent)


## Lands patch's leaves_behind ground surface (Wall of Fire's burning
## ground) on the floor under those of cells that touch it. A cube touches
## the floor when the floor passes through it — the ground row of a wall,
## not the cubes stacked above it, nor a cube hanging in the air.
## Lands as one spill, so the film spreads from under the whole run-out
## stretch at once. The floor is a walkable one (_floors_in_column). With
## no physics (a bare test scene), the lowest run-out cubes' bottoms are
## the floor. extra_rounds as for _land.
func _leave_behind(patch: CloudPatch, cells: Array[CloudCell], parent: Node, extra_rounds: int = 0) -> void:
	var space: PhysicsDirectSpaceState3D = _space_of(parent)
	var exclude: Array[RID] = _see_past()
	var lowest: int = cells[0].key.y
	for cell in cells:
		lowest = mini(lowest, cell.key.y)
	var half: float = CloudGrid.CELL * 0.5
	var across: int = roundi(CloudGrid.CELL / SurfaceGrid.CELL)
	var reached: Dictionary = {}
	for cell in cells:
		if not space and cell.key.y != lowest:
			continue
		var bottom: float = cell.key.y * CloudGrid.CELL
		# The SurfaceGrid cells under the cube's footprint.
		var corner: Vector2i = SurfaceGrid.key_of(cell.centre() - Vector3(half, 0.0, half) + Vector3(0.01, 0.0, 0.01))
		for dx in across:
			for dz in across:
				var key: Vector2i = corner + Vector2i(dx, dz)
				var floor_y: float = bottom
				if space:
					# A cell either side, as the grid's floors are whole cells;
					# the exact floor must lie in the cube.
					floor_y = NAN
					for y: float in _floors_in_column(space, parent, patch.context, key, bottom + CloudGrid.CELL + SurfaceGrid.CELL, bottom - 0.05 - SurfaceGrid.CELL, exclude):
						if y >= bottom - 0.05 and y < bottom + CloudGrid.CELL:
							floor_y = y
							break
					if is_nan(floor_y):
						continue
				reached[key] = floor_y
	if reached.is_empty():
		return
	var middle := Vector3.ZERO
	for key: Vector2i in reached:
		middle += SurfaceGrid.centre_of(key, reached[key])
	middle /= reached.size()
	var radius: float = 0.0
	for key: Vector2i in reached:
		radius = maxf(radius, SurfaceGrid.centre_of(key, middle.y).distance_to(middle))
	_land(patch.surface.leaves_behind, reached, patch.context, parent, middle, radius + SurfaceGrid.CELL, extra_rounds)


## Runs every cloud in context out at once.
func expire_all_clouds(context: WorldContext) -> void:
	for grid in _all_clouds(context):
		_expire_clouds(grid)


func _expire_clouds(grid: CloudGrid) -> void:
	for patch in grid.patches.duplicate():
		expire_cloud_cells(grid, patch, patch.cells.duplicate())


## context's clouds, and those of its pits.
func _all_clouds(context: WorldContext) -> Array[CloudGrid]:
	var out: Array[CloudGrid] = [_clouds_for(context)]
	for space: int in _in_pits:
		if Space.pit(space) and WorldManager.context_for(Space.pit(space)) == context:
			out.append(_clouds_for(context, space))
	return out


## A pit has opened: what lay on the ground where its mouth is goes, but for
## the level's own water. The room below, at the same place, keeps its own.
func pit_opened(pit: Pit) -> void:
	var grid: SurfaceGrid = _grid_for(WorldManager.context_for(pit))
	var gone: Dictionary = {}  # SurfacePatch -> Array[SurfaceCell]
	var reach := Vector3(1.0, 0.0, 1.0) * (Pit.RADIUS * 1.1 + SurfaceGrid.CELL)
	var low: Vector2i = SurfaceGrid.key_of(pit.global_position - reach)
	var high: Vector2i = SurfaceGrid.key_of(pit.global_position + reach)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var cell: SurfaceCell = grid.cell_at(Vector2i(x, z), pit.global_position.y)
			if cell == null or cell.surface.fixed:
				continue
			for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
				if pit.over_mouth(Vector3((x + corner.x) * SurfaceGrid.CELL, cell.y, (z + corner.y) * SurfaceGrid.CELL), SurfaceGrid.SAME_FLOOR):
					if not gone.has(cell.patch):
						gone[cell.patch] = [] as Array[SurfaceCell]
					gone[cell.patch].append(cell)
					break
	for patch: SurfacePatch in gone:
		expire_cells(grid, patch, gone[patch])


## A pit is closing: its surfaces go, the clouds first, for the ground they
## leave behind to go with the rest.
func pit_closing(pit: Pit) -> void:
	var there: Array = _in_pits.get(Space.of(pit), [])
	if there.is_empty():
		return
	_expire_clouds(there[1])
	_expire_ground(there[0])


## patch's visual lets go of cells it no longer holds: all of them thins
## the whole cloud away, some recedes just those.
func _recede(patch: CloudPatch, cells: Array[CloudCell]) -> void:
	_sync_barrier(patch, null)
	if patch.visual == null or not is_instance_valid(patch.visual):
		return
	if patch.cells.is_empty() and patch.visual.has_method("dissipate"):
		patch.visual.dissipate()
	elif patch.visual.has_method("recede_cubes"):
		patch.visual.recede_cubes(cells)
	elif patch.cells.is_empty():
		patch.visual.queue_free()


## Rebuilds patch's barrier over the cubes it holds now (a blocks_movement
## cloud only): one box per column of cubes, floor to top, and has the
## navigation grid re-bake where the old one stood and the new one stands.
## The old body leaves the tree before the grid looks, so it never keeps a
## pointer to a freed shape. parent is where a first barrier goes. Anyone
## standing where it now stands is put out of it (_put_out).
func _sync_barrier(patch: CloudPatch, parent: Node) -> void:
	if not patch.surface.blocks_movement:
		return
	var region := AABB()
	var changed: bool = false
	var old: StaticBody3D = patch.barrier if is_instance_valid(patch.barrier) else null
	patch.barrier = null
	if old:
		region = _barrier_box(old)
		changed = true
		var held: Breakable = Breakable.of(old)
		if held:
			patch.barrier_hp_left = held.hp
		parent = old.get_parent()
		parent.remove_child(old)
		old.queue_free()
	if not patch.cells.is_empty() and parent:
		var columns: Dictionary[Vector2i, Vector2i] = {}  # column -> lowest, highest key.y
		for cell in patch.cells:
			var column := Vector2i(cell.key.x, cell.key.z)
			var span: Vector2i = columns.get(column, Vector2i(cell.key.y, cell.key.y))
			columns[column] = Vector2i(mini(span.x, cell.key.y), maxi(span.y, cell.key.y))
		var breakable: bool = patch.surface.barrier_hp > 0
		var body: StaticBody3D = _breakable_barrier(patch) if breakable else StaticBody3D.new()
		body.name = "Barrier"
		body.collision_layer = BARRIER_LAYER
		body.collision_mask = 0
		# Its middle, so a Breakable's box (from its own position) is the
		# barrier's.
		var origin: Vector3 = patch.centroid(patch.cells)
		for column: Vector2i in columns:
			var span: Vector2i = columns[column]
			var low := Vector3(column.x, span.x, column.y) * CloudGrid.CELL
			var high := Vector3(column.x + 1, span.y + 1, column.y + 1) * CloudGrid.CELL
			var box := BoxShape3D.new()
			box.size = high - low
			var shape := CollisionShape3D.new()
			shape.shape = box
			shape.position = (low + high) * 0.5 - origin
			body.add_child(shape)
		if breakable:
			# Something to click and shoot (layer 1), as any prop is.
			body.collision_layer |= Space.solid(patch.space)
		if patch.space != Space.WORLD:
			body.set_meta(Space.KEY, patch.space)
		parent.add_child(body)
		body.global_transform = Transform3D(Basis.IDENTITY, origin)
		patch.barrier = body
		var box: AABB = _barrier_box(body)
		region = region.merge(box) if changed else box
		changed = true
	if changed:
		var root: Node = Space.pit(patch.space) if Space.pit(patch.space) else patch.context.world_root if patch.context and patch.context.world_root else parent
		NavigationGrid.invalidate_region(root, region)
	if patch.barrier:
		_put_out(patch)


## A barrier that can be broken (Surface.barrier_hp): an InteractableProp
## anyone can attack and sight passes, with a Breakable of the surface's
## HP, carrying what the last one had left (the body is rebuilt with every
## change to its cubes). Broken, the patch's cubes all go
## (_on_barrier_broken).
func _breakable_barrier(patch: CloudPatch) -> StaticBody3D:
	var body := InteractableProp.new()
	body.see_through = true
	# Untyped: a typed Breakable here cannot resolve injury_preset while
	# the autoloads are still compiling (a cyclic load).
	var prop = Breakable.new()
	prop.name = "Breakable"
	prop.display_name = patch.surface.barrier_name if patch.surface.barrier_name != "" else patch.surface.surface_name
	prop.max_hp = patch.surface.barrier_hp
	prop.dr = 0
	if patch.surface.barrier_injury:
		prop.injury_preset = patch.surface.barrier_injury
	prop.debris_color = patch.surface.barrier_debris_color
	if patch.barrier_hp_left > 0:
		prop.hp = patch.barrier_hp_left
	body.add_child(prop)
	prop.broken.connect(_on_barrier_broken.bind(patch))
	return body


## patch's barrier broke: Breakable takes the body away and re-bakes the
## navigation grid where it stood, and every cube of the patch goes with it
## (what it leaves behind lands as when they run out). Nothing flows back
## into the gap: a breach in a frozen Wall of Water stays open.
func _on_barrier_broken(patch: CloudPatch) -> void:
	patch.barrier = null
	patch.barrier_hp_left = 0
	if patch.cells.is_empty():
		return
	expire_cloud_cells(_clouds_for(patch.context, patch.space), patch, patch.cells.duplicate())


## Moves every walker whose footprint is in patch's barrier (a wave freezing
## round someone standing in it) to the nearest spot it can stand, which the
## navigation grid, re-baked round the barrier, knows. A flier hovers over
## or beside it and is left alone; one with nowhere to go stays put.
func _put_out(patch: CloudPatch) -> void:
	var body: StaticBody3D = patch.barrier
	for unit in UnitQuery.all_units(get_tree()):
		if unit.is_flying() or Space.of(unit) != patch.space or (patch.context and not patch.context.contains(unit)):
			continue
		var feet: Vector3 = unit.global_position
		var caught: bool = false
		for shape in body.get_children():
			if not shape is CollisionShape3D:
				continue
			var half: Vector3 = (shape.shape as BoxShape3D).size * 0.5
			var centre: Vector3 = body.global_transform * shape.position
			var off: Vector3 = (feet - centre).abs()
			if off.x < half.x + unit.radius and off.z < half.z + unit.radius and feet.y > centre.y - half.y - 0.5 and feet.y < centre.y + half.y:
				caught = true
				break
		if not caught:
			continue
		var clearance: float = unit.radius + unit.avoidance_margin
		var snap: Dictionary = NavigationGrid.nearest_valid_point(get_tree(), feet, clearance, false, unit)
		if snap.found:
			unit.global_position = snap.point


func _barrier_box(body: StaticBody3D) -> AABB:
	var box := AABB()
	for shape in body.get_children():
		if not shape is CollisionShape3D:
			continue
		var size: Vector3 = (shape.shape as BoxShape3D).size
		var one := AABB(body.global_transform * shape.position - size * 0.5, size)
		box = one if box.size == Vector3.ZERO else box.merge(one)
	return box


## Every cell runs out on its own clock; a patch loses the cells that ran
## out, which recede from its film, and goes when it has none left. What
## a surface leaves behind (leaves_behind) lands on its run-out cells
## after the whole grid has aged, so it keeps its whole duration and no
## patch it merges into is aged twice.
func _age_grid(grid: SurfaceGrid) -> void:
	var settling: Array[Array] = []  # [SurfacePatch, its run-out cells]
	for patch in grid.patches.duplicate():
		var ran_out: Array[SurfaceCell] = []
		for cell in patch.cells:
			if cell.rounds < 0:
				continue  # permanent
			cell.rounds -= 1
			if cell.rounds <= 0:
				ran_out.append(cell)
		if not ran_out.is_empty():
			expire_cells(grid, patch, ran_out)
			if patch.surface.leaves_behind:
				settling.append([patch, ran_out])
	for each: Array in settling:
		_settle(each[0], each[1])


## Lands patch's leaves_behind on the floor where its cells ran out:
## electrified water settling back into plain water.
func _settle(patch: SurfacePatch, cells: Array[SurfaceCell]) -> void:
	var reached: Dictionary = {}
	for cell in cells:
		reached[cell.key] = cell.y
	var middle: Vector3 = patch.centroid(cells)
	var radius: float = 0.0
	for cell in cells:
		radius = maxf(radius, cell.centre().distance_to(middle))
	_land(patch.surface.leaves_behind, reached, patch.context, _parent_in(patch.context, patch.space, null), middle, radius + SurfaceGrid.CELL)


## Takes cells off the grid and out of patch's film. Whoever stood on
## them steps off on the next frame's check.
func expire_cells(grid: SurfaceGrid, patch: SurfacePatch, cells: Array[SurfaceCell]) -> void:
	var at: Vector3 = patch.centroid(cells)
	for cell in cells:
		grid.remove(cell)
		patch.cells.erase(cell)
	if patch.cells.is_empty():
		grid.patches.erase(patch)
	var alive: bool = patch.visual != null and is_instance_valid(patch.visual)
	var parent: Node = _parent_of(patch.visual, patch.space)
	if patch.surface.expire_vfx:
		patch.surface.expire_vfx.play(parent, at, at)
	if patch.surface.expire_sfx:
		patch.surface.expire_sfx.play(parent, at)
	if not alive:
		return
	if patch.cells.is_empty() and patch.visual.has_method("dissipate"):
		patch.visual.dissipate()
	elif patch.visual.has_method("recede_cells"):
		patch.visual.recede_cells(cells)
	elif patch.cells.is_empty():
		patch.visual.queue_free()


## Runs every ground patch in context out at once, bar the level's own
## fixed water.
func expire_all_ground(context: WorldContext) -> void:
	_expire_ground(_grid_for(context))
	for space: int in _in_pits:
		if Space.pit(space) and WorldManager.context_for(Space.pit(space)) == context:
			_expire_ground(_grid_for(context, space))


func _expire_ground(grid: SurfaceGrid) -> void:
	for patch in grid.patches.duplicate():
		if patch.surface.fixed:
			continue
		expire_cells(grid, patch, patch.cells.duplicate())


func _on_turn_started(unit: Unit) -> void:
	if not unit.is_alive():
		return
	for effect in _statuses(_holding(unit), unit):
		# Just got up from slipping here: it gets to walk out (ProneBehavior).
		if unit.just_stood_up_from(effect):
			continue
		unit.inflict_status(effect, null)


## The statuses surfaces put on unit, each once however many of them give
## it - a walker in Wall of Fire stands in the wall and the ground fire
## under it - and of a StatusEffect.group only the highest rank, so it is
## rolled once and never knocked down to a weaker one by the order they
## are found in. A surface unit sees through gives nothing.
func _statuses(surfaces: Array[Surface], unit: Unit) -> Array[StatusEffect]:
	var found: Array[StatusEffect] = []
	for surface in surfaces:
		if _sees_through(unit, surface):
			continue
		for effect in surface.status_effects:
			if effect == null or found.has(effect) or unit.ignores_status(effect):
				continue
			var weaker: int = -1
			var outranked: bool = false
			for i in found.size():
				if effect.group != &"" and found[i].group == effect.group:
					if found[i].rank >= effect.rank:
						outranked = true
					else:
						weaker = i
			if outranked:
				continue
			if weaker >= 0:
				found.remove_at(weaker)
			found.append(effect)
	return found


## The clouds of node's world and space: the grid blocks_sight reads, so a display
## of what blocks sight (VisionCones) shows the same cubes.
func clouds_of(node: Node) -> CloudGrid:
	return _clouds_for(WorldManager.context_for(node), Space.of(node))


## context's own clouds, or those of a pit in it; the detached ones for no
## world.
func _clouds_for(context: WorldContext, space: int = Space.WORLD) -> CloudGrid:
	if space != Space.WORLD:
		return _pit_grids(space)[1]
	return context.cloud_grid if context else _detached_clouds


func _grid_for(context: WorldContext, space: int = Space.WORLD) -> SurfaceGrid:
	if space != Space.WORLD:
		return _pit_grids(space)[0]
	return context.surface_grid if context else _detached_grid


## A pit's own grids, forgotten with it.
func _pit_grids(space: int) -> Array:
	if not _in_pits.has(space):
		var pit: Pit = Space.pit(space)
		if pit == null:
			return [SurfaceGrid.new(), CloudGrid.new()]
		_in_pits[space] = [SurfaceGrid.new(), CloudGrid.new()]
		pit.tree_exiting.connect(func() -> void: _in_pits.erase(space), CONNECT_ONE_SHOT)
	return _in_pits[space]


func _context_of(encounter: Encounter) -> WorldContext:
	for context in WorldManager.all_contexts():
		if context.encounters.has(encounter):
			return context
	return null


func _fighting(encounters: Array[Encounter]) -> bool:
	for fight in encounters:
		if is_instance_valid(fight) and fight.is_running:
			return true
	return false
